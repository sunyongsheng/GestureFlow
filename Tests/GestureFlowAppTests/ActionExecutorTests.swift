import AppKit
import CoreGraphics
import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class ActionExecutorTests: XCTestCase {
    func testKeyboardShortcutPostsKeyDownAndKeyUpWithMappedModifiers() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let executor = ActionExecutor(keyEventPoster: keyEventPoster)

        try executor.execute(
            .keyboardShortcut(
                KeyboardShortcutAction(
                    keyCode: 12,
                    modifiers: [.command, .shift, .option, .control]
                )
            ),
            targetProcessIdentifier: nil,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        let expectedFlags: CGEventFlags = [
            .maskCommand,
            .maskShift,
            .maskAlternate,
            .maskControl
        ]
        XCTAssertEqual(
            keyEventPoster.events,
            [
                .init(keyCode: 12, flags: expectedFlags, isKeyDown: true),
                .init(keyCode: 12, flags: expectedFlags, isKeyDown: false)
            ]
        )
    }

    func testOpenApplicationResolvesBundleIdentifierAndOpensApplicationURL() throws {
        let workspace = SpyWorkspaceOpener()
        let appURL = URL(fileURLWithPath: "/Applications/Finder.app")
        workspace.applicationURLsByBundleIdentifier["com.apple.finder"] = appURL
        let executor = ActionExecutor(workspaceOpener: workspace)

        try executor.execute(
            .openApplication(
                OpenApplicationAction(bundleIdentifier: "com.apple.finder")
            ),
            targetProcessIdentifier: nil,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        XCTAssertEqual(workspace.openedApplicationURLs, [appURL])
    }

    func testOpenApplicationThrowsWhenBundleIdentifierCannotBeResolved() {
        let workspace = SpyWorkspaceOpener()
        let executor = ActionExecutor(workspaceOpener: workspace)

        XCTAssertThrowsError(
            try executor.execute(
                .openApplication(
                    OpenApplicationAction(bundleIdentifier: "missing.bundle")
                ),
                targetProcessIdentifier: nil,
                targetBundleIdentifier: nil,
                gestureOriginScreenPoint: nil
            )
        ) { error in
            XCTAssertEqual(
                error as? ActionExecutionError,
                .applicationNotFound(bundleIdentifier: "missing.bundle")
            )
        }
    }

    func testOpenURLUsesWorkspaceURLAdapter() throws {
        let workspace = SpyWorkspaceOpener()
        let url = URL(string: "https://example.com")!
        let executor = ActionExecutor(workspaceOpener: workspace)

        try executor.execute(
            .openURL(OpenURLAction(url: url)),
            targetProcessIdentifier: nil,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        XCTAssertEqual(workspace.openedURLs, [url])
    }

    func testKeyboardShortcutPostsToCurrentProcessWhenTargetIsSelf() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let applicationActivator = SpyApplicationActivator()
        let currentPID: pid_t = 42
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            applicationActivator: applicationActivator,
            currentProcessIdentifier: currentPID
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: currentPID,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        XCTAssertEqual(applicationActivator.activateCount, 1)
        XCTAssertEqual(
            keyEventPoster.postedEvents.map(\.targetProcessIdentifier),
            [currentPID, currentPID]
        )
    }

    func testKeyboardShortcutActivatesTargetProcessBeforePosting() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let windowRaiser = SpyTargetWindowRaiser()
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(frontmost: nil),
            windowRaiser: windowRaiser,
            activationWaiter: ImmediateActivationWaiter()
        )
        let targetPID: pid_t = 432

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: targetPID,
            targetBundleIdentifier: "com.example.app",
            gestureOriginScreenPoint: CGPoint(x: 100, y: 200)
        )

        XCTAssertEqual(processActivator.activatedProcessIdentifiers, [targetPID])
        XCTAssertEqual(
            keyEventPoster.postedEvents.map(\.targetProcessIdentifier),
            [targetPID, targetPID]
        )
    }

    func testKeyboardShortcutRaisesWindowAtGestureOriginBeforePosting() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let windowRaiser = SpyTargetWindowRaiser()
        let targetPID: pid_t = 432
        let originPoint = CGPoint(x: 300, y: 400)
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(frontmost: nil),
            windowRaiser: windowRaiser,
            activationWaiter: ImmediateActivationWaiter()
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: targetPID,
            targetBundleIdentifier: "com.example.app",
            gestureOriginScreenPoint: originPoint
        )

        XCTAssertEqual(windowRaiser.raisedWindows.count, 1)
        XCTAssertEqual(windowRaiser.raisedWindows[0].screenPoint, originPoint)
        XCTAssertEqual(windowRaiser.raisedWindows[0].processIdentifier, targetPID)
    }

    func testKeyboardShortcutSkipsWindowRaiseWhenNoGestureOrigin() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let windowRaiser = SpyTargetWindowRaiser()
        let targetPID: pid_t = 432
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(frontmost: nil),
            windowRaiser: windowRaiser,
            activationWaiter: ImmediateActivationWaiter()
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: targetPID,
            targetBundleIdentifier: "com.example.app",
            gestureOriginScreenPoint: nil
        )

        XCTAssertTrue(windowRaiser.raisedWindows.isEmpty)
    }

    func testKeyboardShortcutDefersWindowRaiseAndPostUntilTargetActivates() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let windowRaiser = SpyTargetWindowRaiser()
        let activationWaiter = ManualActivationWaiter()
        let targetPID: pid_t = 432
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(
                frontmost: FrontmostApplicationInfo(processIdentifier: 7, bundleIdentifier: "com.example.other")
            ),
            windowRaiser: windowRaiser,
            activationWaiter: activationWaiter
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: targetPID,
            targetBundleIdentifier: "com.example.app",
            gestureOriginScreenPoint: CGPoint(x: 300, y: 400)
        )

        XCTAssertEqual(processActivator.activatedProcessIdentifiers, [targetPID])
        XCTAssertEqual(activationWaiter.waitedProcessIdentifiers, [targetPID])
        XCTAssertTrue(windowRaiser.raisedWindows.isEmpty)
        XCTAssertTrue(keyEventPoster.postedEvents.isEmpty)

        activationWaiter.completeActivations()

        XCTAssertEqual(windowRaiser.raisedWindows.map(\.processIdentifier), [targetPID])
        XCTAssertEqual(
            keyEventPoster.postedEvents.map(\.targetProcessIdentifier),
            [targetPID, targetPID]
        )
    }

    func testKeyboardShortcutPostsWithoutWaitingWhenTargetIsFrontmost() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let activationWaiter = ManualActivationWaiter()
        let targetPID: pid_t = 432
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(
                frontmost: FrontmostApplicationInfo(processIdentifier: targetPID, bundleIdentifier: "com.example.app")
            ),
            activationWaiter: activationWaiter
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 9, modifiers: [.command])),
            targetProcessIdentifier: targetPID,
            targetBundleIdentifier: "com.example.app",
            gestureOriginScreenPoint: CGPoint(x: 300, y: 400)
        )

        XCTAssertTrue(processActivator.activatedProcessIdentifiers.isEmpty)
        XCTAssertTrue(activationWaiter.waitedProcessIdentifiers.isEmpty)
        XCTAssertEqual(
            keyEventPoster.postedEvents.map(\.targetProcessIdentifier),
            [targetPID, targetPID]
        )
    }

    func testKeyboardShortcutSkipsActivationWhenFrontmostIsNestedSubApplicationOfTarget() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let processActivator = SpyProcessActivator()
        let activationWaiter = ManualActivationWaiter()
        let hostPID: pid_t = 13310
        let nestedHelperPID: pid_t = 67004
        let executor = ActionExecutor(
            keyEventPoster: keyEventPoster,
            processActivator: processActivator,
            frontmostQuery: StubFrontmostApplicationQuery(
                frontmost: FrontmostApplicationInfo(
                    processIdentifier: nestedHelperPID,
                    bundleIdentifier: "com.tencent.flue.WeApp",
                    enclosingBundleIdentifier: "com.tencent.xinWeChat"
                )
            ),
            activationWaiter: activationWaiter
        )

        try executor.execute(
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 13, modifiers: [.command])),
            targetProcessIdentifier: hostPID,
            targetBundleIdentifier: "com.tencent.xinWeChat",
            gestureOriginScreenPoint: CGPoint(x: 300, y: 400)
        )

        XCTAssertTrue(processActivator.activatedProcessIdentifiers.isEmpty)
        XCTAssertTrue(activationWaiter.waitedProcessIdentifiers.isEmpty)
        XCTAssertEqual(
            keyEventPoster.postedEvents.map(\.targetProcessIdentifier),
            [nestedHelperPID, nestedHelperPID]
        )
    }

    func testWorkspaceActivationWaiterDeliversOnceWhenTargetActivates() {
        let notificationCenter = NotificationCenter()
        let waiter = WorkspaceActivationWaiter(notificationCenter: notificationCenter, timeout: 10)
        let application = NSRunningApplication.current
        var deliveredCount = 0

        waiter.waitForActivation(processIdentifier: application.processIdentifier, bundleIdentifier: nil) {
            deliveredCount += 1
        }
        for _ in 0..<2 {
            notificationCenter.post(
                name: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                userInfo: [NSWorkspace.applicationUserInfoKey: application]
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }

        XCTAssertEqual(deliveredCount, 1)
    }

    func testWorkspaceActivationWaiterIgnoresOtherApplications() {
        let notificationCenter = NotificationCenter()
        let waiter = WorkspaceActivationWaiter(notificationCenter: notificationCenter, timeout: 10)
        var deliveredCount = 0

        waiter.waitForActivation(processIdentifier: -2, bundleIdentifier: "com.example.absent") {
            deliveredCount += 1
        }
        notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current]
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(deliveredCount, 0)
    }

    func testWorkspaceActivationWaiterDeliversAfterTimeout() {
        let waiter = WorkspaceActivationWaiter(notificationCenter: NotificationCenter(), timeout: 0.05)
        let delivered = expectation(description: "delivered after timeout")

        waiter.waitForActivation(processIdentifier: -1, bundleIdentifier: nil) {
            delivered.fulfill()
        }

        wait(for: [delivered], timeout: 1)
    }

    func testShowDesktopRunsMissionControlWithArgument1() throws {
        let commandRunner = SpySystemCommandRunner()
        let executor = ActionExecutor(systemCommandRunner: commandRunner)

        try executor.execute(
            .systemCommand(.showDesktop),
            targetProcessIdentifier: nil,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        XCTAssertEqual(
            commandRunner.requests,
            [
                SystemCommandRequest(
                    executableURL: URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"),
                    arguments: ["1"],
                    timeoutSeconds: 5
                )
            ]
        )
    }

    func testMissionControlAndAppExposeRunMissionControlBinary() throws {
        let commandRunner = SpySystemCommandRunner()
        let executor = ActionExecutor(systemCommandRunner: commandRunner)

        try executor.execute(.systemCommand(.missionControl))
        try executor.execute(.systemCommand(.appExpose))

        XCTAssertEqual(
            commandRunner.requests,
            [
                SystemCommandRequest(
                    executableURL: URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"),
                    arguments: [],
                    timeoutSeconds: 5
                ),
                SystemCommandRequest(
                    executableURL: URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"),
                    arguments: ["2"],
                    timeoutSeconds: 5
                )
            ]
        )
    }

    func testLockScreenPostsControlCommandQShortcut() throws {
        let keyEventPoster = SpyKeyboardEventPoster()
        let executor = ActionExecutor(keyEventPoster: keyEventPoster)

        try executor.execute(
            .systemCommand(.lockScreen),
            targetProcessIdentifier: nil,
            targetBundleIdentifier: nil,
            gestureOriginScreenPoint: nil
        )

        XCTAssertEqual(
            keyEventPoster.events,
            [
                .init(keyCode: 12, flags: [.maskControl, .maskCommand], isKeyDown: true),
                .init(keyCode: 12, flags: [.maskControl, .maskCommand], isKeyDown: false)
            ]
        )
    }

    func testLaunchpadFallsBackToAppsApplicationWhenLaunchpadMissing() throws {
        let workspace = SpyWorkspaceOpener()
        let executor = ActionExecutor(
            workspaceOpener: workspace,
            fileExists: { _ in false }
        )

        try executor.execute(.systemCommand(.launchpad))

        XCTAssertEqual(
            workspace.openedApplicationURLs,
            [URL(fileURLWithPath: "/System/Applications/Apps.app")]
        )
    }

    func testRunShortcutInvokesShortcutsCLIAndOptionallyPassesClipboard() throws {
        let commandRunner = SpySystemCommandRunner()
        let executor = ActionExecutor(
            systemCommandRunner: commandRunner,
            pasteboardTextProvider: { "hello" }
        )

        try executor.execute(.runShortcut(RunShortcutAction(shortcutName: "Translate", passClipboardText: true)))

        XCTAssertEqual(
            commandRunner.requests,
            [
                SystemCommandRequest(
                    executableURL: URL(fileURLWithPath: "/usr/bin/shortcuts"),
                    arguments: ["run", "Translate"],
                    standardInput: Data("hello".utf8),
                    timeoutSeconds: 30
                )
            ]
        )
    }

    func testShellScriptSplitsInterpreterAndPassesTimeout() throws {
        let commandRunner = SpySystemCommandRunner()
        let executor = ActionExecutor(systemCommandRunner: commandRunner)

        try executor.execute(
            .shellScript(
                ShellScriptAction(
                    shell: "/usr/bin/env python3",
                    script: "print(1)",
                    timeoutSeconds: 15
                )
            )
        )

        XCTAssertEqual(
            commandRunner.requests,
            [
                SystemCommandRequest(
                    executableURL: URL(fileURLWithPath: "/usr/bin/env"),
                    arguments: ["python3", "-c", "print(1)"],
                    timeoutSeconds: 15
                )
            ]
        )
    }
}

