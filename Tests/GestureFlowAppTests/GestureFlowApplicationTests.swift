import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class GestureFlowApplicationTests: XCTestCase {
    func testLaunchAlwaysOpensSettingsOnLaunch() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let notificationCenter = NotificationCenter()
        var showSettingsCount = 0
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            notificationCenter: notificationCenter,
            showSettings: { _, _ in showSettingsCount += 1 }
        )

        application.launch(shouldPresentSettingsOnLaunch: true)

        XCTAssertEqual(showSettingsCount, 1)
    }

    func testLaunchSkipsSettingsAndClosesAutoOpenedWindowsWhenNotPresentingOnLaunch() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var showSettingsCount = 0
        var closeAutoOpenedSettingsWindowsCount = 0
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { _, _ in showSettingsCount += 1 },
            closeAutoOpenedSettingsWindows: { closeAutoOpenedSettingsWindowsCount += 1 }
        )

        application.launch(shouldPresentSettingsOnLaunch: false)

        XCTAssertEqual(showSettingsCount, 0)
        XCTAssertEqual(closeAutoOpenedSettingsWindowsCount, 1)
    }

    func testLaunchKeepsExistingStatusBarControllerAlive() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { _, _ in }
        )
        let initialStatusBarController = application.statusBarController

        application.launch()

        XCTAssertTrue(application.statusBarController === initialStatusBarController)
    }

    func testLaunchPromptsForAccessibilityPermissionWhenMissing() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        var promptCount = 0
        var scheduledPrompt: (() -> Void)?
        let permissionService = PermissionService(
            trustCheck: { false },
            permissionPrompt: { promptCount += 1 }
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { _, _ in },
            scheduleOnMain: { scheduledPrompt = $0 },
            autoPromptAccessibilityOnLaunch: true
        )

        application.launch()
        scheduledPrompt?()

        XCTAssertEqual(promptCount, 1)
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: false)
        )
    }

    func testLaunchSchedulesPermissionPromptAfterOpeningSettings() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        var events: [String] = []
        var scheduledPrompt: (() -> Void)?
        let permissionService = PermissionService(
            trustCheck: { false },
            permissionPrompt: { events.append("prompt") }
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { _, _ in events.append("settings") },
            scheduleOnMain: { scheduledPrompt = $0 },
            autoPromptAccessibilityOnLaunch: true
        )

        application.launch()
        XCTAssertEqual(events, ["settings"])

        scheduledPrompt?()
        XCTAssertEqual(events, ["settings", "prompt"])
    }

    func testActivationRefreshUpdatesVisibleRuntimeStateAfterLaunch() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        var isTrusted = false
        let permissionService = PermissionService(
            trustCheck: { isTrusted },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let notificationCenter = NotificationCenter()
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            notificationCenter: notificationCenter,
            activationNotificationName: .testApplicationDidBecomeActive,
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: false)
        )

        isTrusted = true
        notificationCenter.post(name: .testApplicationDidBecomeActive, object: nil)

        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: true)
        )
        XCTAssertEqual(capturedSettingsViewModel?.isAccessibilityTrusted, true)
    }

    func testStartGestureFlowRefreshesCapturedSettingsViewModelRuntimeStateAfterLaunch() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        application.startGestureFlow()

        XCTAssertEqual(capturedSettingsViewModel?.isRunning, true)
        XCTAssertEqual(capturedSettingsViewModel?.isAccessibilityTrusted, true)
    }

    func testSettingsViewModelCanStartGestureFlowThroughInjectedAction() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        capturedSettingsViewModel?.setGestureRecognitionEnabled(true)

        XCTAssertEqual(eventTap.startCount, 1)
        XCTAssertTrue(gestureEngine.isRunning)
        XCTAssertTrue(try store.load().isEnabled)
    }

    func testSettingsViewModelCanStopGestureFlowThroughInjectedAction() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        application.startGestureFlow()
        capturedSettingsViewModel?.setGestureRecognitionEnabled(false)

        XCTAssertEqual(eventTap.stopCount, 1)
        XCTAssertFalse(gestureEngine.isRunning)
        XCTAssertFalse(try store.load().isEnabled)
    }

    func testSettingsViewModelCanQuitApplicationThroughInjectedAction() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var terminateCallCount = 0
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            terminateApplication: { _ in terminateCallCount += 1 },
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        application.startGestureFlow()
        capturedSettingsViewModel?.quitApplication()

        XCTAssertEqual(eventTap.stopCount, 1)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertTrue(try store.load().isEnabled)
    }

    func testLaunchCanInstallSettingsViewModelIntoBridgeAndOpenSettingsWindow() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let coordinator = SettingsWindowCoordinator()
        var openSettingsWindowCount = 0
        let opener = SettingsWindowOpener(
            resolveOpenAction: {
                { openSettingsWindowCount += 1 }
            }
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { viewModel, _ in
                coordinator.install(viewModel: viewModel)
                _ = opener.openSettingsWindow()
            }
        )

        application.launch()

        XCTAssertNotNil(coordinator.viewModel)
        XCTAssertEqual(openSettingsWindowCount, 1)
    }

    func testStartWithoutAccessibilityPermissionPromptsAndKeepsGestureFlowStopped() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        var promptCount = 0
        let permissionService = PermissionService(
            trustCheck: { false },
            permissionPrompt: { promptCount += 1 }
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine
        )

        application.startGestureFlow()

        XCTAssertEqual(promptCount, 1)
        XCTAssertEqual(eventTap.startCount, 0)
        XCTAssertFalse(try store.load().isEnabled)
        XCTAssertFalse(application.isGestureFlowRunning)
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: false)
        )
    }

    func testStartWithAccessibilityPermissionEnablesGestureFlowAndUpdatesMenuState() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine
        )

        application.startGestureFlow()

        XCTAssertEqual(eventTap.startCount, 1)
        XCTAssertTrue(try store.load().isEnabled)
        XCTAssertTrue(application.isGestureFlowRunning)
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: true, isAccessibilityTrusted: true)
        )
    }

    func testStartWithAccessibilityPermissionButEngineFailureKeepsGestureFlowStopped() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController(startResult: false)
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine
        )

        application.startGestureFlow()

        XCTAssertEqual(eventTap.startCount, 1)
        XCTAssertFalse(try store.load().isEnabled)
        XCTAssertFalse(application.isGestureFlowRunning)
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: true)
        )
    }

    func testPersistedEnabledStateThatFailsToAutoStartIsResetToStopped() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration(isEnabled: true))
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController(startResult: false)
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { store.loadRecovering().configuration },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )

        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine
        )

        XCTAssertEqual(eventTap.startCount, 1)
        XCTAssertFalse(try store.load().isEnabled)
        XCTAssertFalse(application.isGestureFlowRunning)
        XCTAssertEqual(
            application.statusBarController?.menuState,
            StatusBarState(isRunning: false, isAccessibilityTrusted: true)
        )
    }

    func testQuitMenuItemStopsGestureFlowBeforeTerminatingApplication() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var terminateCallCount = 0
        var wasStoppedBeforeTerminate = false
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            terminateApplication: { _ in
                terminateCallCount += 1
                wasStoppedBeforeTerminate = !gestureEngine.isRunning
            }
        )
        application.startGestureFlow()

        application.statusBarController?.performMenuItem(tag: .quit)

        XCTAssertEqual(eventTap.stopCount, 1)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertTrue(wasStoppedBeforeTerminate)
        XCTAssertTrue(try store.load().isEnabled)
        XCTAssertTrue(application.isGestureFlowRunning)
        XCTAssertFalse(gestureEngine.isRunning)
    }

    func testTerminationNotificationStopsGestureFlow() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let notificationCenter = NotificationCenter()
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            notificationCenter: notificationCenter,
            terminationNotificationName: .testApplicationWillTerminate,
            showSettings: { _, _ in }
        )
        application.launch()
        application.startGestureFlow()

        notificationCenter.post(name: .testApplicationWillTerminate, object: nil)

        XCTAssertEqual(eventTap.stopCount, 1)
        XCTAssertTrue(try store.load().isEnabled)
        XCTAssertTrue(application.isGestureFlowRunning)
        XCTAssertFalse(gestureEngine.isRunning)
    }

    func testQuitAfterManualStopKeepsDisabledPreference() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var capturedSettingsViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            terminateApplication: { _ in },
            showSettings: { capturedSettingsViewModel = $0; _ = $1 }
        )

        application.launch()
        application.startGestureFlow()
        capturedSettingsViewModel?.setGestureRecognitionEnabled(false)
        capturedSettingsViewModel?.quitApplication()

        XCTAssertFalse(try store.load().isEnabled)
    }

    func testPauseGestureFlowTemporarilyStopsEngineAndResumesWhenTimerFires() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        var scheduledDelay: TimeInterval?
        var scheduledWorkItem: DispatchWorkItem?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            nowProvider: { fixedNow },
            pauseResumeScheduler: { delay, action in
                scheduledDelay = delay
                let workItem = DispatchWorkItem(block: action)
                scheduledWorkItem = workItem
                return workItem
            }
        )

        application.startGestureFlow()
        application.pauseGestureFlow(for: 900)

        XCTAssertFalse(gestureEngine.isRunning)
        XCTAssertTrue(try store.load().isEnabled)
        XCTAssertEqual(scheduledDelay, 900)
        XCTAssertEqual(
            application.statusBarController?.menuState.pausedUntil,
            fixedNow.addingTimeInterval(900)
        )

        scheduledWorkItem?.perform()

        XCTAssertTrue(gestureEngine.isRunning)
        XCTAssertNil(application.statusBarController?.menuState.pausedUntil)
    }

    func testToggleIgnoredApplicationPersistsAndUpdatesMenuState() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let figma = StatusBarFrontmostApplication(bundleIdentifier: "com.figma.Desktop", name: "Figma")
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            frontmostApplicationProvider: { figma }
        )

        application.statusBarController?.menuWillOpen(NSMenu())
        XCTAssertEqual(application.statusBarController?.menuState.frontmostApplication, figma)
        XCTAssertEqual(application.statusBarController?.menuState.isFrontmostApplicationIgnored, false)

        application.statusBarController?.performMenuItem(tag: .toggleIgnoreCurrentApp)
        XCTAssertEqual(try store.load().ignoredApplicationBundleIdentifiers, ["com.figma.Desktop"])

        application.statusBarController?.menuWillOpen(NSMenu())
        XCTAssertEqual(application.statusBarController?.menuState.isFrontmostApplicationIgnored, true)

        application.statusBarController?.performMenuItem(tag: .toggleIgnoreCurrentApp)
        XCTAssertEqual(try store.load().ignoredApplicationBundleIdentifiers, [])
    }

    func testClosingSettingsDoesNotStopGestureRecognition() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var scheduledAccessoryFallback: (() -> Void)?
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { scheduledAccessoryFallback = $0 }
        )
        let coordinator = SettingsWindowCoordinator()
        coordinator.onSettingsDidAppear = {
            presentationController.handleSettingsDidAppear()
        }
        coordinator.onLastSettingsWindowDidClose = {
            presentationController.handleLastSettingsWindowDidClose()
        }
        let opener = SettingsWindowOpener(
            resolveOpenAction: {
                {
                    presentationController.handleSettingsDidAppear()
                }
            }
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { viewModel, _ in
                presentationController.cancelPendingAccessoryFallbackIfNeeded()
                presentationController.prepareToShowSettings()
                coordinator.install(viewModel: viewModel)
                _ = opener.openSettingsWindow()
            }
        )

        application.launch()
        application.startGestureFlow()
        presentationController.handleLastSettingsWindowDidClose()
        scheduledAccessoryFallback?()

        XCTAssertEqual(eventTap.stopCount, 0)
        XCTAssertTrue(application.isGestureFlowRunning)
        XCTAssertTrue(try store.load().isEnabled)
    }

    func testPreferencesMenuItemSchedulesSettingsPresentationAsynchronously() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var showSettingsCount = 0
        var scheduledOpenSettings: [() -> Void] = []
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { _, _ in showSettingsCount += 1 },
            scheduleOnMain: { scheduledOpenSettings.append($0) }
        )

        application.statusBarController?.performMenuItem(tag: StatusBarMenuItemTag.settings)

        XCTAssertEqual(showSettingsCount, 0)
        XCTAssertEqual(scheduledOpenSettings.count, 1)

        scheduledOpenSettings.removeFirst()()

        XCTAssertEqual(showSettingsCount, 1)
    }

    func testQuitStopsGestureRecognitionUnderPresentationAwareSettingsFlow() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration(isEnabled: true) },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { _ in }
        )
        let coordinator = SettingsWindowCoordinator()
        coordinator.onSettingsDidAppear = {
            presentationController.handleSettingsDidAppear()
        }
        coordinator.onLastSettingsWindowDidClose = {
            presentationController.handleLastSettingsWindowDidClose()
        }
        let opener = SettingsWindowOpener(
            resolveOpenAction: {
                {
                    presentationController.handleSettingsDidAppear()
                }
            }
        )
        var terminateCallCount = 0
        var wasStoppedBeforeTerminate = false
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            terminateApplication: { _ in
                terminateCallCount += 1
                wasStoppedBeforeTerminate = !gestureEngine.isRunning
            },
            showSettings: { viewModel, _ in
                presentationController.cancelPendingAccessoryFallbackIfNeeded()
                presentationController.prepareToShowSettings()
                coordinator.install(viewModel: viewModel)
                _ = opener.openSettingsWindow()
            }
        )

        application.launch()
        application.startGestureFlow()
        application.statusBarController?.performMenuItem(tag: .quit)

        XCTAssertEqual(eventTap.stopCount, 1)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertTrue(wasStoppedBeforeTerminate)
        XCTAssertTrue(try store.load().isEnabled)
        XCTAssertTrue(application.isGestureFlowRunning)
        XCTAssertFalse(gestureEngine.isRunning)
    }

    func testPreferencesMenuItemRoutesThroughSettingsWindowOpenDriver() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var scheduledOpenSettings: [() -> Void] = []
        let coordinator = SettingsWindowCoordinator()
        var openSettingsWindowCount = 0
        let opener = SettingsWindowOpener(
            resolveOpenAction: {
                { openSettingsWindowCount += 1 }
            }
        )
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { viewModel, _ in
                coordinator.install(viewModel: viewModel)
                scheduledOpenSettings.append {
                    _ = opener.openSettingsWindow()
                }
            }
            ,
            scheduleOnMain: { scheduledOpenSettings.append($0) }
        )

        application.statusBarController?.performMenuItem(tag: StatusBarMenuItemTag.settings)
        XCTAssertEqual(scheduledOpenSettings.count, 1)
        scheduledOpenSettings.removeFirst()()
        XCTAssertEqual(openSettingsWindowCount, 0)
        XCTAssertEqual(scheduledOpenSettings.count, 1)
        scheduledOpenSettings.removeFirst()()

        XCTAssertNotNil(coordinator.viewModel)
        XCTAssertEqual(openSettingsWindowCount, 1)
    }

    func testReopeningSettingsReusesExistingViewModel() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        var shownViewModels: [SettingsViewModel] = []
        var scheduledOpenSettings: [() -> Void] = []
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: makeDisabledAppUpdateService(),
            injectedGestureEngine: gestureEngine,
            showSettings: { shownViewModels.append($0); _ = $1 },
            scheduleOnMain: { scheduledOpenSettings.append($0) }
        )

        application.launch()
        XCTAssertEqual(shownViewModels.count, 1)

        application.statusBarController?.performMenuItem(tag: StatusBarMenuItemTag.settings)
        XCTAssertEqual(scheduledOpenSettings.count, 1)

        scheduledOpenSettings.removeFirst()()

        XCTAssertEqual(shownViewModels.count, 2)
        XCTAssertTrue(shownViewModels[0] === shownViewModels[1])
    }

    func testSettingsViewModelReflectsAndPersistsAutomaticUpdateFrequency() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        try store.save(AppConfiguration(isEnabled: false, update: UpdateConfiguration(checkIntervalHours: 24)))
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let suiteName = "test.app.update.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let preferences = UpdatePreferencesStore(defaults: defaults)
        preferences.automaticUpdateFrequency = .monthly
        preferences.lastUpdateCheckDate = Date()
        let scheduler = UpdateScheduler(
            frequency: preferences.automaticUpdateFrequency,
            heartbeatInterval: 3600,
            wakeNotificationCenter: NotificationCenter()
        )
        let updateService = AppUpdateService(
            releaseClient: StubGitHubReleaseClient(),
            updateController: StubAppUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.6.0"
        )
        var capturedViewModel: SettingsViewModel?
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: updateService,
            injectedGestureEngine: gestureEngine,
            showSettings: { capturedViewModel = $0; _ = $1 }
        )

        application.launch()

        XCTAssertEqual(capturedViewModel?.automaticUpdateFrequency, .monthly)
        XCTAssertEqual(scheduler.frequency, .monthly)

        capturedViewModel?.setAutomaticUpdateFrequency(.daily)
        XCTAssertEqual(preferences.automaticUpdateFrequency, .daily)
        XCTAssertEqual(scheduler.frequency, .daily)
    }

    func testTerminationNotificationStopsRunningUpdateScheduler() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let suiteName = "test.app.termination-update.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let preferences = UpdatePreferencesStore(defaults: defaults)
        preferences.automaticUpdateFrequency = .weekly
        preferences.lastUpdateCheckDate = Date()
        let scheduler = UpdateScheduler(
            frequency: .weekly,
            heartbeatInterval: 3600,
            wakeNotificationCenter: NotificationCenter()
        )
        let updateService = AppUpdateService(
            releaseClient: StubGitHubReleaseClient(),
            updateController: StubAppUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.6.0"
        )
        let notificationCenter = NotificationCenter()
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: updateService,
            injectedGestureEngine: gestureEngine,
            notificationCenter: notificationCenter,
            terminationNotificationName: .testApplicationWillTerminate,
            showSettings: { _, _ in }
        )

        application.launch()
        XCTAssertTrue(scheduler.isRunning)

        notificationCenter.post(name: .testApplicationWillTerminate, object: nil)
        XCTAssertFalse(scheduler.isRunning)
    }

    func testQuitMenuItemStopsRunningUpdateScheduler() throws {
        let fileURL = try makeTemporaryConfigURL()
        let store = AppConfigurationStore(fileURL: fileURL)
        let permissionService = PermissionService(
            trustCheck: { true },
            permissionPrompt: {}
        )
        let eventTap = ApplicationSpyMouseEventTapController()
        let gestureEngine = GestureEngine(
            appConfigurationProvider: { AppConfiguration() },
            gestureConfigurationProvider: { GestureConfiguration.defaultTemplate },
            permissionService: permissionService,
            eventTap: eventTap
        )
        let suiteName = "test.app.quit-update.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let preferences = UpdatePreferencesStore(defaults: defaults)
        preferences.automaticUpdateFrequency = .weekly
        preferences.lastUpdateCheckDate = Date()
        let scheduler = UpdateScheduler(
            frequency: .weekly,
            heartbeatInterval: 3600,
            wakeNotificationCenter: NotificationCenter()
        )
        let updateService = AppUpdateService(
            releaseClient: StubGitHubReleaseClient(),
            updateController: StubAppUpdateController(),
            preferencesStore: preferences,
            scheduler: scheduler,
            currentAppVersion: "0.6.0"
        )
        var terminateCallCount = 0
        let application = GestureFlowApplication(
            appConfigurationStore: store,
            permissionService: permissionService,
            appUpdateService: updateService,
            injectedGestureEngine: gestureEngine,
            terminateApplication: { _ in terminateCallCount += 1 },
            showSettings: { _, _ in }
        )

        application.launch()
        XCTAssertTrue(scheduler.isRunning)

        application.statusBarController?.performMenuItem(tag: .quit)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertFalse(scheduler.isRunning)
    }

    private func makeDisabledAppUpdateService() -> AppUpdateService {
        let suiteName = "GestureFlowApplicationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
        }
        let preferencesStore = UpdatePreferencesStore(defaults: defaults)
        preferencesStore.automaticUpdateFrequency = .off
        return AppUpdateService(
            releaseClient: StubGitHubReleaseClient(),
            updateController: StubAppUpdateController(),
            preferencesStore: preferencesStore,
            scheduler: UpdateScheduler(
                frequency: .off,
                heartbeatInterval: 3600,
                wakeNotificationCenter: NotificationCenter()
            ),
            currentAppVersion: "0.0.0"
        )
    }

    private func makeTemporaryConfigURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        return directory.appendingPathComponent(ConfigurationFileNames.config)
    }
}

