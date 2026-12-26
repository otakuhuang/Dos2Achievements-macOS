import Foundation

public enum AppLanguage: Equatable, Sendable {
    case english
    case simplifiedChinese

    public static let defaultLanguage: AppLanguage = .english

    public static let current: AppLanguage = {
        resolve(
            preferredLanguageIdentifier: Locale.preferredLanguages.first,
            regionIdentifier: Locale.current.region?.identifier
        )
    }()

    private static let chineseRegions: Set<String> = ["CN", "HK", "MO", "TW"]

    public static func resolve(
        preferredLanguageIdentifier: String?,
        regionIdentifier: String?
    ) -> AppLanguage {
        let preferredLocale = preferredLanguageIdentifier.map(Locale.init(identifier:))
        let languageCode = preferredLocale?.language.languageCode?.identifier.lowercased()
        let localeRegion = preferredLocale?.region?.identifier
        let region = (regionIdentifier ?? localeRegion)?.uppercased() ?? ""

        if languageCode == "zh" || chineseRegions.contains(region) {
            return .simplifiedChinese
        }
        return defaultLanguage
    }

    public var text: AppText {
        switch self {
        case .english:
            return .english
        case .simplifiedChinese:
            return .simplifiedChinese
        }
    }
}

public struct AppText: Sendable {
    public let appTitle: String
    public let versionLabel: String
    public let gameLabel: String
    public let notFoundLabel: String
    public let statusLabel: String
    public let chooseGameButton: String
    public let restoreOriginalButton: String
    public let completeAchievementPatchButton: String
    public let enableAchievementsButton: String
    public let searchingForGame: String
    public let steamInstallationNotFound: String
    public let originalReady: String
    public let patchIncomplete: String
    public let patchEnabled: String
    public let chooseGamePanelTitle: String
    public let patchAlreadyEnabled: String
    public let patchEnabledOrCompleted: String
    public let restoredOriginalFiles: String
    public let alreadyOriginal: String
    public let gameRunningError: String
    public let unsupportedBuildError: String
    public let unsupportedBinaryStateError: String
    public let backupMissingError: String
    public let backupInvalidError: String
    public let signingFailedPrefix: String
    public let missingGameFilesReason: String
    public let versionMismatchReason: String
    public let unrecognizedBinaryStateReason: String
}

extension AppText {
    static let english = AppText(
        appTitle: "Divinity: Original Sin 2 - Definitive Edition · Achievement Patch",
        versionLabel: "macOS Steam version",
        gameLabel: "Game",
        notFoundLabel: "Not found",
        statusLabel: "Status",
        chooseGameButton: "Choose Game…",
        restoreOriginalButton: "Restore Original",
        completeAchievementPatchButton: "Complete Achievement Patch",
        enableAchievementsButton: "Enable Achievements",
        searchingForGame: "Looking for the game…",
        steamInstallationNotFound: "Steam installation not found",
        originalReady: "Original, ready to enable",
        patchIncomplete: "Patch incomplete, ready to complete",
        patchEnabled: "Achievement patch enabled",
        chooseGamePanelTitle: "Choose Divinity - Original Sin 2.app",
        patchAlreadyEnabled: "The patch was already enabled.",
        patchEnabledOrCompleted: "Enabled or completed. Restart the game from Steam.",
        restoredOriginalFiles: "Restored the original game files.",
        alreadyOriginal: "The game is already original.",
        gameRunningError: "Quit the game before applying or restoring the patch.",
        unsupportedBuildError: "No supported macOS Steam copy of Divinity: Original Sin 2 - Definitive Edition (version 3.6.117.3735) was found.",
        unsupportedBinaryStateError: "The game files are not in a recognized original or patched state and cannot be handled safely.",
        backupMissingError: "A complete backup of the original game files could not be found, so restoration cannot continue.",
        backupInvalidError: "Validation of the original game file backup failed.",
        signingFailedPrefix: "Code signing failed: ",
        missingGameFilesReason: "The macOS game executable or engine file could not be found.",
        versionMismatchReason: "The game version does not match the patch.",
        unrecognizedBinaryStateReason: "The game files are not in a recognized original or patched state."
    )

    static let simplifiedChinese = AppText(
        appTitle: "神界：原罪 2 - 终极版 · 成就补丁",
        versionLabel: "macOS Steam 版",
        gameLabel: "游戏",
        notFoundLabel: "未找到",
        statusLabel: "状态",
        chooseGameButton: "选择游戏…",
        restoreOriginalButton: "恢复原版",
        completeAchievementPatchButton: "补全成就补丁",
        enableAchievementsButton: "启用成就",
        searchingForGame: "正在查找游戏…",
        steamInstallationNotFound: "未找到 Steam 安装",
        originalReady: "原版，可启用",
        patchIncomplete: "补丁不完整，可补全",
        patchEnabled: "成就补丁已启用",
        chooseGamePanelTitle: "选择 Divinity - Original Sin 2.app",
        patchAlreadyEnabled: "补丁原本就已启用。",
        patchEnabledOrCompleted: "已启用或补全。请从 Steam 重新启动游戏。",
        restoredOriginalFiles: "已恢复原始游戏文件。",
        alreadyOriginal: "游戏已经是原版状态。",
        gameRunningError: "请先退出游戏，再应用或恢复补丁。",
        unsupportedBuildError: "没有找到受支持的 macOS Steam 版《神界：原罪 2 - 终极版》（版本 3.6.117.3735）。",
        unsupportedBinaryStateError: "游戏文件不是可识别的原版或已补丁状态，无法安全处理。",
        backupMissingError: "没有找到完整的原始游戏文件备份，无法恢复。",
        backupInvalidError: "原始游戏文件备份校验失败。",
        signingFailedPrefix: "重新签名失败：",
        missingGameFilesReason: "找不到 macOS 游戏主程序或引擎文件。",
        versionMismatchReason: "游戏版本与补丁不匹配。",
        unrecognizedBinaryStateReason: "游戏文件不是可识别的原版或已补丁状态。"
    )
}
