import Foundation
import SwiftUI

@main
enum GestureFlowEntryPoint {
    static func main() {
        if AppDelegate.isRunningUnitTests {
            TestHostApp.main()
        } else {
            GestureFlowShellApp.main()
        }
    }
}

private struct TestHostApp: App {
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

struct GestureFlowShellApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Settings UI is hosted by a value-bound WindowGroup (not SwiftUI's Settings scene).
        // Reopen with the same `value` brings the existing window forward instead of spawning another.
        SettingsHostedWindowScene(coordinator: SettingsWindowDependencies.shared.coordinator)
            .commands {
                SettingsWindowCommands()
            }
    }
}

private struct SettingsHostedWindowScene: Scene {
    let coordinator: SettingsWindowCoordinator

    var body: some Scene {
        WindowGroup(
            id: SettingsWindowSceneIDs.settings,
            for: String.self
        ) { _ in
            SettingsRootView(coordinator: coordinator)
        } defaultValue: {
            SettingsWindowSceneIDs.settingsInstance
        }
        .defaultSize(
            width: SettingsWindowMetrics.defaultContentSize.width,
            height: SettingsWindowMetrics.defaultContentSize.height
        )
    }
}

private struct SettingsWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button(AppServices.localization.string(.settingsCommandSettings)) {
                SettingsWindowFrontmostPresenter.activateExistingOrOpen {
                    openWindow(
                        id: SettingsWindowSceneIDs.settings,
                        value: SettingsWindowSceneIDs.settingsInstance
                    )
                }
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }
}
