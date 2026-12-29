import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class SettingsViewModelTests: XCTestCase {
    func testRecoveredConfigurationExposesRecoveryNoticeAndBackupPath() {
        let backupURL = URL(fileURLWithPath: "/tmp/config.yaml.corrupt-123")
        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: AppConfiguration(),
                didRecoverFromCorruption: true,
                backupURL: backupURL
            )
        )

        XCTAssertEqual(
            viewModel.recoveryNoticeMessage,
            "已从损坏的配置中恢复。备份已保存至 /tmp/config.yaml.corrupt-123"
        )
        XCTAssertEqual(viewModel.recoveryBackupPath, "/tmp/config.yaml.corrupt-123")
    }

    func testHealthyConfigurationDoesNotExposeRecoveryNotice() {
        let viewModel = makeViewModel()

        XCTAssertNil(viewModel.recoveryNoticeMessage)
        XCTAssertNil(viewModel.recoveryBackupPath)
    }

    func testRestoreDefaultGestureConfigurationResetsAndPersists() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        var configuration = service.configuration
        configuration.applicationBundleIdentifiers.append("com.apple.Safari")
        configuration.gestures.append(
            GestureDefinition(
                targetBundleIdentifier: "com.apple.Safari",
                name: "Safari Custom",
                trigger: .rightMouse,
                signature: GestureSignature(tokens: [.left, .up, .left]),
                shortcut: KeyboardShortcutAction(keyCode: 123, modifiers: [.command]),
                source: .custom
            )
        )
        service.configuration = configuration
        try service.save()

        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )
        viewModel.selectedApplicationScope = .application(bundleIdentifier: "com.apple.Safari")
        _ = viewModel.addGesture()

        viewModel.restoreDefaultGestureConfiguration()

        XCTAssertEqual(viewModel.gestureConfiguration, GestureConfiguration.defaultTemplate)
        XCTAssertEqual(viewModel.selectedApplicationScope, .global)
        XCTAssertFalse(viewModel.registeredApplicationBundleIdentifiers.contains("com.apple.Safari"))
        XCTAssertNil(viewModel.gestureSaveErrorMessage)
        XCTAssertTrue(try service.customStore.load().gestures.isEmpty)
        XCTAssertEqual(
            try service.builtinStore.load().gestures.count,
            BuiltInGestureSeeds.factoryGestures().count
        )
    }

    func testCommitGestureShowsErrorWhenShortcutIsMissing() throws {
        let viewModel = makeViewModel()
        let gestureID = viewModel.addGesture()

        viewModel.commitGesture(id: gestureID)

        XCTAssertEqual(viewModel.gestureSaveErrorMessage, "请录制快捷键")
        XCTAssertTrue(viewModel.isGesturePendingSave(id: gestureID))
    }

    func testCommitGestureKeepsPendingStateWhenValidationFails() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        let duplicate = GestureDefinition(
            name: "Duplicate",
            trigger: .rightMouse,
            signature: GestureSignature(tokens: [.down, .right]),
            shortcut: KeyboardShortcutAction(keyCode: 1, modifiers: [])
        )
        try service.customStore.save(GestureConfiguration(gestures: [duplicate]))
        service.load()

        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )
        let newGestureID = viewModel.addGesture()
        viewModel.stageGestureUpdate(id: newGestureID) { gesture in
            gesture.signature = duplicate.signature
            gesture.trigger = duplicate.trigger
        }

        viewModel.commitGesture(id: newGestureID)

        XCTAssertNotNil(viewModel.gestureSaveErrorMessage)
        XCTAssertTrue(viewModel.isGesturePendingSave(id: newGestureID))
        XCTAssertEqual(try service.customStore.load().gestures.count, 1)
    }

    func testCommitGestureReportsConflictingIDsAndNamesAndClearsWhenResolved() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )

        let newGestureID = viewModel.addGesture()
        viewModel.stageGestureUpdate(id: newGestureID) { gesture in
            gesture.name = "自定义关闭"
            gesture.signature = GestureSignature(tokens: [.down, .right])
            gesture.trigger = .rightMouse
            gesture.shortcut = KeyboardShortcutAction(keyCode: 13, modifiers: [.command])
        }

        viewModel.commitGesture(id: newGestureID)

        XCTAssertEqual(
            viewModel.conflictingGestureIDs,
            Set([BuiltInGestureSeeds.closeWindowID, newGestureID])
        )
        XCTAssertEqual(
            viewModel.gestureSaveErrorMessage,
            "存在重复的已启用手势（关闭窗口、自定义关闭）：同一应用、轨迹与触发键只能启用一条"
        )

        viewModel.stageGestureUpdate(id: BuiltInGestureSeeds.closeWindowID) { gesture in
            gesture.isEnabled = false
        }

        XCTAssertTrue(viewModel.conflictingGestureIDs.isEmpty)
        XCTAssertNil(viewModel.gestureSaveErrorMessage)

        viewModel.commitGesture(id: newGestureID)
        XCTAssertNil(viewModel.gestureSaveErrorMessage)
        XCTAssertFalse(viewModel.isGesturePendingSave(id: newGestureID))
    }

    func testAddGestureDoesNotPersistUntilCommitted() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        let initialCustomCount = try service.customStore.load().gestures.count
        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )

        let newGestureID = viewModel.addGesture()
        viewModel.stageGestureUpdate(id: newGestureID) { gesture in
            gesture.signature = GestureSignature(tokens: [.left, .up, .left])
            gesture.shortcut = KeyboardShortcutAction(keyCode: 0, modifiers: [.command])
        }

        XCTAssertEqual(try service.customStore.load().gestures.count, initialCustomCount)
        XCTAssertTrue(viewModel.isGesturePendingSave(id: newGestureID))

        viewModel.commitGesture(id: newGestureID)

        XCTAssertNil(viewModel.gestureSaveErrorMessage)
        XCTAssertEqual(try service.customStore.load().gestures.count, initialCustomCount + 1)
        XCTAssertFalse(viewModel.isGesturePendingSave(id: newGestureID))
    }

    func testUpdatingGesturePersistsGestureConfiguration() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        let gesture = GestureDefinition(
            id: UUID(uuidString: "4A3BB501-27B8-4A3B-9EE4-344D823F3515")!,
            name: "Back",
            trigger: .rightMouse,
            signature: GestureSignature(tokens: [.left]),
            shortcut: KeyboardShortcutAction(keyCode: 123, modifiers: [.command])
        )
        try service.customStore.save(GestureConfiguration(gestures: [gesture]))
        service.load()
        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )

        viewModel.stageGestureUpdate(id: gesture.id) { updatedGesture in
            updatedGesture.name = "Lock"
            updatedGesture.isEnabled = false
            updatedGesture.trigger = .middleMouse
            updatedGesture.signature = GestureSignature(tokens: [.down, .right])
            updatedGesture.shortcut = KeyboardShortcutAction(keyCode: 13, modifiers: [.shift, .command])
        }
        XCTAssertTrue(viewModel.isGesturePendingSave(id: gesture.id))

        viewModel.commitGesture(id: gesture.id)

        let persistedGesture = try XCTUnwrap(try service.customStore.load().gestures.first)
        XCTAssertEqual(persistedGesture.name, "Lock")
        XCTAssertFalse(persistedGesture.isEnabled)
        XCTAssertEqual(persistedGesture.trigger, .middleMouse)
        XCTAssertEqual(persistedGesture.signature, GestureSignature(tokens: [.down, .right]))
        XCTAssertEqual(
            persistedGesture.shortcut,
            KeyboardShortcutAction(keyCode: 13, modifiers: [.shift, .command])
        )
    }

    func testCancellingAddApplicationPanelDoesNothing() {
        let viewModel = makeViewModel(openApplicationPanel: { _ in nil })
        let identifiersBefore = viewModel.registeredApplicationBundleIdentifiers

        viewModel.addApplicationFromPanel()

        XCTAssertEqual(viewModel.registeredApplicationBundleIdentifiers, identifiersBefore)
        XCTAssertNil(viewModel.gestureSaveErrorMessage)
    }

    func testAddingIgnoredApplicationOpensPanelInApplicationsDirectory() {
        var openedDirectory: URL?
        let viewModel = makeViewModel(openApplicationPanel: { directory in
            openedDirectory = directory
            return nil
        })

        viewModel.addIgnoredApplicationFromPanel()

        XCTAssertEqual(openedDirectory?.path, "/Applications")
    }

    func testRemoveApplicationDeletesScopedGestures() throws {
        let directory = try makeTemporaryDirectory()
        let (service, saveGestureConfiguration) = try makeGesturePersistence(in: directory)
        var configuration = service.configuration
        configuration.applicationBundleIdentifiers.append("com.apple.Safari")
        configuration.gestures.append(
            GestureDefinition(
                targetBundleIdentifier: "com.apple.Safari",
                name: "Safari Close",
                trigger: .rightMouse,
                signature: GestureSignature(tokens: [.left, .up, .left]),
                shortcut: KeyboardShortcutAction(keyCode: 13, modifiers: [.command]),
                source: .custom
            )
        )
        service.configuration = configuration
        try service.save()

        let viewModel = makeViewModel(
            gestureConfiguration: service.configuration,
            saveGestureConfiguration: saveGestureConfiguration
        )
        viewModel.removeApplication(bundleIdentifier: "com.apple.Safari")

        service.configuration = viewModel.gestureConfiguration
        try service.save()
        XCTAssertFalse(try service.customStore.load().applicationBundleIdentifiers.contains("com.apple.Safari"))
        XCTAssertTrue(try service.customStore.load().gestures.isEmpty)
        let builtinCount = BuiltInGestureSeeds.factoryGestures().count
        XCTAssertEqual(service.configuration.gestures.count, builtinCount)
        XCTAssertTrue(service.configuration.gestures.allSatisfy { $0.source == .builtin })
        XCTAssertEqual(viewModel.selectedApplicationScope, .global)
    }

    func testUpdatingFeedbackPersistsConfiguration() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration())
        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.updateFeedback { feedback in
            feedback.trailColorHex = "#FFAA00"
            feedback.trailWidth = 7
            feedback.trailOpacity = 0.45
        }

        let persistedFeedback = try store.load().feedback
        XCTAssertEqual(persistedFeedback.trailColorHex, "#FFAA00")
        XCTAssertEqual(persistedFeedback.trailWidth, 7)
        XCTAssertEqual(persistedFeedback.trailOpacity, 0.45)
    }

    func testUpdatingTriggerConfigurationPersistsConfiguration() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration())
        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.updateTriggerConfiguration { trigger in
            trigger.movementThreshold = 40
            trigger.holdTimeoutMilliseconds = 500
            trigger.maximumSampleDistance = 160
        }

        let persistedTrigger = try store.load().trigger
        XCTAssertEqual(persistedTrigger.movementThreshold, 40)
        XCTAssertEqual(persistedTrigger.holdTimeoutMilliseconds, 500)
        XCTAssertEqual(persistedTrigger.maximumSampleDistance, 160)
    }

    func testRestoreDefaultAdvancedSettingsResetsAndPersists() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        var configuration = AppConfiguration()
        configuration.feedback.trailColorHex = "#FFAA00"
        configuration.feedback.trailWidth = 7
        configuration.feedback.trailOpacity = 0.45
        configuration.trigger.movementThreshold = 40
        configuration.trigger.holdTimeoutMilliseconds = 500
        configuration.trigger.maximumSampleDistance = 160
        configuration.gestureTargetApplication = .foreground
        try store.save(configuration)

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.restoreDefaultAdvancedSettings()

        XCTAssertEqual(viewModel.configuration.feedback, .default)
        XCTAssertEqual(viewModel.configuration.trigger, .default)
        XCTAssertEqual(viewModel.configuration.gestureTargetApplication, .defaultValue)
        XCTAssertEqual(viewModel.configuration.ignoredApplicationBundleIdentifiers, [])

        let persisted = try store.load()
        XCTAssertEqual(persisted.feedback, .default)
        XCTAssertEqual(persisted.trigger, .default)
        XCTAssertEqual(persisted.gestureTargetApplication, .defaultValue)
        XCTAssertEqual(persisted.ignoredApplicationBundleIdentifiers, [])
        XCTAssertNil(viewModel.saveErrorMessage)
    }

    func testAddIgnoredApplicationPersists() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration())

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.addIgnoredApplication(bundleIdentifier: "com.example.app")

        XCTAssertEqual(viewModel.ignoredApplicationBundleIdentifiers, ["com.example.app"])
        XCTAssertEqual(try store.load().ignoredApplicationBundleIdentifiers, ["com.example.app"])
    }

    func testAddIgnoredApplicationIgnoresDuplicates() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration(ignoredApplicationBundleIdentifiers: ["com.example.app"]))

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.addIgnoredApplication(bundleIdentifier: "com.example.app")

        XCTAssertEqual(viewModel.ignoredApplicationBundleIdentifiers, ["com.example.app"])
    }

    func testCannotAddOwnBundleIdentifierToIgnoredApplications() throws {
        let ownBundleIdentifier = Bundle.main.bundleIdentifier ?? "com.test.host"
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration())

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.addIgnoredApplication(bundleIdentifier: ownBundleIdentifier)

        XCTAssertTrue(viewModel.ignoredApplicationBundleIdentifiers.isEmpty)
    }

    func testRemoveIgnoredApplication() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration(ignoredApplicationBundleIdentifiers: ["com.example.app"]))

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.removeIgnoredApplication(bundleIdentifier: "com.example.app")

        XCTAssertTrue(viewModel.ignoredApplicationBundleIdentifiers.isEmpty)
        XCTAssertTrue(try store.load().ignoredApplicationBundleIdentifiers.isEmpty)
    }

    func testRestoreDefaultAdvancedSettingsPreservesIsEnabled() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration(isEnabled: true))

        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )
        viewModel.updateFeedback { $0.trailWidth = 9 }

        viewModel.restoreDefaultAdvancedSettings()

        XCTAssertTrue(viewModel.configuration.isEnabled)
        XCTAssertTrue(try store.load().isEnabled)
    }

    func testUpdatingGestureTargetApplicationPersistsConfiguration() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration())
        let viewModel = makeViewModel(
            loadResult: ConfigurationLoadResult(
                configuration: try store.load(),
                didRecoverFromCorruption: false,
                backupURL: nil
            ),
            saveConfiguration: { try store.save($0) }
        )

        viewModel.updateGestureTargetApplication(.foreground)

        XCTAssertEqual(try store.load().gestureTargetApplication, .foreground)
    }

    func testUpdateRuntimeStatusRefreshesPermissionAndRunningState() {
        let viewModel = makeViewModel()

        let updatedConfiguration = AppConfiguration(isEnabled: true)
        viewModel.updateRuntimeStatus(
            configuration: updatedConfiguration,
            isRunning: true,
            isAccessibilityTrusted: true
        )

        XCTAssertEqual(viewModel.configuration.isEnabled, true)
        XCTAssertEqual(viewModel.isRunning, true)
        XCTAssertEqual(viewModel.isAccessibilityTrusted, true)
    }

    func testSetGestureRecognitionEnabledTrueInvokesStartAction() {
        var startCount = 0
        var stopCount = 0
        let viewModel = makeViewModel(
            startGestureFlow: { startCount += 1 },
            stopGestureFlow: { stopCount += 1 }
        )

        viewModel.setGestureRecognitionEnabled(true)

        XCTAssertEqual(startCount, 1)
        XCTAssertEqual(stopCount, 0)
    }

    func testSetGestureRecognitionEnabledFalseInvokesStopAction() {
        var startCount = 0
        var stopCount = 0
        let viewModel = makeViewModel(
            isRunning: true,
            startGestureFlow: { startCount += 1 },
            stopGestureFlow: { stopCount += 1 }
        )

        viewModel.setGestureRecognitionEnabled(false)

        XCTAssertEqual(startCount, 0)
        XCTAssertEqual(stopCount, 1)
    }

    func testQuitApplicationInvokesInjectedAction() {
        var quitCount = 0
        let viewModel = makeViewModel(quitApplication: { quitCount += 1 })

        viewModel.quitApplication()

        XCTAssertEqual(quitCount, 1)
    }

    func testSetLaunchAtLoginEnabledInvokesInjectedAction() throws {
        var requestedValue: Bool?
        var status = false
        let viewModel = makeViewModel(
            isLaunchAtLoginEnabled: false,
            setLaunchAtLoginEnabled: { requestedValue = $0; status = $0 },
            launchAtLoginStatus: { status }
        )

        viewModel.setLaunchAtLoginEnabled(true)

        XCTAssertEqual(requestedValue, true)
        XCTAssertTrue(viewModel.isLaunchAtLoginEnabled)
        XCTAssertNil(viewModel.launchAtLoginErrorMessage)
    }

    func testSetLaunchAtLoginEnabledShowsErrorAndRefreshesStatusOnFailure() {
        var status = false
        let viewModel = makeViewModel(
            isLaunchAtLoginEnabled: false,
            setLaunchAtLoginEnabled: { _ in throw NSError(domain: "test", code: 1) },
            launchAtLoginStatus: { status }
        )

        viewModel.setLaunchAtLoginEnabled(true)

        XCTAssertNotNil(viewModel.launchAtLoginErrorMessage)
        XCTAssertFalse(viewModel.isLaunchAtLoginEnabled)
    }

    func testUpdateRuntimeStatusRefreshesLaunchAtLoginState() {
        let viewModel = makeViewModel(isLaunchAtLoginEnabled: false)

        viewModel.updateRuntimeStatus(isRunning: false, isAccessibilityTrusted: true, isLaunchAtLoginEnabled: true)

        XCTAssertTrue(viewModel.isLaunchAtLoginEnabled)
    }

    func testSetAutomaticUpdateFrequencyInvokesInjectedAction() {
        var saved: [AutomaticUpdateFrequency] = []
        let viewModel = makeViewModel(
            automaticUpdateFrequency: .weekly,
            setAutomaticUpdateFrequency: { saved.append($0) }
        )

        viewModel.setAutomaticUpdateFrequency(.daily)
        XCTAssertEqual(saved, [.daily])
        XCTAssertEqual(viewModel.automaticUpdateFrequency, .daily)

        viewModel.setAutomaticUpdateFrequency(.daily)
        XCTAssertEqual(saved, [.daily])

        viewModel.setAutomaticUpdateFrequency(.off)
        XCTAssertEqual(saved, [.daily, .off])
        XCTAssertEqual(viewModel.automaticUpdateFrequency, .off)
    }

    func testCheckForUpdatesInvokesInjectedAction() {
        var invoked = false
        let viewModel = makeViewModel(checkForUpdates: { invoked = true })

        viewModel.checkForUpdates()

        XCTAssertTrue(invoked)
    }

    private func makeViewModel(
        loadResult: ConfigurationLoadResult = ConfigurationLoadResult(
            configuration: AppConfiguration(),
            didRecoverFromCorruption: false,
            backupURL: nil
        ),
        gestureConfiguration: GestureConfiguration = .defaultTemplate,
        isRunning: Bool = false,
        isAccessibilityTrusted: Bool = true,
        isLaunchAtLoginEnabled: Bool = false,
        automaticUpdateFrequency: AutomaticUpdateFrequency = .defaultValue,
        canCheckForUpdates: Bool = true,
        localizationManager: LocalizationManager = LocalizationManager(language: .zhHans),
        saveConfiguration: @escaping (AppConfiguration) throws -> Void = { _ in },
        saveGestureConfiguration: @escaping (GestureConfiguration) throws -> Void = { _ in },
        startGestureFlow: @escaping () -> Void = {},
        stopGestureFlow: @escaping () -> Void = {},
        quitApplication: @escaping () -> Void = {},
        setLaunchAtLoginEnabled: @escaping (Bool) throws -> Void = { _ in },
        launchAtLoginStatus: @escaping () -> Bool = { false },
        setAutomaticUpdateFrequency: @escaping (AutomaticUpdateFrequency) -> Void = { _ in },
        checkForUpdates: @escaping () -> Void = {},
        openApplicationPanel: @escaping (URL?) -> URL? = { _ in nil }
    ) -> SettingsViewModel {
        SettingsViewModel(
            loadResult: loadResult,
            gestureConfiguration: gestureConfiguration,
            isRunning: isRunning,
            isAccessibilityTrusted: isAccessibilityTrusted,
            isLaunchAtLoginEnabled: isLaunchAtLoginEnabled,
            automaticUpdateFrequency: automaticUpdateFrequency,
            canCheckForUpdates: canCheckForUpdates,
            localizationManager: localizationManager,
            saveConfiguration: saveConfiguration,
            saveGestureConfiguration: saveGestureConfiguration,
            requestAccessibilityPermission: {},
            startGestureFlow: startGestureFlow,
            stopGestureFlow: stopGestureFlow,
            quitApplication: quitApplication,
            setLaunchAtLoginEnabled: setLaunchAtLoginEnabled,
            launchAtLoginStatus: launchAtLoginStatus,
            setAutomaticUpdateFrequency: setAutomaticUpdateFrequency,
            checkForUpdates: checkForUpdates,
            openApplicationPanel: openApplicationPanel,
            pauseGestureRecognition: {},
            resumeGestureRecognition: {}
        )
    }

    private func makeGesturePersistence(
        in directory: URL
    ) throws -> (GestureConfigurationService, (GestureConfiguration) throws -> Void) {
        let service = GestureConfigurationService(
            builtinStore: GestureConfigurationStore(
                fileURL: directory.appendingPathComponent(ConfigurationFileNames.gesturesBuiltin)
            ),
            customStore: GestureConfigurationStore(
                fileURL: directory.appendingPathComponent(ConfigurationFileNames.gesturesCustom)
            )
        )
        let save: (GestureConfiguration) throws -> Void = { configuration in
            service.configuration = configuration
            try service.save()
        }
        return (service, save)
    }

    private func makeTemporaryConfigURL() throws -> URL {
        let directory = try makeTemporaryDirectory()
        return directory.appendingPathComponent(ConfigurationFileNames.config)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory
    }
}
