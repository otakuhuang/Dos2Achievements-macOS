import Foundation

public enum GameLocator {
    public static let bundleName = "Divinity - Original Sin 2.app"

    public static func findGameApplications(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let fileManager = FileManager.default
        let steamRoot = homeDirectory.appendingPathComponent("Library/Application Support/Steam")
        let libraryFile = steamRoot.appendingPathComponent("steamapps/libraryfolders.vdf")
        let fileText = (try? String(contentsOf: libraryFile, encoding: .utf8)) ?? ""

        var libraryRoots = parseLibraryPaths(from: fileText)
        libraryRoots.insert(steamRoot.path, at: 0)

        var seen = Set<String>()
        var games: [URL] = []
        for root in libraryRoots {
            let normalizedRoot = URL(fileURLWithPath: root).standardizedFileURL
            guard seen.insert(normalizedRoot.path).inserted else {
                continue
            }

            let game = normalizedRoot
                .appendingPathComponent("steamapps/common/Divinity Original Sin 2")
                .appendingPathComponent(bundleName)
            if fileManager.fileExists(atPath: game.path) {
                games.append(game)
            }
        }
        return games
    }

    static func parseLibraryPaths(from text: String) -> [String] {
        let pattern = #""path"\s+"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let pathRange = Range(match.range(at: 1), in: text) else {
                return nil
            }
            let path = String(text[pathRange])
            return path.replacingOccurrences(of: "\\\\", with: "/")
        }
    }
}
