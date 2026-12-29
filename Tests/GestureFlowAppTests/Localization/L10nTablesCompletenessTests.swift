import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class L10nTablesCompletenessTests: XCTestCase {
    func testEveryLanguageProvidesAllKeys() {
        let expectedKeys = Set(L10nKey.allCases)

        for language in AppLanguage.allCases {
            let tableKeys = Set(L10nTables.table(for: language).keys)
            XCTAssertEqual(
                tableKeys,
                expectedKeys,
                "Missing or extra L10n keys for \(language.rawValue)"
            )
        }
    }

    func testAutomaticUpdateFrequencyLabelsAreLocalizedAndContainNoMiddleDots() {
        let zhHans = LocalizationManager(language: .zhHans)
        XCTAssertEqual(zhHans.localizedDisplayName(for: .off), "关闭")
        XCTAssertEqual(zhHans.localizedDisplayName(for: .daily), "每天检查更新")
        XCTAssertEqual(zhHans.localizedDisplayName(for: .weekly), "每周检查更新")
        XCTAssertEqual(zhHans.localizedDisplayName(for: .monthly), "每月检查更新")

        let en = LocalizationManager(language: .en)
        XCTAssertEqual(en.localizedDisplayName(for: .off), "Off")
        XCTAssertEqual(en.localizedDisplayName(for: .daily), "Check Daily")
        XCTAssertEqual(en.localizedDisplayName(for: .weekly), "Check Weekly")
        XCTAssertEqual(en.localizedDisplayName(for: .monthly), "Check Monthly")

        for language in AppLanguage.allCases {
            let manager = LocalizationManager(language: language)
            for frequency in AutomaticUpdateFrequency.allCases {
                let label = manager.localizedDisplayName(for: frequency)
                XCTAssertFalse(label.isEmpty, "Empty label for \(frequency.rawValue) in \(language.rawValue)")
                XCTAssertFalse(label.contains("·"), "Unexpected middle dot in \(label)")
            }
        }
    }
}
