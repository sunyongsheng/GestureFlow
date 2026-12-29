import Foundation
import GestureFlowCore
import os

final class AppUpdateService {
    private static let logger = Logger(subsystem: "com.gestureflow.app", category: "AppUpdate")

    private let releaseClient: GitHubReleaseFetching
    private let updateController: AppUpdateControlling
    private let preferencesStore: UpdatePreferencesStore
    private let scheduler: UpdateScheduler
    private let currentVersion: SemanticVersion
    private let now: () -> Date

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
            return nil
        }

        scheduler.start(frequency: frequency, onTick: onTick ?? makeDefaultTickHandler())

        if previousFrequency == .off {
            return Task { await performAutomaticUpdateCheck() }
        }

        guard scheduler.shouldPerformCheck(
            lastCheckDate: preferencesStore.lastUpdateCheckDate,
            frequency: frequency
        ) else {
            return nil
        }

        return Task { await performAutomaticUpdateCheck() }
    }

    @discardableResult
    func startAutomaticUpdatesIfNeeded(onTick: (() -> Void)? = nil) -> Task<Void, Never>? {
        let frequency = preferencesStore.automaticUpdateFrequency
        guard frequency != .off else {
            scheduler.updateFrequency(.off)
            scheduler.stop()
            return nil
        }

        scheduler.start(frequency: frequency, onTick: onTick ?? makeDefaultTickHandler())

        guard scheduler.shouldPerformCheck(
            lastCheckDate: preferencesStore.lastUpdateCheckDate,
            frequency: frequency
        ) else {
            return nil
        }

        return Task { await performAutomaticUpdateCheck() }
    }

    func stopAutomaticUpdates() {
        scheduler.stop()
    }

    /// Manual check: delegates directly to Sparkle's UI and refreshes the last check timestamp.
    func checkForUpdates() async {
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
        await performAutomaticUpdateCheck()
    }

    private func makeDefaultTickHandler() -> () -> Void {
        { [weak self] in
            Task { await self?.checkForUpdatesInBackground() }
        }
    }

    private func performAutomaticUpdateCheck() async {
        do {
            let release = try await releaseClient.fetchLatestRelease()
            preferencesStore.lastUpdateCheckDate = now()

            guard release.version > currentVersion else { return }

            await MainActor.run {
                updateController.checkForUpdates(appcastURL: release.appcastURL)
            }
        } catch {
            Self.logger.error("Update check failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
