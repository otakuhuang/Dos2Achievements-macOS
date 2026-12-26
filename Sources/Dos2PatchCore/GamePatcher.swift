import CryptoKit
import Foundation

public enum GamePatchState: Equatable, Sendable {
    case original
    case partiallyPatched
    case patched
    case unsupported(String)
}

public enum PatchOutcome: Equatable, Sendable {
    case applied
    case alreadyPatched
    case restored
    case alreadyOriginal
}

public enum GamePatcherError: LocalizedError, Equatable, Sendable {
    case gameRunning
    case unsupportedBuild
    case unsupportedBinaryState
    case backupMissing
    case backupInvalid
    case signingFailed(String)

    public var errorDescription: String? {
        let text = AppLanguage.current.text
        switch self {
        case .gameRunning:
            return text.gameRunningError
        case .unsupportedBuild:
            return text.unsupportedBuildError
        case .unsupportedBinaryState:
            return text.unsupportedBinaryStateError
        case .backupMissing:
            return text.backupMissingError
        case .backupInvalid:
            return text.backupInvalidError
        case let .signingFailed(details):
            return text.signingFailedPrefix + details
        }
    }
}

public struct GamePatcher: Sendable {
    public typealias Signer = @Sendable (URL) throws -> Void
    public typealias Verifier = @Sendable (URL, Bool) throws -> Void

    public static let supportedVersion = "3.6.117.3735"
    public static let originalTextSHA256 =
        "a25a580531da254e36c298eed81e30e498f9544b9b4195cc293da1968a6b0576"
    static let mainX8664TextSHA256 =
        "0c4894d6481633099cf312e4a650c5d1a17e5f2b415149a1c10f0bf51b1d14fd"
    static let mainX8664hTextSHA256 =
        "f486fe4a1458ff58a7e3bf22371dabc5b132bd3133743bd765bd0433dabe5dd7"

    private let manifest: PatchManifest
    private let backupDirectory: URL
    private let signer: Signer
    private let verifier: Verifier

    public init(
        backupDirectory: URL = GamePatcher.defaultBackupDirectory,
        signer: @escaping Signer = { try GamePatcher.signWithAdHocIdentity($0) }
    ) {
        self.init(
            manifest: .supported,
            backupDirectory: backupDirectory,
            signer: signer,
            verifier: { target, deep in
                try GamePatcher.verifyCodeSignature(target, deep: deep)
            }
        )
    }

    init(
        manifest: PatchManifest,
        backupDirectory: URL,
        signer: @escaping Signer,
        verifier: @escaping Verifier
    ) {
        self.manifest = manifest
        self.backupDirectory = backupDirectory
        self.signer = signer
        self.verifier = verifier
    }

