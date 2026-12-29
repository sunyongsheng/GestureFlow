import Foundation
import GestureFlowCore
import os

final class AppUpdateService {
    private static let logger = Logger(subsystem: "com.gestureflow.app", category: "AppUpdate")

    private struct ActiveCheckState {
        var task: Task<Void, Never>?
        var id: UUID?
    }

    private let releaseClient: GitHubReleaseFetching
    private let updateController: AppUpdateControlling
    private let preferencesStore: UpdatePreferencesStore
    private let scheduler: UpdateScheduler
    private let currentVersion: SemanticVersion
    private let now: () -> Date
    private let activeCheckLock = OSAllocatedUnfairLock(initialState: ActiveCheckState())

    init(
        releaseClient: GitHubReleaseFetching,
        updateController: AppUpdateControlling,
        preferencesStore: UpdatePreferencesStore,
        scheduler: UpdateScheduler,
        currentAppVersion: String,
        now: @escaping () -> Date = Date.init
    ) {
        self.releaseClient = releaseClient
        self.updateController = updateController
        self.preferencesStore = preferencesStore
        self.scheduler = scheduler
        self.currentVersion = (try? SemanticVersion(parsing: currentAppVersion))
            ?? SemanticVersion(major: 0, minor: 0, patch: 0)
        self.now = now
        scheduler.updateFrequency(preferencesStore.automaticUpdateFrequency)
    }

    deinit {
        cancelActiveAutomaticCheck()
    }

    var canCheckForUpdates: Bool {
        updateController.canCheckForUpdates
    }

    var automaticUpdateFrequency: AutomaticUpdateFrequency {
        preferencesStore.automaticUpdateFrequency
    }

    @discardableResult
    func setAutomaticUpdateFrequency(
        _ frequency: AutomaticUpdateFrequency,
        onTick: (() -> Void)? = nil
    ) -> Task<Void, Never>? {
        let previousFrequency = preferencesStore.automaticUpdateFrequency
        preferencesStore.automaticUpdateFrequency = frequency

        guard frequency != .off else {
            scheduler.updateFrequency(.off)
            scheduler.stop()
            cancelActiveAutomaticCheck()
            return nil
        }

        scheduler.start(frequency: frequency, onTick: onTick ?? makeDefaultTickHandler())

        if previousFrequency == .off {
            return enqueueAutomaticUpdateCheck()
        }

        guard scheduler.shouldPerformCheck(
            lastCheckDate: preferencesStore.lastUpdateCheckDate,
            frequency: frequency
        ) else {
            return nil
        }

        return enqueueAutomaticUpdateCheck()
    }

    @discardableResult
    func startAutomaticUpdatesIfNeeded(onTick: (() -> Void)? = nil) -> Task<Void, Never>? {
        let frequency = preferencesStore.automaticUpdateFrequency
        guard frequency != .off else {
            scheduler.updateFrequency(.off)
            scheduler.stop()
            cancelActiveAutomaticCheck()
            return nil
        }

        scheduler.start(frequency: frequency, onTick: onTick ?? makeDefaultTickHandler())

        guard scheduler.shouldPerformCheck(
            lastCheckDate: preferencesStore.lastUpdateCheckDate,
            frequency: frequency
        ) else {
            return nil
        }

        return enqueueAutomaticUpdateCheck()
    }

    func stopAutomaticUpdates() {
        scheduler.stop()
        cancelActiveAutomaticCheck()
    }

    /// Manual check: cancels any in-flight automatic check, refreshes the last check timestamp, and delegates to Sparkle's UI.
    func checkForUpdates() async {
        cancelActiveAutomaticCheck()
        preferencesStore.lastUpdateCheckDate = now()
        await MainActor.run {
            updateController.checkForUpdates(appcastURL: GitHubReleaseClient.latestAppcastURL)
        }
    }

    /// Scheduled background check: silently fetches from GitHub, then delegates to Sparkle only if a newer version exists.
    func checkForUpdatesInBackground() async {
        let frequency = preferencesStore.automaticUpdateFrequency
        guard frequency != .off else { return }
        guard scheduler.shouldPerformCheck(
            lastCheckDate: preferencesStore.lastUpdateCheckDate,
            frequency: frequency
        ) else {
            return
        }
        let task = enqueueAutomaticUpdateCheck()
        await task.value
    }

    private func makeDefaultTickHandler() -> () -> Void {
        { [weak self] in
            Task { await self?.checkForUpdatesInBackground() }
        }
    }

    private func enqueueAutomaticUpdateCheck() -> Task<Void, Never> {
        activeCheckLock.withLock { state in
            if let existingTask = state.task {
                return existingTask
            }

            let checkID = UUID()
            let task = Task { [weak self] in
                guard let self else { return }
                await self.performAutomaticUpdateCheck(checkID: checkID)
            }
            state.task = task
            state.id = checkID
            return task
        }
    }

    private func cancelActiveAutomaticCheck() {
        let taskToCancel: Task<Void, Never>? = activeCheckLock.withLock { state in
            let existing = state.task
            state.task = nil
            state.id = nil
            return existing
        }
        taskToCancel?.cancel()
    }

    private func isActiveAutomaticCheck(_ checkID: UUID) -> Bool {
        activeCheckLock.withLock { state in
            state.id == checkID
        }
    }

    private func performAutomaticUpdateCheck(checkID: UUID) async {
        defer {
            activeCheckLock.withLock { state in
                if state.id == checkID {
                    state.task = nil
                    state.id = nil
                }
            }
        }

        guard !Task.isCancelled,
              isActiveAutomaticCheck(checkID),
              preferencesStore.automaticUpdateFrequency != .off else {
            return
        }

        do {
            let release = try await releaseClient.fetchLatestRelease()

            guard !Task.isCancelled,
                  isActiveAutomaticCheck(checkID),
                  preferencesStore.automaticUpdateFrequency != .off else {
                return
            }

            preferencesStore.lastUpdateCheckDate = now()

            guard release.version > currentVersion else { return }

            await MainActor.run {
                guard !Task.isCancelled,
                      isActiveAutomaticCheck(checkID),
                      preferencesStore.automaticUpdateFrequency != .off else {
                    return
                }
                updateController.checkForUpdates(appcastURL: release.appcastURL)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, isActiveAutomaticCheck(checkID) else { return }
            Self.logger.error("Update check failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
