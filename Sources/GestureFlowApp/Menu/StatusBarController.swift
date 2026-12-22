import AppKit
import Combine

enum StatusBarMenuItemTag: Int {
    case gestureFlow = 1001
    case settings = 1002
    case quit = 1003
    case pause = 1004
    case pause15Minutes = 1005
    case pause1Hour = 1006
    case toggleIgnoreCurrentApp = 1007
}

struct StatusBarFrontmostApplication: Equatable {
    var bundleIdentifier: String
    var name: String
}

struct StatusBarState: Equatable {
    var isRunning: Bool
    var isAccessibilityTrusted: Bool
    var pausedUntil: Date? = nil
    var frontmostApplication: StatusBarFrontmostApplication? = nil
    var isFrontmostApplicationIgnored: Bool = false
}

struct StatusBarActions {
    var start: () -> Void
    var stop: () -> Void
    var pause: (TimeInterval) -> Void = { _ in }
    var toggleIgnoreApplication: (String) -> Void = { _ in }
    var refreshStateForMenuOpen: () -> Void = {}
    var openSettings: () -> Void
    var quit: () -> Void
}

final class StatusBarController: NSObject, NSMenuDelegate {
    private static let pauseTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private let statusItem: NSStatusItem
    private let actions: StatusBarActions
    private let localization: LocalizationManager
    private let scheduleOnMain: (@escaping () -> Void) -> Void
    private let menu = NSMenu()
    private let pauseSubmenu = NSMenu()
    private let quickActionsSeparator = NSMenuItem.separator()
    private var dismissMenuTracking: () -> Void
    private var languageObserver: AnyCancellable?
    private(set) var menuState = StatusBarState(
        isRunning: false,
        isAccessibilityTrusted: false
    )

    var menuItemTitles: [String] {
        menu.items.compactMap { ($0.isSeparatorItem || $0.isHidden) ? nil : $0.title }
    }

    var pauseSubmenuItemTitles: [String] {
        pauseSubmenu.items.compactMap { ($0.isSeparatorItem || $0.isHidden) ? nil : $0.title }
    }