    public static var defaultBackupDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Dos2Achievements/Backups")
    }

    public static var engineRelativePath: String {
        "Contents/Frameworks/libGameEngine.dylib"
    }

    public static var mainExecutableRelativePath: String {
        "Contents/MacOS/Divinity - Original Sin 2"
    }

    public func inspect(gameAppURL: URL) throws -> GamePatchState {
        let text = AppLanguage.current.text
        switch inspectDetailed(gameAppURL: gameAppURL) {
        case .original:
            return .original
        case .partiallyPatched:
            return .partiallyPatched
        case .patched:
            return .patched
        case .missingFile:
            return .unsupported(text.missingGameFilesReason)
        case .unsupportedBuild:
            return .unsupported(text.versionMismatchReason)
        case .unsupportedBinaryState:
            return .unsupported(text.unrecognizedBinaryStateReason)
        }
    }

    private func inspectDetailed(gameAppURL: URL) -> DetailedInspection {
        let files = loadFileInspections(gameAppURL: gameAppURL)

        if files.contains(where: { $0.state == .missing }) {
            return .missingFile
        }
        if files.contains(where: { $0.state == .unsupportedBuild }) {
            return .unsupportedBuild
        }
        if files.contains(where: { $0.state == .unsupportedBinaryState }) {
            return .unsupportedBinaryState
        }

        let states = files.map(\.state)
        if states.allSatisfy({ $0 == .original }) {
            return .original
        }
        if states.allSatisfy({ $0 == .patched }) {
            return .patched
        }
        return .partiallyPatched
    }

    public func apply(to gameAppURL: URL) throws -> PatchOutcome {
        let files = try loadSupportedFiles(gameAppURL: gameAppURL)

        struct Change {
            let url: URL
            let currentData: Data
        }

        var written: [Change] = []

        do {
            for file in files {
                guard let currentData = file.data,
                      let originalData = originalData(from: currentData, file: file.spec) else {
                    throw GamePatcherError.unsupportedBinaryState
                }
                try writeBackup(originalData, for: file.spec)

                guard file.state != .patched else {
                    continue
                }

                var patchedData = originalData
                for unit in file.spec.units {
                    for patch in unit.patches + unit.reenabledPatches {
                        patchedData.replaceSubrange(
                            patch.offset..<(patch.offset + patch.patchedBytes.count),
                            with: patch.patchedBytes
                        )
                    }
                }

                try patchedData.write(to: file.url, options: .atomic)
                written.append(
                    Change(
                        url: file.url,
                        currentData: currentData
                    )
                )
            }

            if written.isEmpty {
                return .alreadyPatched
            }
            try signAndVerify(fileURLs: written.map(\.url), gameAppURL: gameAppURL)
        } catch {
            rollback(written.map { ($0.url, $0.currentData) }, gameAppURL: gameAppURL)
            throw error
        }

        return .applied
    }

    public func restore(gameAppURL: URL) throws -> PatchOutcome {
        let files = try loadSupportedFiles(gameAppURL: gameAppURL)

        if files.allSatisfy({ $0.state == .original }) {
            return .alreadyOriginal
        }

        struct RestorePlan {
            let url: URL
            let currentData: Data
            let originalData: Data
        }

        var plans: [RestorePlan] = []
        for file in files where file.state != .original {
            guard let currentData = file.data else {
                throw GamePatcherError.unsupportedBinaryState
            }
            let backupPath = backupURL(for: file.spec)
            guard let originalData = try? Data(contentsOf: backupPath) else {
                throw GamePatcherError.backupMissing
            }
            guard isOriginalFile(originalData, file: file.spec) else {
                throw GamePatcherError.backupInvalid
            }
            plans.append(
                RestorePlan(
                    url: file.url,
                    currentData: currentData,
                    originalData: originalData
                )
            )
        }

        var written: [(URL, Data)] = []
        do {
            for plan in plans {
                try plan.originalData.write(to: plan.url, options: .atomic)
                written.append((plan.url, plan.currentData))
            }
            try signAndVerify(fileURLs: plans.map(\.url), gameAppURL: gameAppURL)
        } catch {
            rollback(written, gameAppURL: gameAppURL)
            throw error
        }

        return .restored
    }

    private func loadSupportedFiles(gameAppURL: URL) throws -> [FileInspection] {
        let files = loadFileInspections(gameAppURL: gameAppURL)

        for file in files {
            switch file.state {
            case .missing, .unsupportedBinaryState:
                throw GamePatcherError.unsupportedBinaryState
            case .unsupportedBuild:
                throw GamePatcherError.unsupportedBuild
            case .original, .partiallyPatched, .patched:
                break
            }
        }

        return files
    }

    private func loadFileInspections(gameAppURL: URL) -> [FileInspection] {
        manifest.files.map { file in
            let url = gameAppURL.appendingPathComponent(file.relativePath)
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return FileInspection(
                    spec: file,
                    url: url,
                    data: nil,
                    state: .missing
                )
            }

            return FileInspection(
                spec: file,
                url: url,
                data: data,
                state: inspectFile(data, file: file)
            )
        }
    }

    private func inspectFile(_ data: Data, file: PatchFile) -> FileState {
        guard isKnownBuild(data, file: file) else {
            return .unsupportedBuild
        }

        let unitStates = file.units.map { unitState(in: data, unit: $0) }
        if unitStates.contains(.unsupportedBinaryState) {
            return .unsupportedBinaryState
        }
        if unitStates.allSatisfy({ $0 == .original }) {
            return .original
        }
        if unitStates.allSatisfy({ $0 == .patched }) {
            return .patched
        }
        return .partiallyPatched
    }

    private func unitState(in data: Data, unit: PatchUnit) -> UnitInspectionState {
        let activeState = patchGroupState(in: data, patches: unit.patches)
        let reenabledState = patchGroupState(in: data, patches: unit.reenabledPatches)

        guard activeState != .unsupportedBinaryState,
              reenabledState != .unsupportedBinaryState else {
            return .unsupportedBinaryState
        }

        let activePatched = unit.patches.isEmpty || activeState == .patched
        let activeOriginal = unit.patches.isEmpty || activeState == .original
        let reenabledPatched =
            unit.reenabledPatches.isEmpty || reenabledState == .patched
        let reenabledOriginal =
            unit.reenabledPatches.isEmpty || reenabledState == .original

        if activePatched && reenabledPatched {
            return .patched
        }
        if activeOriginal && reenabledOriginal {
            return .original
        }
        if (activeState == .patched && reenabledState == .original)
            || (activeState == .original && reenabledState == .patched) {
            return .partiallyPatched
        }

        return .unsupportedBinaryState
    }

    private func patchGroupState(
        in data: Data,
        patches: [BinaryPatch]
    ) -> UnitInspectionState {
        guard !patches.isEmpty else {
            return .original
        }

        let allPatched = patches.allSatisfy { patch in
            data.safeSlice(at: patch.offset, count: patch.patchedBytes.count) == patch.patchedBytes
        }
        if allPatched {
            return .patched
        }

        let allOriginal = patches.allSatisfy { patch in
            data.safeSlice(at: patch.offset, count: patch.originalBytes.count) == patch.originalBytes
        }
        if allOriginal {
            return .original
        }

        return .unsupportedBinaryState
    }

    private func isKnownBuild(_ data: Data, file: PatchFile) -> Bool {
        file.units.allSatisfy { unit in
            guard let normalizedText = normalizedTextData(from: data, unit: unit) else {
                return false
            }
            return Self.sha256(normalizedText) == unit.expectedTextSHA256
        }
    }

    private func normalizedTextData(from data: Data, unit: PatchUnit) -> Data? {
        let end = unit.textSectionOffset + unit.textSectionSize
        guard data.count >= end,
              var text = data.safeSlice(at: unit.textSectionOffset, count: unit.textSectionSize) else {
            return nil
        }

        for patch in unit.reenabledPatches + unit.patches {
            let relativeOffset = patch.offset - unit.textSectionOffset
            guard relativeOffset >= 0,
                  relativeOffset + patch.originalBytes.count <= text.count else {
                return nil
            }

            if text.safeSlice(at: relativeOffset, count: patch.patchedBytes.count) == patch.patchedBytes {
                text.replaceSubrange(
                    relativeOffset..<(relativeOffset + patch.originalBytes.count),
                    with: patch.originalBytes
                )
            }
        }
        return text
    }

    private func originalData(from data: Data, file: PatchFile) -> Data? {
        guard isKnownBuild(data, file: file) else {
            return nil
        }

        var original = data
        for unit in file.units {
            for patch in unit.reenabledPatches + unit.patches {
                guard let current = original.safeSlice(
                    at: patch.offset,
                    count: patch.originalBytes.count
                ) else {
                    return nil
                }
                if current == patch.patchedBytes {
                    original.replaceSubrange(
                        patch.offset..<(patch.offset + patch.originalBytes.count),
                        with: patch.originalBytes
                    )
                }
            }
        }
        return isOriginalFile(original, file: file) ? original : nil
    }

    private func isOriginalFile(_ data: Data, file: PatchFile) -> Bool {
        let allOriginal = file.units
            .flatMap { $0.reenabledPatches + $0.patches }
            .allSatisfy { patch in
                data.safeSlice(at: patch.offset, count: patch.originalBytes.count)
                    == patch.originalBytes
            }
        return allOriginal && isKnownBuild(data, file: file)
    }

    private func writeBackup(_ data: Data, for file: PatchFile) throws {
        guard isOriginalFile(data, file: file) else {
            throw GamePatcherError.backupInvalid
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)

        let backupPath = backupURL(for: file)
        if let existing = try? Data(contentsOf: backupPath),
           isOriginalFile(existing, file: file) {
            return
        }

        try data.write(to: backupPath, options: .atomic)
    }

    private func backupURL(for file: PatchFile) -> URL {
        backupDirectory.appendingPathComponent(file.backupFilename)
    }

    private func rollback(_ files: [(URL, Data)], gameAppURL: URL) {
        for (url, data) in files {
            try? data.write(to: url, options: .atomic)
        }
        for (url, _) in files {
            try? signer(url)
        }
        try? signer(gameAppURL)
    }

    private func signAndVerify(fileURLs: [URL], gameAppURL: URL) throws {
        do {
            for url in fileURLs {
                try signer(url)
            }
            try signer(gameAppURL)
            for url in fileURLs {
                try verifier(url, false)
            }
            try verifier(gameAppURL, true)
        } catch let error as GamePatcherError {
            throw error
        } catch {
            throw GamePatcherError.signingFailed(error.localizedDescription)
        }
    }

    public static func signWithAdHocIdentity(_ target: URL) throws {
        var arguments = ["--force"]
        if target.pathExtension == "app" {
            arguments.append("--deep")
        }
        arguments.append(contentsOf: ["--sign", "-", target.path])
        try runCodesign(arguments)
    }

    private static func verifyCodeSignature(_ target: URL, deep: Bool) throws {
        var arguments = ["--verify", "--strict"]
        if deep {
            arguments.append("--deep")
        }
        arguments.append(target.path)
        try runCodesign(arguments)
    }

    private static func runCodesign(_ arguments: [String]) throws {
        let process = Process()
        let stderrPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = arguments
        process.standardError = stderrPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let details = String(
                data: stderrPipe.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            )?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GamePatcherError.signingFailed(
                details?.isEmpty == false
                    ? details!
                    : "codesign exit \(process.terminationStatus)"
            )
        }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private enum DetailedInspection {
    case original
    case partiallyPatched
    case patched
    case missingFile
    case unsupportedBuild
    case unsupportedBinaryState
}

