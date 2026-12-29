import AppKit
import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class AppDelegateTests: XCTestCase {
    func testSettingsWindowSceneIDUsesStableSettingsIdentifier() {
        XCTAssertEqual(SettingsWindowSceneIDs.settings, "settings")
    }

    func testApplicationDidFinishLaunching_startsCoordinatorWithoutCallingCustomRunLoop() {
        let coordinator = ApplicationCoordinatorSpy()
        let delegate = AppDelegate(makeApplicationController: { _, _ in coordinator })

        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification)
        )

        XCTAssertEqual(coordinator.launchCallCount, 1)
        XCTAssertEqual(coordinator.lastShouldPresentSettingsOnLaunch, true)
        XCTAssertTrue(delegate.applicationController === coordinator)
    }

    func testApplicationDidFinishLaunching_skipsSettingsWhenLaunchedAtLogin() {
        let coordinator = ApplicationCoordinatorSpy()
        let delegate = AppDelegate(
            launchReasonDetector: LaunchReasonDetectorStub(wasLaunchedAtLogin: true),
            makeApplicationController: { _, _ in coordinator }
        )

        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification)
        )

        XCTAssertEqual(coordinator.launchCallCount, 1)
        XCTAssertEqual(coordinator.lastShouldPresentSettingsOnLaunch, false)
    }

    func testApplicationDidFinishLaunching_presentsSettingsOnOrdinaryColdStart() {
        let coordinator = ApplicationCoordinatorSpy()
        let delegate = AppDelegate(
            launchReasonDetector: LaunchReasonDetectorStub(wasLaunchedAtLogin: false),
            makeApplicationController: { _, _ in coordinator }
        )

        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification)
        )

        XCTAssertEqual(coordinator.launchCallCount, 1)
        XCTAssertEqual(coordinator.lastShouldPresentSettingsOnLaunch, true)
    }

    func testAppDelegateExposesInjectedSettingsOpener() {
        let opener = SettingsWindowOpener(resolveOpenAction: { nil })
        let delegate = AppDelegate(
            settingsOpener: opener,
            makeApplicationController: { _, _ in ApplicationCoordinatorSpy() }
        )

        XCTAssertTrue(delegate.settingsOpener === opener)
    }

    func testAppDelegateExposesInjectedSettingsCoordinator() {
        let coordinator = SettingsWindowCoordinator()
        let delegate = AppDelegate(
            settingsCoordinator: coordinator,
            makeApplicationController: { _, _ in ApplicationCoordinatorSpy() }
        )

        XCTAssertTrue(delegate.settingsCoordinator === coordinator)
    }

    func testDefaultAppDelegateUsesSharedSettingsWindowDependencies() {
        let delegate = AppDelegate(makeApplicationController: { _, _ in ApplicationCoordinatorSpy() })

        XCTAssertTrue(delegate.settingsCoordinator === SettingsWindowDependencies.shared.coordinator)
        XCTAssertTrue(delegate.settingsOpener === SettingsWindowDependencies.shared.opener)
    }

    func testDefaultAppDelegateUsesSharedPresentationController() {
        let delegate = AppDelegate(makeApplicationController: { _, _ in ApplicationCoordinatorSpy() })

        XCTAssertTrue(delegate.presentationController === SettingsWindowDependencies.shared.presentationController)
    }

    func testDefaultInitUsesSharedSettingsWindowDependencies() {
        let delegate = AppDelegate()

        XCTAssertTrue(delegate.settingsCoordinator === SettingsWindowDependencies.shared.coordinator)
        XCTAssertTrue(delegate.settingsOpener === SettingsWindowDependencies.shared.opener)
        XCTAssertTrue(delegate.presentationController === SettingsWindowDependencies.shared.presentationController)
    }

    func testDefaultInitSkipsBootstrapUnderXCTest() {
        let delegate = AppDelegate()

        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification)
        )

        XCTAssertNil(delegate.applicationController)
    }

    func testCustomAppDelegateCanInjectPresentationController() {
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { _ in }
        )
        let delegate = AppDelegate(
            presentationController: presentationController,
            makeApplicationController: { _, _ in ApplicationCoordinatorSpy() }
        )

        XCTAssertTrue(delegate.presentationController === presentationController)
    }

    func testShowSettingsHandlerForLaunchInstallsViewModelWithoutOpeningSettingsWindow() {
        let coordinator = SettingsWindowCoordinator()
        var openCount = 0
        let opener = SettingsWindowOpener(resolveOpenAction: {
            { openCount += 1 }
        })
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { $0() }
        )
        let showSettings = AppDelegate.makeShowSettingsHandler(
            coordinator: coordinator,
            opener: opener,
            presentationController: presentationController,
            scheduleOnMain: { $0() }
        )
        let viewModel = makeSettingsViewModel()

        showSettings(viewModel, SettingsPresentationSource.launch)

        XCTAssertTrue(coordinator.viewModel === viewModel)
        XCTAssertEqual(openCount, 0)
    }

    func testShowSettingsHandlerForLaunchDefersForegroundPreparation() {
        let coordinator = SettingsWindowCoordinator()
        var scheduledBlocks: [() -> Void] = []
        let opener = SettingsWindowOpener(resolveOpenAction: { nil })
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { _ in }
        )
        let showSettings = AppDelegate.makeShowSettingsHandler(
            coordinator: coordinator,
            opener: opener,
            presentationController: presentationController,
            scheduleOnMain: { scheduledBlocks.append($0) }
        )
        let viewModel = makeSettingsViewModel()

        showSettings(viewModel, SettingsPresentationSource.launch)

        XCTAssertTrue(coordinator.viewModel === viewModel)
        XCTAssertEqual(scheduledBlocks.count, 1)
        XCTAssertEqual(presentationController.state, .accessoryBackground)

        scheduledBlocks.removeFirst()()

        XCTAssertEqual(presentationController.state, .promotingToForeground)
    }

    func testShowSettingsHandlerForMenuBarOpensSettingsWindow() {
        let coordinator = SettingsWindowCoordinator()
        var openCount = 0
        let opener = SettingsWindowOpener(resolveOpenAction: {
            { openCount += 1 }
        })
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in true },
            scheduleOnMain: { $0() }
        )
        let showSettings = AppDelegate.makeShowSettingsHandler(
            coordinator: coordinator,
            opener: opener,
            presentationController: presentationController,
            scheduleOnMain: { $0() }
        )
        let viewModel = makeSettingsViewModel()

        showSettings(viewModel, SettingsPresentationSource.menuBar)

        XCTAssertTrue(coordinator.viewModel === viewModel)
        XCTAssertEqual(openCount, 1)
    }

    func testShowSettingsHandlerForMenuBarPreparesForegroundBeforeOpeningWindow() {
        let coordinator = SettingsWindowCoordinator()
        var events: [String] = []
        let opener = SettingsWindowOpener(resolveOpenAction: {
            { events.append("open") }
        })
        let presentationController = AppPresentationController(
            application: .shared,
            setActivationPolicy: { _ in
                events.append("policy")
                return true
            },
            scheduleOnMain: { $0() }
        )
        let showSettings = AppDelegate.makeShowSettingsHandler(
            coordinator: coordinator,
            opener: opener,
            presentationController: presentationController,
            scheduleOnMain: { $0() }
        )

        showSettings(makeSettingsViewModel(), SettingsPresentationSource.menuBar)

        XCTAssertEqual(events, ["policy", "open"])
        XCTAssertEqual(presentationController.state, .promotingToForeground)
    }
}

private final class ApplicationCoordinatorSpy: GestureFlowApplicationCoordinating {
    private(set) var launchCallCount = 0
    private(set) var lastShouldPresentSettingsOnLaunch: Bool?

    func launch(shouldPresentSettingsOnLaunch: Bool) {
        launchCallCount += 1
        lastShouldPresentSettingsOnLaunch = shouldPresentSettingsOnLaunch
    }
}

private struct LaunchReasonDetectorStub: LaunchReasonDetecting {
    let wasLaunchedAtLogin: Bool
}

private func makeSettingsViewModel() -> SettingsViewModel {
    SettingsViewModel(
        loadResult: ConfigurationLoadResult(
            configuration: AppConfiguration(),
            didRecoverFromCorruption: false,
            backupURL: nil
        ),
        gestureConfiguration: .defaultTemplate,
        isRunning: false,
        isAccessibilityTrusted: true,
        saveConfiguration: { _ in },
        saveGestureConfiguration: { _ in },
        requestAccessibilityPermission: {},
        startGestureFlow: {},
        stopGestureFlow: {},
        quitApplication: {},
        pauseGestureRecognition: {},
        resumeGestureRecognition: {}
    )
}