    init(
        statusBar: NSStatusBar = .system,
        actions: StatusBarActions,
        localization: LocalizationManager,
        scheduleOnMain: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }
    ) {
        self.statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        self.actions = actions
        self.localization = localization
        self.scheduleOnMain = scheduleOnMain
        self.dismissMenuTracking = {}
        super.init()
        configureStatusItem()
        configureMenu()
        languageObserver = localization.objectWillChange.sink { [weak self] _ in
            self?.refreshLocalizedStrings()
        }
        self.dismissMenuTracking = { [weak menu = self.menu] in
            menu?.cancelTracking()
        }
    }

    deinit {
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func performMenuItem(title: String) {
        guard let item = menu.item(withTitle: title) else { return }
        handleMenuItem(item)
    }

    func performMenuItem(tag: StatusBarMenuItemTag) {
        guard let item = menuItem(withTag: tag) else { return }
        handleMenuItem(item)
    }

    var isVisible: Bool {
        get { statusItem.isVisible }
        set { statusItem.isVisible = newValue }
    }

    func update(state: StatusBarState) {
        menuState = state
        if let gestureFlowItem = menuItem(withTag: .gestureFlow) {
            if state.isRunning {
                gestureFlowItem.title = localization.string(.statusBarStop)
            } else if let pausedUntil = state.pausedUntil {
                let formattedTime = Self.pauseTimeFormatter.string(from: pausedUntil)
                gestureFlowItem.title = localization.format(.statusBarResumeWithTime, formattedTime)
            } else {
                gestureFlowItem.title = localization.string(.statusBarStart)
            }
            gestureFlowItem.isEnabled = true
        }
        if let pauseItem = menuItem(withTag: .pause) {
            pauseItem.title = localization.string(.statusBarPause)
            pauseItem.isHidden = !state.isRunning
        }
        if let ignoreItem = menuItem(withTag: .toggleIgnoreCurrentApp) {
            if let frontmostApp = state.frontmostApplication {
                ignoreItem.title = state.isFrontmostApplicationIgnored
                    ? localization.format(.statusBarEnableInApp, frontmostApp.name)
                    : localization.format(.statusBarDisableInApp, frontmostApp.name)
                ignoreItem.isHidden = false
            } else {
                ignoreItem.isHidden = true
            }
        }
        let isPauseHidden = menuItem(withTag: .pause)?.isHidden ?? true
        let isIgnoreHidden = menuItem(withTag: .toggleIgnoreCurrentApp)?.isHidden ?? true
        quickActionsSeparator.isHidden = isPauseHidden && isIgnoreHidden
        applyStatusItemIcon(isRunning: state.isRunning)
        statusItem.button?.toolTip = localization.string(.statusBarToolTip)
    }

    func refreshLocalizedStrings() {
        if let pause15Item = menuItem(withTag: .pause15Minutes) {
            pause15Item.title = localization.string(.statusBarPause15Minutes)
        }
        if let pause1HourItem = menuItem(withTag: .pause1Hour) {
            pause1HourItem.title = localization.string(.statusBarPause1Hour)
        }
        if let settingsItem = menuItem(withTag: .settings) {
            settingsItem.title = localization.string(.statusBarSettings)
        }
        if let quitItem = menuItem(withTag: .quit) {
            quitItem.title = localization.string(.statusBarQuit)
        }
        update(state: menuState)
    }

    func isMenuItemEnabled(title: String) -> Bool {
        menu.item(withTitle: title)?.isEnabled ?? false
    }

    func isMenuItemEnabled(tag: StatusBarMenuItemTag) -> Bool {
        menuItem(withTag: tag)?.isEnabled ?? false
    }

    func menuItemAction(tag: StatusBarMenuItemTag) -> Selector? {
        menuItem(withTag: tag)?.action
    }

    func simulateDeferredSettingsDispatchForTesting() {
        deferMenuAction(tag: .settings)
    }

    private func menuItem(withTag tag: StatusBarMenuItemTag) -> NSMenuItem? {
        menu.item(withTag: tag.rawValue) ?? pauseSubmenu.item(withTag: tag.rawValue)
    }

    private func configureStatusItem() {
        applyStatusItemIcon(isRunning: menuState.isRunning)
        statusItem.button?.toolTip = localization.string(.statusBarToolTip)
        statusItem.menu = menu
    }

    private func applyStatusItemIcon(isRunning: Bool) {
        statusItem.button?.title = ""
        statusItem.button?.image = StatusBarIcon.image(isRunning: isRunning)
        statusItem.button?.imagePosition = .imageOnly
    }

    private func configureMenu() {
        menu.delegate = self
        menu.removeAllItems()
        pauseSubmenu.removeAllItems()

        addItem(
            title: localization.string(.statusBarStart),
            action: #selector(toggleGestureFlow),
            tag: StatusBarMenuItemTag.gestureFlow.rawValue
        )

        let pause15Item = makeItem(
            title: localization.string(.statusBarPause15Minutes),
            action: #selector(pauseFor15Minutes),
            tag: StatusBarMenuItemTag.pause15Minutes.rawValue
        )
        let pause1HourItem = makeItem(
            title: localization.string(.statusBarPause1Hour),
            action: #selector(pauseFor1Hour),
            tag: StatusBarMenuItemTag.pause1Hour.rawValue
        )
        pauseSubmenu.addItem(pause15Item)
        pauseSubmenu.addItem(pause1HourItem)

        let pauseMenuItem = NSMenuItem(
            title: localization.string(.statusBarPause),
            action: nil,
            keyEquivalent: ""
        )
        pauseMenuItem.tag = StatusBarMenuItemTag.pause.rawValue
        pauseMenuItem.submenu = pauseSubmenu
        pauseMenuItem.isHidden = true
        menu.addItem(pauseMenuItem)

        let toggleIgnoreItem = makeItem(
            title: "",
            action: #selector(toggleIgnoreCurrentApplication),
            tag: StatusBarMenuItemTag.toggleIgnoreCurrentApp.rawValue
        )
        toggleIgnoreItem.isHidden = true
        menu.addItem(toggleIgnoreItem)

        quickActionsSeparator.isHidden = true
        menu.addItem(quickActionsSeparator)

        addItem(
            title: localization.string(.statusBarSettings),
            action: #selector(openSettingsMenuItem),
            tag: StatusBarMenuItemTag.settings.rawValue
        )
        menu.addItem(.separator())
        addItem(
            title: localization.string(.statusBarQuit),
            action: #selector(quit),
            tag: StatusBarMenuItemTag.quit.rawValue
        )
    }

    private func addItem(title: String, action: Selector, tag: Int = 0) {
        menu.addItem(makeItem(title: title, action: action, tag: tag))
    }

    private func makeItem(title: String, action: Selector, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.tag = tag
        return item
    }

    private func handleMenuItem(_ item: NSMenuItem) {
        switch StatusBarMenuItemTag(rawValue: item.tag) {
        case .gestureFlow:
            if menuState.isRunning {
                actions.stop()
            } else {
                actions.start()
            }
        case .pause15Minutes:
            actions.pause(15 * 60)
        case .pause1Hour:
            actions.pause(60 * 60)
        case .toggleIgnoreCurrentApp:
            if let bundleIdentifier = menuState.frontmostApplication?.bundleIdentifier {
                actions.toggleIgnoreApplication(bundleIdentifier)
            }
        case .settings:
            actions.openSettings()
        case .quit:
            actions.quit()
        case .pause, nil:
            break
        }
    }

    @objc private func toggleGestureFlow(_ sender: NSMenuItem) {
        handleMenuItem(sender)
    }

    @objc private func pauseFor15Minutes(_ sender: NSMenuItem) {
        handleMenuItem(sender)
    }

    @objc private func pauseFor1Hour(_ sender: NSMenuItem) {
        handleMenuItem(sender)
    }

    @objc private func toggleIgnoreCurrentApplication(_ sender: NSMenuItem) {
        handleMenuItem(sender)
    }

    @objc func openSettingsMenuItem(_ sender: NSMenuItem) {
        sender.image = nil
        dismissMenuTracking()
        deferMenuAction(tag: .settings)
    }

    func menuWillOpen(_ menu: NSMenu) {
        actions.refreshStateForMenuOpen()
    }

    func menuDidClose(_ menu: NSMenu) {}

    private func deferMenuAction(tag: StatusBarMenuItemTag) {
        guard let item = self.menu.item(withTag: tag.rawValue) else { return }
        scheduleOnMain { [weak self] in
            guard let self else { return }
            self.scheduleOnMain { [weak self] in
                guard let self else { return }
                self.handleMenuItem(item)
            }
        }
    }

    @objc private func quit(_ sender: NSMenuItem) {
        handleMenuItem(sender)
    }
}