private enum FileState: Equatable {
    case original
    case partiallyPatched
    case patched
    case missing
    case unsupportedBuild
    case unsupportedBinaryState
}

private enum UnitInspectionState {
    case original
    case partiallyPatched
    case patched
    case unsupportedBinaryState
}

private struct FileInspection {
    let spec: PatchFile
    let url: URL
    let data: Data?
    let state: FileState
}

struct PatchManifest: Sendable {
    let files: [PatchFile]

    static let supported = PatchManifest(files: [
        PatchFile(
            relativePath: GamePatcher.engineRelativePath,
            backupFilename: "\(GamePatcher.originalTextSHA256).dylib",
            units: [
                PatchUnit(
                    textSectionOffset: 0x1400,
                    textSectionSize: 0x2A30F2,
                    expectedTextSHA256: GamePatcher.originalTextSHA256,
                    patches: [
                        BinaryPatch(
                            name: "ModuleSettings::HasCustomMods",
                            offset: 0x0C7600,
                            originalBytes: Data([
                                0x55, 0x48, 0x89, 0xE5, 0x41, 0x57, 0x41, 0x56,
                                0x53, 0x8B, 0x47, 0x1C, 0x48, 0x85, 0xC0, 0x74,
                            ]),
                            patchedBytes: Data([
                                0x31, 0xC0, 0xC3, 0xE5, 0x41, 0x57, 0x41, 0x56,
                                0x53, 0x8B, 0x47, 0x1C, 0x48, 0x85, 0xC0, 0x74,
                            ])
                        ),
                        BinaryPatch(
                            name: "Module::IsModded",
                            offset: 0x0C5910,
                            originalBytes: Data([
                                0x55, 0x48, 0x89, 0xE5, 0x83, 0xBF, 0xB4, 0x02,
                                0x00, 0x00, 0x00, 0x0F, 0x95, 0xC0, 0x5D, 0xC3,
                            ]),
                            patchedBytes: Data([
                                0x31, 0xC0, 0xC3, 0xE5, 0x83, 0xBF, 0xB4, 0x02,
                                0x00, 0x00, 0x00, 0x0F, 0x95, 0xC0, 0x5D, 0xC3,
                            ])
                        ),
                    ]
                ),
            ]
        ),
        PatchFile(
            relativePath: GamePatcher.mainExecutableRelativePath,
            backupFilename: "main-\(GamePatcher.mainX8664TextSHA256).bin",
            units: [
                PatchUnit(
                    textSectionOffset: 0x6620,
                    textSectionSize: 0x1344B22,
                    expectedTextSHA256: GamePatcher.mainX8664TextSHA256,
                    patches: [
                        BinaryPatch(
                            name: "Achievement ID module allowlist (x86_64)",
                            offset: 0x73E3E5,
                            originalBytes: Data([0x75, 0x4A]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement lookup module allowlist (x86_64)",
                            offset: 0x805982,
                            originalBytes: Data([0x75, 0x73]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement unlock module allowlist (x86_64)",
                            offset: 0x805C52,
                            originalBytes: Data([0x75, 0x72]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement progress module allowlist (x86_64)",
                            offset: 0x805D93,
                            originalBytes: Data([0x0F, 0x85, 0x23, 0x01, 0x00, 0x00]),
                            patchedBytes: Data(repeating: 0x90, count: 6)
                        ),
                    ],
                    reenabledPatches: [
                        BinaryPatch(
                            name: "Active-module acceptance branch (x86_64)",
                            offset: 0x8494DE,
                            originalBytes: Data([0x75, 0x67]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                    ]
                ),
                PatchUnit(
                    textSectionOffset: 0x15BE400,
                    textSectionSize: 0x1344B22,
                    expectedTextSHA256: GamePatcher.mainX8664hTextSHA256,
                    patches: [
                        BinaryPatch(
                            name: "Achievement ID module allowlist (x86_64h)",
                            offset: 0x1CF61C5,
                            originalBytes: Data([0x75, 0x4A]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement lookup module allowlist (x86_64h)",
                            offset: 0x1DBD762,
                            originalBytes: Data([0x75, 0x73]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement unlock module allowlist (x86_64h)",
                            offset: 0x1DBDA32,
                            originalBytes: Data([0x75, 0x72]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                        BinaryPatch(
                            name: "Achievement progress module allowlist (x86_64h)",
                            offset: 0x1DBDB73,
                            originalBytes: Data([0x0F, 0x85, 0x23, 0x01, 0x00, 0x00]),
                            patchedBytes: Data(repeating: 0x90, count: 6)
                        ),
                    ],
                    reenabledPatches: [
                        BinaryPatch(
                            name: "Active-module acceptance branch (x86_64h)",
                            offset: 0x1E012BE,
                            originalBytes: Data([0x75, 0x67]),
                            patchedBytes: Data([0x90, 0x90])
                        ),
                    ]
                ),
            ]
        ),
    ])
}

struct PatchFile: Sendable {
    let relativePath: String
    let backupFilename: String
    let units: [PatchUnit]
}

struct PatchUnit: Sendable {
    let textSectionOffset: Int
    let textSectionSize: Int
    let expectedTextSHA256: String
    let patches: [BinaryPatch]
    let reenabledPatches: [BinaryPatch]

    init(
        textSectionOffset: Int,
        textSectionSize: Int,
        expectedTextSHA256: String,
        patches: [BinaryPatch],
        reenabledPatches: [BinaryPatch] = []
    ) {
        self.textSectionOffset = textSectionOffset
        self.textSectionSize = textSectionSize
        self.expectedTextSHA256 = expectedTextSHA256
        self.patches = patches
        self.reenabledPatches = reenabledPatches
    }
}

struct BinaryPatch: Sendable {
    let name: String
    let offset: Int
    let originalBytes: Data
    let patchedBytes: Data
}

private extension Data {
    func safeSlice(at offset: Int, count: Int) -> Data? {
        guard offset >= 0, count >= 0, offset + count <= self.count else {
            return nil
        }
        return subdata(in: offset..<(offset + count))
    }
}
