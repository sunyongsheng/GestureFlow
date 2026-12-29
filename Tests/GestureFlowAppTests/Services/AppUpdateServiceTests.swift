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

    // MARK: - In-Flight Deduplication & Cancellation Protection

    func testInFlightAutomaticCheckDeduplicatesConcurrentCallsAndCleansUpAfterCompletion() async {
        var currentDate = baseDate
        let client = ControlledReleaseClient()
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .weekly, now: { currentDate })
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { currentDate }
        )
        defer { service.stopAutomaticUpdates() }

        let initialTask = service.startAutomaticUpdatesIfNeeded()
        XCTAssertNotNil(initialTask)
        await client.waitUntilFetchStarted(count: 1)

        // Concurrent wake/heartbeat check and frequency switch while first check is in flight
        // must reuse the active check instead of issuing duplicate requests.
        let concurrentBackground = Task {
            await service.checkForUpdatesInBackground()
        }
        let switchTask = service.setAutomaticUpdateFrequency(.daily)
        XCTAssertNotNil(switchTask)

        await Task.yield()
        let fetchCountWhileInFlight = await client.fetchCount
        XCTAssertEqual(fetchCountWhileInFlight, 1)

        await client.resumeNextFetch(with: .success(release))
        await initialTask?.value
        await switchTask?.value
        await concurrentBackground.value

        let fetchCountAfterFirst = await client.fetchCount
        XCTAssertEqual(fetchCountAfterFirst, 1)
        XCTAssertEqual(controller.checkedURLs, [release.appcastURL])
        XCTAssertEqual(preferences.lastUpdateCheckDate, currentDate)

        // After completion, advancing past the daily interval allows a fresh check.
        currentDate = currentDate.addingTimeInterval(86_400)
        let followUp = Task {
            await service.checkForUpdatesInBackground()
        }
        await client.waitUntilFetchStarted(count: 2)
        await client.resumeNextFetch(with: .success(makeRelease(version: SemanticVersion(major: 0, minor: 2, patch: 0))))
        await followUp.value

        let finalFetchCount = await client.fetchCount
        XCTAssertEqual(finalFetchCount, 2)
        XCTAssertEqual(preferences.lastUpdateCheckDate, currentDate)
    }

    func testSwitchingToOffCancelsInFlightCheckAndSkipsTimestampAndSparkle() async {
        let now = baseDate
        let client = ControlledReleaseClient()
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )

        let task = service.startAutomaticUpdatesIfNeeded()
        XCTAssertNotNil(task)
        await client.waitUntilFetchStarted(count: 1)

        service.setAutomaticUpdateFrequency(.off)
        XCTAssertFalse(scheduler.isRunning)

        // Even if the in-flight request resolves with a newer release instead of throwing CancellationError,
        // the service must ignore the stale response.
        await client.resumeNextFetch(with: .success(release))
        await task?.value

        XCTAssertNil(preferences.lastUpdateCheckDate)
        XCTAssertTrue(controller.checkedURLs.isEmpty)
    }

    func testStopAutomaticUpdatesCancelsInFlightCheckAndSkipsTimestampAndSparkle() async {
        let now = baseDate
        let previousCheck = now.addingTimeInterval(-10 * 86_400)
        let client = ControlledReleaseClient()
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: previousCheck)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let release = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )

        let task = service.startAutomaticUpdatesIfNeeded()
        XCTAssertNotNil(task)
        await client.waitUntilFetchStarted(count: 1)

        service.stopAutomaticUpdates()
        XCTAssertFalse(scheduler.isRunning)

        await client.resumeNextFetch(with: .success(release))
        await task?.value

        XCTAssertEqual(preferences.lastUpdateCheckDate, previousCheck)
        XCTAssertTrue(controller.checkedURLs.isEmpty)
    }

    func testCancelledCheckDoesNotClearSubsequentActiveCheck() async {
        let now = baseDate
        let client = ControlledReleaseClient()
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .weekly, now: { now })
        let releaseA = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0), url: "https://example.com/a.xml")
        let releaseB = makeRelease(version: SemanticVersion(major: 0, minor: 4, patch: 0), url: "https://example.com/b.xml")
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { now }
        )
        defer { service.stopAutomaticUpdates() }

        let taskA = service.startAutomaticUpdatesIfNeeded()
        await client.waitUntilFetchStarted(count: 1)

        service.setAutomaticUpdateFrequency(.off)
        let taskB = service.setAutomaticUpdateFrequency(.daily)
        await client.waitUntilFetchStarted(count: 2)

        // Complete the cancelled task A first; it must not write state or clear task B's active tracking.
        await client.resumeNextFetch(with: .success(releaseA))
        await taskA?.value

        XCTAssertNil(preferences.lastUpdateCheckDate)
        XCTAssertTrue(controller.checkedURLs.isEmpty)

        // Triggering a concurrent background check while B is still in flight must deduplicate against B.
        let deduplicated = Task {
            await service.checkForUpdatesInBackground()
        }
        await Task.yield()
        let fetchCountWhileBInFlight = await client.fetchCount
        XCTAssertEqual(fetchCountWhileBInFlight, 2)

        await client.resumeNextFetch(with: .success(releaseB))
        await taskB?.value
        await deduplicated.value

        XCTAssertEqual(preferences.lastUpdateCheckDate, now)
        XCTAssertEqual(controller.checkedURLs, [releaseB.appcastURL])
    }

    func testManualCheckCancelsInFlightAutomaticCheck() async {
        var currentDate = baseDate
        let client = ControlledReleaseClient()
        let controller = MockUpdateController()
        let preferences = makePreferencesStore(frequency: .weekly, lastCheckDate: nil)
        let scheduler = makeScheduler(frequency: .weekly, now: { currentDate })
        let backgroundRelease = makeRelease(version: SemanticVersion(major: 0, minor: 3, patch: 0))
        let service = AppUpdateService(
            releaseClient: client,
            updateController: controller,
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.2.0",
            now: { currentDate }
        )
        defer { service.stopAutomaticUpdates() }

        let backgroundTask = service.startAutomaticUpdatesIfNeeded()
        await client.waitUntilFetchStarted(count: 1)

        let manualCheckDate = baseDate.addingTimeInterval(120)
        currentDate = manualCheckDate
        await service.checkForUpdates()

        XCTAssertEqual(controller.checkedURLs, [GitHubReleaseClient.latestAppcastURL])
        XCTAssertEqual(preferences.lastUpdateCheckDate, manualCheckDate)

        // Resume the cancelled background fetch after advancing time; it must not overwrite the manual
        // check timestamp or invoke Sparkle a second time.
        currentDate = baseDate.addingTimeInterval(240)
        await client.resumeNextFetch(with: .success(backgroundRelease))
        await backgroundTask?.value

        XCTAssertEqual(controller.checkedURLs, [GitHubReleaseClient.latestAppcastURL])
        XCTAssertEqual(preferences.lastUpdateCheckDate, manualCheckDate)
    }

    func testAppcastParseFailureDoesNotUpdateLastCheckDate() async {
        let now = baseDate
        let previousCheck = now.addingTimeInterval(-10 * 86_400)
        let parseErrors: [GitHubReleaseClientError] = [
            .missingAppcastAsset,
            .invalidTagName("not-a-semver"),
            .invalidResponse
        ]

        for error in parseErrors {
            let client = MockReleaseClient(result: .failure(error))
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
            XCTAssertTrue(controller.checkedURLs.isEmpty)
            XCTAssertEqual(preferences.lastUpdateCheckDate, previousCheck)
        }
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

private actor ControlledReleaseClient: GitHubReleaseFetching {
    private var startedCount = 0
    private var pendingFetches: [CheckedContinuation<GitHubReleaseInfo, Error>] = []
    private var startWaiters: [(targetCount: Int, continuation: CheckedContinuation<Void, Never>)] = []

    var fetchCount: Int {
        startedCount
    }

    func fetchLatestRelease() async throws -> GitHubReleaseInfo {
        try await withCheckedThrowingContinuation { continuation in
            startedCount += 1
            pendingFetches.append(continuation)
            notifyWaitersIfNeeded()
        }
    }

    func waitUntilFetchStarted(count: Int) async {
        if startedCount >= count {
            return
        }
        await withCheckedContinuation { continuation in
            startWaiters.append((count, continuation))
        }
    }

    func resumeNextFetch(with result: Result<GitHubReleaseInfo, Error>) {
        guard !pendingFetches.isEmpty else {
            XCTFail("No pending fetch to resume")
            return
        }
        let continuation = pendingFetches.removeFirst()
        continuation.resume(with: result)
    }

    private func notifyWaitersIfNeeded() {
        var remaining: [(targetCount: Int, continuation: CheckedContinuation<Void, Never>)] = []
        for waiter in startWaiters {
            if startedCount >= waiter.targetCount {
                waiter.continuation.resume()
            } else {
                remaining.append(waiter)
            }
        }
        startWaiters = remaining
    }
}

private final class MockUpdateController: AppUpdateControlling {
    var canCheckForUpdates = true
    private(set) var checkedURLs: [URL] = []

    var lastAppcastURL: URL? {
        checkedURLs.last
    }

    func checkForUpdates(appcastURL: URL) {
        checkedURLs.append(appcastURL)
    }
}
