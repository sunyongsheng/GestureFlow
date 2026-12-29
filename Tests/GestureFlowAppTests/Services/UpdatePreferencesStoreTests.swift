import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class UpdatePreferencesStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "test.update.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testFreshInstallDefaultsToWeeklyAndPersistsNewKey() {
        let store = UpdatePreferencesStore(defaults: defaults)

        XCTAssertEqual(store.automaticUpdateFrequency, .weekly)
        XCTAssertEqual(
            defaults.string(forKey: UpdatePreferencesStore.automaticUpdateFrequencyKey),
            AutomaticUpdateFrequency.weekly.rawValue
        )
    }

    func testMigratesLegacyEnabledTrueToWeeklyOnce() {
        defaults.set(true, forKey: UpdatePreferencesStore.legacyAutomaticUpdateEnabledKey)
        let store = UpdatePreferencesStore(defaults: defaults)

        XCTAssertEqual(store.automaticUpdateFrequency, .weekly)
        XCTAssertEqual(
            defaults.string(forKey: UpdatePreferencesStore.automaticUpdateFrequencyKey),
            AutomaticUpdateFrequency.weekly.rawValue
        )

        // Mutating the legacy key afterwards must not re-trigger migration.
        defaults.set(false, forKey: UpdatePreferencesStore.legacyAutomaticUpdateEnabledKey)
        let reloaded = UpdatePreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.automaticUpdateFrequency, .weekly)
    }

    func testMigratesLegacyEnabledFalseToOffOnce() {
        defaults.set(false, forKey: UpdatePreferencesStore.legacyAutomaticUpdateEnabledKey)
        let store = UpdatePreferencesStore(defaults: defaults)

        XCTAssertEqual(store.automaticUpdateFrequency, .off)
        XCTAssertEqual(
            defaults.string(forKey: UpdatePreferencesStore.automaticUpdateFrequencyKey),
            AutomaticUpdateFrequency.off.rawValue
        )

        // Mutating the legacy key afterwards must not re-trigger migration.
        defaults.set(true, forKey: UpdatePreferencesStore.legacyAutomaticUpdateEnabledKey)
        let reloaded = UpdatePreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.automaticUpdateFrequency, .off)
    }

    func testPersistsAllAutomaticUpdateFrequencies() {
        let store = UpdatePreferencesStore(defaults: defaults)

        for frequency in AutomaticUpdateFrequency.allCases {
            store.automaticUpdateFrequency = frequency
            let reloaded = UpdatePreferencesStore(defaults: defaults)
            XCTAssertEqual(reloaded.automaticUpdateFrequency, frequency)
        }
    }

    func testLastCheckDateRoundTrip() {
        let store = UpdatePreferencesStore(defaults: defaults)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        store.lastUpdateCheckDate = date

        let reloaded = UpdatePreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.lastUpdateCheckDate?.timeIntervalSince1970, date.timeIntervalSince1970)
    }

    func testLastCheckDateNilByDefault() {
        let store = UpdatePreferencesStore(defaults: defaults)
        XCTAssertNil(store.lastUpdateCheckDate)
    }
}
