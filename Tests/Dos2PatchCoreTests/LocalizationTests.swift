import XCTest
@testable import Dos2PatchCore

final class LocalizationTests: XCTestCase {
    func testDefaultLanguageIsEnglish() {
        XCTAssertEqual(AppLanguage.defaultLanguage, .english)
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: nil,
                regionIdentifier: nil
            ),
            .english
        )
    }

    func testSimplifiedChineseLocaleUsesSimplifiedChinese() {
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: "zh-Hans-CN",
                regionIdentifier: "CN"
            ),
            .simplifiedChinese
        )
    }

    func testTraditionalChineseLocaleUsesSimplifiedChinese() {
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: "zh-Hant-TW",
                regionIdentifier: "TW"
            ),
            .simplifiedChinese
        )
    }

    func testChineseRegionsUseSimplifiedChinese() {
        for region in ["CN", "HK", "MO", "TW"] {
            XCTAssertEqual(
                AppLanguage.resolve(
                    preferredLanguageIdentifier: "en-US",
                    regionIdentifier: region
                ),
                .simplifiedChinese,
                region
            )
        }
    }

    func testChineseLanguageOutsideChineseRegionsUsesSimplifiedChinese() {
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: "zh-Hans-US",
                regionIdentifier: "US"
            ),
            .simplifiedChinese
        )
    }

    func testOtherLocalesUseEnglish() {
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: "en-US",
                regionIdentifier: "US"
            ),
            .english
        )
        XCTAssertEqual(
            AppLanguage.resolve(
                preferredLanguageIdentifier: "ja-JP",
                regionIdentifier: "JP"
            ),
            .english
        )
    }
}