private struct PostedKeyboardEvent: Equatable {
    var event: KeyboardEventPost
    var targetProcessIdentifier: pid_t?
}

private final class SpyApplicationActivator: ApplicationActivating {
    private(set) var activateCount = 0

    func activateCurrentApplication() {
        activateCount += 1
    }
}

private final class SpyProcessActivator: ProcessActivating {
    private(set) var activatedProcessIdentifiers: [pid_t] = []

    @discardableResult
    func activate(processIdentifier: pid_t, bundleIdentifier: String?) -> Bool {
        activatedProcessIdentifiers.append(processIdentifier)
        return true
    }
}

private final class SpyKeyboardEventPoster: KeyboardEventPosting {
    private(set) var events: [KeyboardEventPost] = []
    private(set) var postedEvents: [PostedKeyboardEvent] = []

    func post(_ event: KeyboardEventPost, targetProcessIdentifier: pid_t?) throws {
        events.append(event)
        postedEvents.append(
            PostedKeyboardEvent(
                event: event,
                targetProcessIdentifier: targetProcessIdentifier
            )
        )
    }
}

private final class SpyWorkspaceOpener: WorkspaceOpening {
    var applicationURLsByBundleIdentifier: [String: URL] = [:]
    private(set) var openedApplicationURLs: [URL] = []
    private(set) var openedURLs: [URL] = []

