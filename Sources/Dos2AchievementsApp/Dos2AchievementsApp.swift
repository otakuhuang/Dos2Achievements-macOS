import AppKit
import Dos2PatchCore
import SwiftUI

@main
struct Dos2AchievementsMain {
    static func main() {
        Dos2AchievementsApp.main()
    }
}

struct Dos2AchievementsApp: App {
    var body: some Scene {
        WindowGroup(id: "patcher") {
            ContentView()
                .frame(
                    minWidth: 520,
                    maxWidth: .infinity,
                    minHeight: 220,
                    maxHeight: .infinity
                )
        }
        .defaultSize(width: 520, height: 240)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

struct ContentView: View {
    private let patcher = GamePatcher()
    private let text = AppLanguage.current.text

    @State private var gameAppURL: URL?
    @State private var patchState: GamePatchState =
        .unsupported(AppLanguage.current.text.searchingForGame)
    @State private var statusMessage = ""
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(text.appTitle)
                    .font(.title2.weight(.semibold))
                Text("\(text.versionLabel) \(GamePatcher.supportedVersion)")
                    .foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        Text(text.gameLabel)
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .leading)
                        Text(gameAppURL?.deletingLastPathComponent().path ?? text.notFoundLabel)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack {
                        Text(text.statusLabel)
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .leading)
                        Label(stateTitle, systemImage: stateSymbol)
                            .foregroundStyle(stateColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(2)
            }

            if isWorking {
                ProgressView()
                    .controlSize(.small)
            }

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 12)

            HStack {
                Button(text.chooseGameButton) {
                    chooseGame()
                }
                .disabled(isWorking)

                Spacer()

                Button(text.restoreOriginalButton) {
                    restore()
                }
                .disabled(
                    isWorking
                        || gameAppURL == nil
                        || (patchState != .patched && patchState != .partiallyPatched)
                )

                Button(
                    patchState == .partiallyPatched
                        ? text.completeAchievementPatchButton
                        : text.enableAchievementsButton
                ) {
                    applyPatch()
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    isWorking
                        || gameAppURL == nil
                        || (patchState != .original && patchState != .partiallyPatched)
                )
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .task {
            loadInitialGame()
        }
    }

    private var stateTitle: String {
        switch patchState {
        case .original:
            return text.originalReady
        case .partiallyPatched:
            return text.patchIncomplete
        case .patched:
            return text.patchEnabled
        case let .unsupported(reason):
            return reason
        }
    }

    private var stateSymbol: String {
        switch patchState {
        case .original:
            return "checkmark.shield"
        case .partiallyPatched:
            return "exclamationmark.circle"
        case .patched:
            return "checkmark.circle.fill"
        case .unsupported:
            return "exclamationmark.triangle"
        }
    }

    private var stateColor: Color {
        switch patchState {
        case .original:
            return .blue
        case .partiallyPatched:
            return .orange
        case .patched:
            return .green
        case .unsupported:
            return .orange
        }
    }

    private func loadInitialGame() {
        gameAppURL = GameLocator.findGameApplications().first
        refreshState()
    }

    private func chooseGame() {
        let panel = NSOpenPanel()
        panel.title = text.chooseGamePanelTitle
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/Steam/steamapps/common/Divinity Original Sin 2")

        guard panel.runModal() == .OK, let selected = panel.url else {
            return
        }
        gameAppURL = selected
        errorMessage = nil
        statusMessage = ""
        refreshState()
    }

    private func refreshState() {
        guard let gameAppURL else {
            patchState = .unsupported(text.steamInstallationNotFound)
            return
        }
        do {
            patchState = try patcher.inspect(gameAppURL: gameAppURL)
        } catch {
            patchState = .unsupported(error.localizedDescription)
        }
    }

    private func applyPatch() {
        guard let gameAppURL else { return }
        guard !ProcessGuard.isGameRunning(at: gameAppURL) else {
            errorMessage = GamePatcherError.gameRunning.localizedDescription
            return
        }

        runOperation {
            let outcome = try patcher.apply(to: gameAppURL)
            return outcome == .alreadyPatched
                ? text.patchAlreadyEnabled
                : text.patchEnabledOrCompleted
        }
    }

    private func restore() {
        guard let gameAppURL else { return }
        guard !ProcessGuard.isGameRunning(at: gameAppURL) else {
            errorMessage = GamePatcherError.gameRunning.localizedDescription
            return
        }

        runOperation {
            let outcome = try patcher.restore(gameAppURL: gameAppURL)
            return outcome == .restored
                ? text.restoredOriginalFiles
                : text.alreadyOriginal
        }
    }

    private func runOperation(_ operation: @escaping () throws -> String) {
        isWorking = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<String, Error>
            do {
                result = .success(try operation())
            } catch {
                result = .failure(error)
            }

            DispatchQueue.main.async {
                switch result {
                case let .success(message):
                    self.statusMessage = message
                case let .failure(error):
                    self.errorMessage = error.localizedDescription
                }
                self.isWorking = false
                self.refreshState()
            }
        }
    }
}
