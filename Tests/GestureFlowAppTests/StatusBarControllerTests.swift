import XCTest
@testable import GestureFlowApp

final class StatusBarControllerTests: XCTestCase {
    func testMenuContainsSingleDynamicStartStopItem() {
        let controller = StatusBarController(actions: .stub, localization: LocalizationManager(language: .zhHans))

        XCTAssertEqual(
            controller.menuItemTitles,
            [
                "启动 GestureFlow",
                "设置…",
                "退出"
            ]
        )
    }

    func testDynamicMenuItemInvokesStartWhenStoppedAndStopWhenRunning() {
        var started = false
        var stopped = false
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: { started = true },
                stop: { stopped = true },
                openSettings: {},
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { $0() }
        )

        controller.performMenuItem(tag: .gestureFlow)
        controller.update(
            state: StatusBarState(isRunning: true, isAccessibilityTrusted: true)
        )
        controller.performMenuItem(tag: .gestureFlow)

        XCTAssertTrue(started)
        XCTAssertTrue(stopped)
    }

    func testSettingsMenuItemInvokesOpenSettingsAction() {
        var openedSettings = false
        var scheduledActions: [() -> Void] = []
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: {},
                stop: {},
                openSettings: { openedSettings = true },
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { scheduledActions.append($0) }
        )

        let item = NSMenuItem(
            title: "设置…",
            action: #selector(StatusBarController.openSettingsMenuItem(_:)),
            keyEquivalent: ""
        )
        item.tag = StatusBarMenuItemTag.settings.rawValue

        controller.openSettingsMenuItem(item)

        XCTAssertFalse(openedSettings)
        XCTAssertEqual(scheduledActions.count, 1)

        scheduledActions.removeFirst()()

        XCTAssertFalse(openedSettings)
        XCTAssertEqual(scheduledActions.count, 1)

        scheduledActions.removeFirst()()

        XCTAssertTrue(openedSettings)
    }

    func testSettingsMenuItemDoesNotUseSystemPreferencesSelector() {
        let controller = StatusBarController(actions: .stub, localization: LocalizationManager(language: .zhHans))

        XCTAssertEqual(
            controller.menuItemAction(tag: .settings),
            #selector(StatusBarController.openSettingsMenuItem(_:))
        )
    }

    func testQuitMenuItemInvokesQuitAction() {
        var quitCount = 0
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: {},
                stop: {},
                openSettings: {},
                quit: { quitCount += 1 }
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { $0() }
        )

        controller.performMenuItem(tag: .quit)

        XCTAssertEqual(quitCount, 1)
    }

    func testDynamicMenuItemTitleChangesWithRunningState() {
        let controller = StatusBarController(actions: .stub, localization: LocalizationManager(language: .zhHans))

        controller.update(
            state: StatusBarState(isRunning: false, isAccessibilityTrusted: true)
        )

        XCTAssertTrue(controller.menuItemTitles.contains("启动 GestureFlow"))
        XCTAssertFalse(controller.menuItemTitles.contains("停止 GestureFlow"))
        XCTAssertTrue(controller.isMenuItemEnabled(tag: .gestureFlow))

        controller.update(
            state: StatusBarState(isRunning: true, isAccessibilityTrusted: true)
        )

        XCTAssertFalse(controller.menuItemTitles.contains("启动 GestureFlow"))
        XCTAssertTrue(controller.menuItemTitles.contains("停止 GestureFlow"))
        XCTAssertTrue(controller.isMenuItemEnabled(tag: .gestureFlow))
    }

    func testStatusBarIconsLoadAsTemplateImages() {
        XCTAssertEqual(StatusBarIcon.image(isRunning: false).isTemplate, true)
        XCTAssertEqual(StatusBarIcon.image(isRunning: true).isTemplate, true)
    }

    func testPauseSubmenuVisibleOnlyWhenRunningAndInvokesPauseDuration() {
        var pausedDurations: [TimeInterval] = []
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: {},
                stop: {},
                pause: { pausedDurations.append($0) },
                openSettings: {},
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { $0() }
        )

        XCTAssertFalse(controller.menuItemTitles.contains("暂停"))

        controller.update(state: StatusBarState(isRunning: true, isAccessibilityTrusted: true))
        XCTAssertTrue(controller.menuItemTitles.contains("暂停"))
        XCTAssertEqual(controller.pauseSubmenuItemTitles, ["暂停 15 分钟", "暂停 1 小时"])

        controller.performMenuItem(tag: .pause15Minutes)
        controller.performMenuItem(tag: .pause1Hour)
        XCTAssertEqual(pausedDurations, [900, 3600])
    }

    func testPausedStateShowsResumeTitleAndInvokesStart() {
        var startedCount = 0
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: { startedCount += 1 },
                stop: {},
                openSettings: {},
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { $0() }
        )

        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 21
        components.hour = 15
        components.minute = 30
        let resumeDate = Calendar.current.date(from: components)!

        controller.update(
            state: StatusBarState(
                isRunning: false,
                isAccessibilityTrusted: true,
                pausedUntil: resumeDate
            )
        )

        XCTAssertTrue(controller.menuItemTitles.contains("恢复 GestureFlow（暂停至 15:30）"))
        XCTAssertFalse(controller.menuItemTitles.contains("暂停"))

        controller.performMenuItem(tag: .gestureFlow)
        XCTAssertEqual(startedCount, 1)
    }

    func testFrontmostApplicationMenuItemTogglesDisableAndEnableTitleAndInvokesAction() {
        var toggledBundleIdentifiers: [String] = []
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: {},
                stop: {},
                toggleIgnoreApplication: { toggledBundleIdentifiers.append($0) },
                openSettings: {},
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans),
            scheduleOnMain: { $0() }
        )

        let figma = StatusBarFrontmostApplication(bundleIdentifier: "com.figma.Desktop", name: "Figma")
        controller.update(
            state: StatusBarState(
                isRunning: true,
                isAccessibilityTrusted: true,
                frontmostApplication: figma,
                isFrontmostApplicationIgnored: false
            )
        )
        XCTAssertTrue(controller.menuItemTitles.contains("在 Figma 中禁用"))

        controller.performMenuItem(tag: .toggleIgnoreCurrentApp)
        XCTAssertEqual(toggledBundleIdentifiers, ["com.figma.Desktop"])

        controller.update(
            state: StatusBarState(
                isRunning: true,
                isAccessibilityTrusted: true,
                frontmostApplication: figma,
                isFrontmostApplicationIgnored: true
            )
        )
        XCTAssertTrue(controller.menuItemTitles.contains("在 Figma 中启用"))
    }

    func testMenuWillOpenInvokesRefreshStateCallback() {
        var refreshCount = 0
        let controller = StatusBarController(
            actions: StatusBarActions(
                start: {},
                stop: {},
                refreshStateForMenuOpen: { refreshCount += 1 },
                openSettings: {},
                quit: {}
            ),
            localization: LocalizationManager(language: .zhHans)
        )

        controller.menuWillOpen(NSMenu())
        XCTAssertEqual(refreshCount, 1)
    }
}

private extension StatusBarActions {
    static var stub: StatusBarActions {
        StatusBarActions(
            start: {},
            stop: {},
            openSettings: {},
            quit: {}
        )
    }
}
