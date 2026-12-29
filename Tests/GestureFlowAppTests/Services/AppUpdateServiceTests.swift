import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class AppUpdateServiceTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    private func makePreferencesStore(
        frequency: AutomaticUpdateFrequency = .weekly,
        lastCheckDate: Date? = nil
    ) -> UpdatePreferencesStore {
        let suiteName = "test.appupdate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let store = UpdatePreferencesStore(defaults: defaults)
        store.automaticUpdateFrequency = frequency
        store.lastUpdateCheckDate = lastCheckDate
        return store
    }

    private func makeScheduler(
        frequency: AutomaticUpdateFrequency = .weekly,
        wakeCenter: NotificationCenter = NotificationCenter(),
        wakeName: Notification.Name = Notification.Name("AppUpdateServiceTests.didWake"),
        now: @escaping () -> Date
    ) -> UpdateScheduler {
        UpdateScheduler(
            frequency: frequency,
            heartbeatInterval: 3600,
            wakeNotificationCenter: wakeCenter,
            wakeNotificationName: wakeName,
            now: now
        )
    }

    private func makeRelease(version: SemanticVersion, url: String = "https://example.com/appcast.xml") -> GitHubReleaseInfo {
        GitHubReleaseInfo(
            tagName: "release/v\(version)",
            version: version,
            appcastURL: URL(string: url)!,
            releaseNotes: nil
        )
    }

    // MARK: - Manual Check

    func testManualCheckDelegatesToSparkleDirectlyWithStaticURLAndUpdatesLastCheckDate() async {
        let now = baseDate
        let preferences = makePreferencesStore(frequency: .off, lastCheckDate: nil)
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: MockReleaseClient(result: .failure(GitHubReleaseClientError.invalidResponse)),
            updateController: controller,
            preferencesStore: preferences,
            scheduler: makeScheduler(frequency: .off, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdates()

        XCTAssertEqual(
            controller.lastAppcastURL,
            GitHubReleaseClient.latestAppcastURL,
            "Manual check should delegate to Sparkle with the static appcast URL"
        )
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
    }

    func testManualCheckDoesNotFetchFromGitHub() async {
        let now = baseDate
        let client = MockReleaseClient(result: .failure(GitHubReleaseClientError.invalidResponse))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: makePreferencesStore(frequency: .weekly),
            scheduler: makeScheduler(now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdates()

        XCTAssertEqual(client.fetchCount, 0, "Manual check should not fetch from GitHub")
    }

    func testManualCheckPreventsImmediateSubsequentAutomaticCheck() async {
        let now = baseDate
        let preferences = makePreferencesStore(frequency: .daily, lastCheckDate: nil)
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: makeScheduler(frequency: .daily, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdates()
        await service.checkForUpdatesInBackground()

        XCTAssertEqual(client.fetchCount, 0)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
    }

    // MARK: - Cold Start

    func testColdStartWithOffDoesNotScheduleOrFetch() async {
        let now = baseDate
        let preferences = makePreferencesStore(frequency: .off, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .off, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )

        let task = service.startAutomaticUpdatesIfNeeded()
        await task?.value

        XCTAssertNil(task)
        XCTAssertFalse(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 0)
        XCTAssertNil(controller.lastAppcastURL)
    }

    func testColdStartChecksImmediatelyWhenNeverCheckedBefore() async {
        let now = baseDate
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let client = MockReleaseClient(result: .success(release))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.startAutomaticUpdatesIfNeeded()
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
        XCTAssertEqual(controller.lastAppcastURL, release.appcastURL)
    }

    func testColdStartChecksImmediatelyWhenOverdue() async {
        let now = baseDate
        let eightDaysAgo = now.addingTimeInterval(-8 * 86_400)
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: eightDaysAgo)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 2, patch: 0))))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.startAutomaticUpdatesIfNeeded()
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
        XCTAssertNil(controller.lastAppcastURL)
    }

    func testColdStartDoesNotFetchWhenNotDueButStartsScheduler() async {
        let now = baseDate
        let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: twoDaysAgo)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.startAutomaticUpdatesIfNeeded()
        await task?.value

        XCTAssertNil(task)
        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 0)
        XCTAssertEqual(preferences.lastUpdateCheckDate, twoDaysAgo)
        XCTAssertNil(controller.lastAppcastURL)
    }

    // MARK: - Frequency Switching

    func testSwitchingToOffPersistsAndStopsScheduler() {
        let now = baseDate
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: now)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: MockUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )

        service.startAutomaticUpdatesIfNeeded()
        XCTAssertTrue(scheduler.isRunning)

        let task = service.setAutomaticUpdateFrequency(.off)

        XCTAssertNil(task)
        XCTAssertEqual(preferences.automaticUpdateFrequency, .off)
        XCTAssertFalse(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 0)
    }

    func testSwitchingFromOffToPeriodicChecksImmediatelyEvenWhenRecent() async {
        let now = baseDate
        let fiveMinutesAgo = now.addingTimeInterval(-300)
        let preferences = makePreferencesStore(frequency: .off, lastCheckDate: fiveMinutesAgo)
        let scheduler = makeScheduler(frequency: .off, now: { now })
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let client = MockReleaseClient(result: .success(release))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.setAutomaticUpdateFrequency(.monthly)
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertEqual(preferences.automaticUpdateFrequency, .monthly)
        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
        XCTAssertEqual(controller.lastAppcastURL, release.appcastURL)
    }

    func testSwitchingBetweenPeriodicFrequenciesChecksImmediatelyWhenDueUnderNewInterval() async {
        let now = baseDate
        let threeDaysAgo = now.addingTimeInterval(-3 * 86_400)
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: threeDaysAgo)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 2, patch: 0))))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: MockUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.setAutomaticUpdateFrequency(.daily)
        XCTAssertNotNil(task)
        await task?.value

        XCTAssertEqual(preferences.automaticUpdateFrequency, .daily)
        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
    }

    func testSwitchingBetweenPeriodicFrequenciesWaitsWhenNotDueUnderNewInterval() async {
        let now = baseDate
        let threeDaysAgo = now.addingTimeInterval(-3 * 86_400)
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: threeDaysAgo)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: MockUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let task = service.setAutomaticUpdateFrequency(.monthly)
        await task?.value

        XCTAssertNil(task)
        XCTAssertEqual(preferences.automaticUpdateFrequency, .monthly)
        XCTAssertTrue(scheduler.isRunning)
        XCTAssertEqual(client.fetchCount, 0)
        XCTAssertEqual(preferences.lastUpdateCheckDate, threeDaysAgo)
    }

    // MARK: - Background Check Behavior

    func testBackgroundCheckTriggersSparkleWhenNewerVersionExists() async {
        let now = baseDate
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let client = MockReleaseClient(result: .success(release))
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: makeScheduler(frequency: .weekly, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdatesInBackground()

        XCTAssertEqual(controller.lastAppcastURL, release.appcastURL)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
    }

    func testBackgroundCheckSkipsSparkleWhenAlreadyUpToDateAndUpdatesLastCheckDate() async {
        let now = baseDate
        let client = MockReleaseClient(result: .success(makeRelease(version: SemanticVersion(major: 0, minor: 2, patch: 0))))
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: makeScheduler(frequency: .weekly, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdatesInBackground()

        XCTAssertNil(controller.lastAppcastURL)
        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
    }

    func testBackgroundCheckFailureDoesNotUpdateLastCheckDate() async {
        let now = baseDate
        let previousCheck = now.addingTimeInterval(-10 * 86_400)
        let client = MockReleaseClient(result: .failure(GitHubReleaseClientError.httpError(statusCode: 500)))
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: previousCheck)
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: makeScheduler(frequency: .weekly, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdatesInBackground()

        XCTAssertEqual(client.fetchCount, 1)
        XCTAssertNil(controller.lastAppcastURL)
        XCTAssertEqual(preferences.lastUpdateCheckDate, previousCheck)
    }

    func testBackgroundCheckSkipsWhenAutomaticUpdatesOff() async {
        let now = baseDate
        let client = MockReleaseClient(result: .failure(GitHubReleaseClientError.httpError(statusCode: 500)))
        let controller = MockUpdateController()
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: makePreferencesStore(frequency: .off),
            scheduler: makeScheduler(frequency: .off, now: { now }),
            currentAppVersion: "0.2.0",
            now: { now }
        )

        await service.checkForUpdatesInBackground()

        XCTAssertEqual(client.fetchCount, 0)
        XCTAssertNil(controller.lastAppcastURL)
    }
}

private final class MockReleaseClient: GitHubReleaseFetching, @unchecked Sendable {
    let result: Result<GitHubReleaseInfo, Error>
    private(set) var fetchCount = 0

    init(result: Result<GitHubReleaseInfo, Error>) {
        self.result = result
    }

    func fetchLatestRelease() async throws -> GitHubReleaseInfo {
        fetchCount += 1
        switch result {
        case .success(let info):
            return info
        case .failure(let error):
            throw error
        }
    }
}

private final class MockUpdateController: AppUpdateControlling {
    var canCheckForUpdates = true
    var lastAppcastURL: URL?

    func checkForUpdates(appcastURL: URL) {
        lastAppcastURL = appcastURL
    }
}