    func applicationURL(forBundleIdentifier bundleIdentifier: String) -> URL? {
        applicationURLsByBundleIdentifier[bundleIdentifier]
    }

    func openApplication(at applicationURL: URL) throws {
        openedApplicationURLs.append(applicationURL)
    }

    func open(_ url: URL) -> Bool {
        openedURLs.append(url)
        return true
    }
}

private final class SpyTargetWindowRaiser: TargetWindowRaising {
    struct RaisedWindow: Equatable {
        var screenPoint: CGPoint
        var processIdentifier: pid_t
    }

    private(set) var raisedWindows: [RaisedWindow] = []

    func raiseWindow(at screenPoint: CGPoint, for processIdentifier: pid_t) {
        raisedWindows.append(RaisedWindow(screenPoint: screenPoint, processIdentifier: processIdentifier))
    }
}

private struct StubFrontmostApplicationQuery: FrontmostApplicationQuerying {
    let frontmost: FrontmostApplicationInfo?

    func frontmostApplication() -> FrontmostApplicationInfo? {
        frontmost
    }
}

private struct ImmediateActivationWaiter: TargetActivationWaiting {
    func waitForActivation(
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        then deliver: @escaping () -> Void
    ) {
        deliver()
    }
}

private final class ManualActivationWaiter: TargetActivationWaiting {
    private(set) var waitedProcessIdentifiers: [pid_t] = []
    private var pendingDeliveries: [() -> Void] = []

    func waitForActivation(
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        then deliver: @escaping () -> Void
    ) {
        waitedProcessIdentifiers.append(processIdentifier)
        pendingDeliveries.append(deliver)
    }

    func completeActivations() {
        let deliveries = pendingDeliveries
        pendingDeliveries = []
        deliveries.forEach { $0() }
    }
}

private final class SpySystemCommandRunner: SystemCommandRunning {
    private(set) var requests: [SystemCommandRequest] = []

    func run(_ request: SystemCommandRequest) throws {
        requests.append(request)
    }
}
