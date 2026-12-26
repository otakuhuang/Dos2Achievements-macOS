import Foundation
import XCTest
@testable import Dos2PatchCore

final class GamePatcherTests: XCTestCase {
    private var temporaryDirectory: URL!
    private var gameAppURL: URL!
    private var engineURL: URL!
    private var mainURL: URL!
    private var backupDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        gameAppURL = temporaryDirectory.appendingPathComponent("Game.app")
        engineURL = gameAppURL.appendingPathComponent(GamePatcher.engineRelativePath)
        mainURL = gameAppURL.appendingPathComponent(GamePatcher.mainExecutableRelativePath)
        backupDirectory = temporaryDirectory.appendingPathComponent("Backups")

        try FileManager.default.createDirectory(
            at: engineURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: mainURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testApplyPatchesAllTargetsAndCreatesBackups() throws {
        let fixture = try makeFixture()
        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .original)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .patched)

        let engine = try Data(contentsOf: engineURL)
        assertPatches(in: engine, file: fixture.manifest.files[0], usePatchedBytes: true)

        let main = try Data(contentsOf: mainURL)
        assertPatches(in: main, file: fixture.manifest.files[1], usePatchedBytes: true)

        XCTAssertEqual(
            try Data(contentsOf: backupURL(for: fixture.manifest.files[0])),
            fixture.engineOriginal
        )
        XCTAssertEqual(
            try Data(contentsOf: backupURL(for: fixture.manifest.files[1])),
            fixture.mainOriginal
        )
        XCTAssertEqual(recorder.targets, [engineURL, mainURL, gameAppURL])
    }

    func testApplyIsIdempotent() throws {
        let fixture = try makeFixture()
        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .alreadyPatched)
        XCTAssertEqual(recorder.targets.count, 3)
    }

    func testApplyCompletesLegacyEnginePatchWithoutResigningIt() throws {
        let fixture = try makeFixture()
        var engine = fixture.engineOriginal
        for patch in fixture.manifest.files[0].units.flatMap(\.patches) {
            engine.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try engine.write(to: engineURL)

        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .partiallyPatched)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .patched)
        XCTAssertEqual(recorder.targets, [mainURL, gameAppURL])
        XCTAssertEqual(try Data(contentsOf: engineURL), engine)
        XCTAssertEqual(
            try Data(contentsOf: backupURL(for: fixture.manifest.files[0])),
            fixture.engineOriginal
        )
        assertPatches(
            in: try Data(contentsOf: mainURL),
            file: fixture.manifest.files[1],
            usePatchedBytes: true
        )
    }

    func testApplyCompletesOneAlreadyPatchedMainArchitecture() throws {
        let fixture = try makeFixture()
        var main = fixture.mainOriginal
        for patch in fixture.manifest.files[1].units[0].patches {
            main.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try main.write(to: mainURL)

        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .partiallyPatched)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .patched)
        XCTAssertEqual(recorder.targets, [engineURL, mainURL, gameAppURL])
        XCTAssertEqual(
            try Data(contentsOf: backupURL(for: fixture.manifest.files[1])),
            fixture.mainOriginal
        )
    }

    func testApplyUpgradesEarlierBranchOnlyMainPatchToCombinedPatches() throws {
        let fixture = try makeFixture()
        var engine = fixture.engineOriginal
        for patch in fixture.manifest.files[0].units.flatMap(\.patches) {
            engine.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try engine.write(to: engineURL)

        var main = fixture.mainOriginal
        for patch in fixture.manifest.files[1].units.flatMap(\.reenabledPatches) {
            main.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try main.write(to: mainURL)

        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .partiallyPatched)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .patched)
        XCTAssertEqual(recorder.targets, [mainURL, gameAppURL])
        XCTAssertEqual(try Data(contentsOf: engineURL), engine)

        let patchedMain = try Data(contentsOf: mainURL)
        assertPatches(
            in: patchedMain,
            file: fixture.manifest.files[1],
            usePatchedBytes: true
        )
        XCTAssertEqual(
            try Data(contentsOf: backupURL(for: fixture.manifest.files[1])),
            fixture.mainOriginal
        )
    }

    func testApplyCompletesAllowlistOnlyMainPatchWithoutRequiringReinstall() throws {
        let fixture = try makeFixture()
        var engine = fixture.engineOriginal
        for patch in fixture.manifest.files[0].units.flatMap(\.patches) {
            engine.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try engine.write(to: engineURL)

        var main = fixture.mainOriginal
        for patch in fixture.manifest.files[1].units.flatMap(\.patches) {
            main.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try main.write(to: mainURL)

        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .partiallyPatched)
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .patched)
        XCTAssertEqual(recorder.targets, [mainURL, gameAppURL])
        XCTAssertEqual(try Data(contentsOf: engineURL), engine)
        assertPatches(
            in: try Data(contentsOf: mainURL),
            file: fixture.manifest.files[1],
            usePatchedBytes: true
        )
    }

    func testRestoreWritesBackupsAndResigns() throws {
        let fixture = try makeFixture()
        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        XCTAssertEqual(try patcher.restore(gameAppURL: gameAppURL), .restored)
        XCTAssertEqual(try Data(contentsOf: engineURL), fixture.engineOriginal)
        XCTAssertEqual(try Data(contentsOf: mainURL), fixture.mainOriginal)
        XCTAssertEqual(try patcher.inspect(gameAppURL: gameAppURL), .original)
        XCTAssertEqual(
            recorder.targets,
            [engineURL, mainURL, gameAppURL, engineURL, mainURL, gameAppURL]
        )
        XCTAssertEqual(try patcher.restore(gameAppURL: gameAppURL), .alreadyOriginal)
    }

    func testRestoreCompletesLegacyPartialState() throws {
        let fixture = try makeFixture()
        var engine = fixture.engineOriginal
        for patch in fixture.manifest.files[0].units.flatMap(\.patches) {
            engine.replaceSubrange(
                patch.offset..<(patch.offset + patch.patchedBytes.count),
                with: patch.patchedBytes
            )
        }
        try engine.write(to: engineURL)
        try FileManager.default.createDirectory(
            at: backupDirectory,
            withIntermediateDirectories: true
        )
        try fixture.engineOriginal.write(
            to: backupURL(for: fixture.manifest.files[0])
        )

        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        XCTAssertEqual(try patcher.restore(gameAppURL: gameAppURL), .restored)
        XCTAssertEqual(try Data(contentsOf: engineURL), fixture.engineOriginal)
        XCTAssertEqual(try Data(contentsOf: mainURL), fixture.mainOriginal)
        XCTAssertEqual(recorder.targets, [engineURL, gameAppURL])
    }

    func testRejectsUnknownBuildWithoutWriting() throws {
        let fixture = try makeFixture()
        var changedEngine = fixture.engineOriginal
        changedEngine[fixture.manifest.files[0].units[0].textSectionOffset + 5] ^= 0xFF
        try changedEngine.write(to: engineURL)
        let recorder = SigningRecorder()
        let patcher = makePatcher(manifest: fixture.manifest, recorder: recorder)

        guard case .unsupported = try patcher.inspect(gameAppURL: gameAppURL) else {
            return XCTFail("Expected unsupported build")
        }
        XCTAssertThrowsError(try patcher.apply(to: gameAppURL)) { error in
            XCTAssertEqual(error as? GamePatcherError, .unsupportedBuild)
        }
        XCTAssertEqual(try Data(contentsOf: engineURL), changedEngine)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupDirectory.path))
        XCTAssertTrue(recorder.targets.isEmpty)
    }

    func testRejectsPartiallyPatchedFunction() throws {
        let fixture = try makeFixture()
        var engine = fixture.engineOriginal
        let firstPatch = fixture.manifest.files[0].units[0].patches[0]
        engine.replaceSubrange(
            firstPatch.offset..<(firstPatch.offset + firstPatch.patchedBytes.count),
            with: firstPatch.patchedBytes
        )
        try engine.write(to: engineURL)
        let patcher = makePatcher(
            manifest: fixture.manifest,
            recorder: SigningRecorder()
        )

        XCTAssertThrowsError(try patcher.apply(to: gameAppURL)) { error in
            XCTAssertEqual(error as? GamePatcherError, .unsupportedBinaryState)
        }
    }

    func testRestoreRejectsMissingBackup() throws {
        let fixture = try makeFixture()
        let patcher = makePatcher(
            manifest: fixture.manifest,
            recorder: SigningRecorder()
        )
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        try FileManager.default.removeItem(
            at: backupURL(for: fixture.manifest.files[0])
        )

        XCTAssertThrowsError(try patcher.restore(gameAppURL: gameAppURL)) { error in
            XCTAssertEqual(error as? GamePatcherError, .backupMissing)
        }
    }

    func testRestoreRejectsCorruptBackup() throws {
        let fixture = try makeFixture()
        let patcher = makePatcher(
            manifest: fixture.manifest,
            recorder: SigningRecorder()
        )
        XCTAssertEqual(try patcher.apply(to: gameAppURL), .applied)
        try Data([0]).write(to: backupURL(for: fixture.manifest.files[0]))

        XCTAssertThrowsError(try patcher.restore(gameAppURL: gameAppURL)) { error in
            XCTAssertEqual(error as? GamePatcherError, .backupInvalid)
        }
    }

    func testFailedSigningRollsBackAllFiles() throws {
        let fixture = try makeFixture()
        let patcher = makePatcher(
            manifest: fixture.manifest,
            recorder: SigningRecorder(),
            failSigning: true
        )

        XCTAssertThrowsError(try patcher.apply(to: gameAppURL)) { error in
            XCTAssertEqual(error as? GamePatcherError, .signingFailed("test failure"))
        }
        XCTAssertEqual(try Data(contentsOf: engineURL), fixture.engineOriginal)
        XCTAssertEqual(try Data(contentsOf: mainURL), fixture.mainOriginal)
    }

    func testSupportedManifestCoversEngineAndBothMainArchitectures() {
        let files = PatchManifest.supported.files
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(files[0].relativePath, GamePatcher.engineRelativePath)
        XCTAssertEqual(files[0].backupFilename, "\(GamePatcher.originalTextSHA256).dylib")
        XCTAssertEqual(files[0].units.flatMap(\.patches).count, 2)
        XCTAssertEqual(files[1].relativePath, GamePatcher.mainExecutableRelativePath)
        XCTAssertEqual(files[1].units.count, 2)

        let mainPatches = files[1].units.flatMap(\.patches)
        XCTAssertEqual(mainPatches.count, 8)

        let x8664Patches = files[1].units[0].patches
        XCTAssertEqual(
            x8664Patches.map(\.offset),
            [0x73E3E5, 0x805982, 0x805C52, 0x805D93]
        )
        XCTAssertEqual(
            files[1].units[0].reenabledPatches.map(\.offset),
            [0x8494DE]
        )

        let x8664hPatches = files[1].units[1].patches
        XCTAssertEqual(
            x8664hPatches.map(\.offset),
            [0x1CF61C5, 0x1DBD762, 0x1DBDA32, 0x1DBDB73]
        )
        XCTAssertEqual(
            files[1].units[1].reenabledPatches.map(\.offset),
            [0x1E012BE]
        )

        let expectedOriginalBytes = [
            Data([0x75, 0x4A]),
            Data([0x75, 0x73]),
            Data([0x75, 0x72]),
            Data([0x0F, 0x85, 0x23, 0x01, 0x00, 0x00]),
        ]
        let expectedPatchedBytes = [
            Data([0x90, 0x90]),
            Data([0x90, 0x90]),
            Data([0x90, 0x90]),
            Data(repeating: 0x90, count: 6),
        ]
        XCTAssertEqual(x8664Patches.map(\.originalBytes), expectedOriginalBytes)
        XCTAssertEqual(x8664Patches.map(\.patchedBytes), expectedPatchedBytes)
        XCTAssertEqual(x8664hPatches.map(\.originalBytes), expectedOriginalBytes)
        XCTAssertEqual(x8664hPatches.map(\.patchedBytes), expectedPatchedBytes)

        for unit in files[1].units {
            XCTAssertEqual(unit.reenabledPatches.count, 1)
            XCTAssertEqual(unit.reenabledPatches[0].originalBytes, Data([0x75, 0x67]))
            XCTAssertEqual(unit.reenabledPatches[0].patchedBytes, Data([0x90, 0x90]))
        }
    }

    func testLibraryFoldersParserPreservesMultipleLibraries() {
        let text = """
        "libraryfolders"
        {
            "0" { "path" "/Users/example/Library/Application Support/Steam" }
            "1" { "path" "/Volumes/Games/SteamLibrary" }
        }
        """
        XCTAssertEqual(
            GameLocator.parseLibraryPaths(from: text),
            [
                "/Users/example/Library/Application Support/Steam",
                "/Volumes/Games/SteamLibrary",
            ]
        )
    }

    private func makePatcher(
        manifest: PatchManifest,
        recorder: SigningRecorder,
        failSigning: Bool = false
    ) -> GamePatcher {
        GamePatcher(
            manifest: manifest,
            backupDirectory: backupDirectory,
            signer: { target in
                recorder.record(target)
                if failSigning {
                    throw GamePatcherError.signingFailed("test failure")
                }
            },
            verifier: { _, _ in }
        )
    }

    private func makeFixture() throws -> Fixture {
        let baseManifest = makeBaseManifest()
        var originalData: [String: Data] = [:]
        var finalizedFiles: [PatchFile] = []

        for file in baseManifest.files {
            let data = makeOriginalData(for: file)
            originalData[file.relativePath] = data

            let units = file.units.map { unit in
                let text = data.subdata(
                    in: unit.textSectionOffset..<(unit.textSectionOffset + unit.textSectionSize)
                )
                return PatchUnit(
                    textSectionOffset: unit.textSectionOffset,
                    textSectionSize: unit.textSectionSize,
                    expectedTextSHA256: GamePatcher.sha256(text),
                    patches: unit.patches,
                    reenabledPatches: unit.reenabledPatches
                )
            }
            finalizedFiles.append(
                PatchFile(
                    relativePath: file.relativePath,
                    backupFilename: file.backupFilename,
                    units: units
                )
            )
        }

        let manifest = PatchManifest(files: finalizedFiles)
        let engineOriginal = try XCTUnwrap(originalData[GamePatcher.engineRelativePath])
        let mainOriginal = try XCTUnwrap(originalData[GamePatcher.mainExecutableRelativePath])
        try engineOriginal.write(to: engineURL)
        try mainOriginal.write(to: mainURL)

        return Fixture(
            manifest: manifest,
            engineOriginal: engineOriginal,
            mainOriginal: mainOriginal
        )
    }

    private func makeBaseManifest() -> PatchManifest {
        PatchManifest(files: [
            PatchFile(
                relativePath: GamePatcher.engineRelativePath,
                backupFilename: "engine.dylib",
                units: [
                    PatchUnit(
                        textSectionOffset: 0x20,
                        textSectionSize: 0x100,
                        expectedTextSHA256: "placeholder",
                        patches: [
                            BinaryPatch(
                                name: "first engine patch",
                                offset: 0x50,
                                originalBytes: Data(repeating: 0x11, count: 8),
                                patchedBytes: Data(repeating: 0x91, count: 8)
                            ),
                            BinaryPatch(
                                name: "second engine patch",
                                offset: 0x78,
                                originalBytes: Data(repeating: 0x22, count: 8),
                                patchedBytes: Data(repeating: 0x92, count: 8)
                            ),
                        ]
                    ),
                ]
            ),
            PatchFile(
                relativePath: GamePatcher.mainExecutableRelativePath,
                backupFilename: "main.bin",
                units: [
                    PatchUnit(
                        textSectionOffset: 0x120,
                        textSectionSize: 0x100,
                        expectedTextSHA256: "placeholder",
                        patches: [
                            BinaryPatch(
                                name: "x86_64 main patch",
                                offset: 0x150,
                                originalBytes: Data([0x75, 0x67]),
                                patchedBytes: Data([0x90, 0x90])
                            ),
                        ],
                        reenabledPatches: [
                            BinaryPatch(
                                name: "x86_64 re-enabled patch",
                                offset: 0x160,
                                originalBytes: Data([0x75, 0x67]),
                                patchedBytes: Data([0x90, 0x90])
                            ),
                        ]
                    ),
                    PatchUnit(
                        textSectionOffset: 0x220,
                        textSectionSize: 0x100,
                        expectedTextSHA256: "placeholder",
                        patches: [
                            BinaryPatch(
                                name: "x86_64h main patch",
                                offset: 0x250,
                                originalBytes: Data([0x75, 0x67]),
                                patchedBytes: Data([0x90, 0x90])
                            ),
                        ],
                        reenabledPatches: [
                            BinaryPatch(
                                name: "x86_64h re-enabled patch",
                                offset: 0x260,
                                originalBytes: Data([0x75, 0x67]),
                                patchedBytes: Data([0x90, 0x90])
                            ),
                        ]
                    ),
                ]
            ),
        ])
    }

    private func makeOriginalData(for file: PatchFile) -> Data {
        let requiredSize = file.units.map { unit -> Int in
            let textEnd = unit.textSectionOffset + unit.textSectionSize
            let patchEnd = (unit.patches + unit.reenabledPatches).map {
                $0.offset + max($0.originalBytes.count, $0.patchedBytes.count)
            }.max() ?? 0
            return max(textEnd, patchEnd)
        }.max() ?? 0

        var data = Data(repeating: 0xA5, count: requiredSize)
        for unit in file.units {
            for patch in unit.patches + unit.reenabledPatches {
                data.replaceSubrange(
                    patch.offset..<(patch.offset + patch.originalBytes.count),
                    with: patch.originalBytes
                )
            }
        }
        return data
    }

    private func assertPatches(
        in data: Data,
        file: PatchFile,
        usePatchedBytes: Bool,
        filePath: StaticString = #filePath,
        line: UInt = #line
    ) {
        for patch in file.units.flatMap({ $0.patches + $0.reenabledPatches }) {
            let expected = usePatchedBytes ? patch.patchedBytes : patch.originalBytes
            XCTAssertEqual(
                data.subdata(in: patch.offset..<(patch.offset + expected.count)),
                expected,
                file: filePath,
                line: line
            )
        }
    }

    private func backupURL(for file: PatchFile) -> URL {
        backupDirectory.appendingPathComponent(file.backupFilename)
    }
}

private struct Fixture {
    let manifest: PatchManifest
    let engineOriginal: Data
    let mainOriginal: Data
}

private final class SigningRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedTargets: [URL] = []

    var targets: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return recordedTargets
    }

    func record(_ target: URL) {
        lock.lock()
        recordedTargets.append(target)
        lock.unlock()
    }
}