private final class ApplicationSpyMouseEventTapController: MouseEventTapControlling {
    var onGestureBegan: ((GestureTrigger, GesturePoint, ResolvedGestureTarget) -> Void)?
    var onGestureMoved: ((GesturePoint) -> Void)?
    var onGestureEnded: ((GestureTrigger, [GesturePoint]) -> Void)?
    var onGestureCancelled: (() -> Void)?
    var onRightClickTimeout: ((GesturePoint) -> Void)?
    var onRightClickTimeoutCleared: (() -> Void)?

    private let startResult: Bool
    private(set) var startCount = 0
    private(set) var stopCount = 0

    init(startResult: Bool = true) {
        self.startResult = startResult
    }

    func start() -> Bool {
        startCount += 1
        return startResult
    }

    func stop() {
        stopCount += 1
    }
}


private extension Notification.Name {
    static let testApplicationDidBecomeActive = Notification.Name("GestureFlowApplicationTests.didBecomeActive")
    static let testApplicationWillTerminate = Notification.Name("GestureFlowApplicationTests.willTerminate")
}

private struct StubGitHubReleaseClient: GitHubReleaseFetching {
    func fetchLatestRelease() async throws -> GitHubReleaseInfo {
        throw GitHubReleaseClientError.invalidResponse
    }
}

private final class StubAppUpdateController: AppUpdateControlling {
    let canCheckForUpdates = false

    func checkForUpdates(appcastURL: URL) {}
}
