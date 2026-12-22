import Foundation

public struct GestureDefinition: Codable, Equatable, Identifiable {
    public var id: UUID
    public var targetBundleIdentifier: String?
    public var name: String?
    public var isEnabled: Bool
    public var trigger: GestureTrigger
    public var signature: GestureSignature
    public var action: GestureAction
    public var source: GestureSource

    /// Convenience bridge for keyboard-shortcut gestures and legacy callers.
    public var shortcut: KeyboardShortcutAction {
        get {
            if case let .keyboardShortcut(shortcut) = action {
                return shortcut
            }
            return KeyboardShortcutAction(keyCode: 0, modifiers: [])
        }
        set {
            action = .keyboardShortcut(newValue)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case targetBundleIdentifier
        case name
        case isEnabled
        case trigger
        case signature
        case action
        case shortcut
    }

    public init(
        id: UUID = UUID(),
        targetBundleIdentifier: String? = nil,
        name: String? = nil,
        isEnabled: Bool = true,
        trigger: GestureTrigger,
        signature: GestureSignature,
        action: GestureAction,
        source: GestureSource = .custom
    ) {
        self.id = id
        self.targetBundleIdentifier = targetBundleIdentifier
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.signature = signature
        self.action = action
        self.source = source
    }

    public init(
        id: UUID = UUID(),
        targetBundleIdentifier: String? = nil,
        name: String? = nil,
        isEnabled: Bool = true,
        trigger: GestureTrigger,
        signature: GestureSignature,
        shortcut: KeyboardShortcutAction,
        source: GestureSource = .custom
    ) {
        self.init(
            id: id,
            targetBundleIdentifier: targetBundleIdentifier,
            name: name,
            isEnabled: isEnabled,
            trigger: trigger,
            signature: signature,
            action: .keyboardShortcut(shortcut),
            source: source
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        targetBundleIdentifier = try container.decodeIfPresent(String.self, forKey: .targetBundleIdentifier)
        let decodedName = try container.decodeIfPresent(String.self, forKey: .name)
        name = decodedName.flatMap { $0.isEmpty ? nil : $0 }
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        trigger = try container.decode(GestureTrigger.self, forKey: .trigger)
        signature = try container.decode(GestureSignature.self, forKey: .signature)
        if let decodedAction = try container.decodeIfPresent(GestureAction.self, forKey: .action) {
            action = decodedAction
        } else {
            let legacyShortcut = try container.decode(KeyboardShortcutAction.self, forKey: .shortcut)
            action = .keyboardShortcut(legacyShortcut)
        }
        source = .custom
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(targetBundleIdentifier, forKey: .targetBundleIdentifier)
        if let name, !name.isEmpty {
            try container.encode(name, forKey: .name)
        }
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(trigger, forKey: .trigger)
        try container.encode(signature, forKey: .signature)
        try container.encode(action, forKey: .action)
    }
}

public enum GestureTrigger: String, Codable, Equatable, CaseIterable {
    case rightMouse
    case middleMouse
}

public struct GestureSignature: Codable, Equatable, Hashable {
    public var tokens: [GestureDirection]

    public init(tokens: [GestureDirection]) {
        self.tokens = tokens
    }
}

public enum GestureDirection: String, Codable, Equatable, Hashable, CaseIterable {
    case up = "U"
    case down = "D"
    case left = "L"
    case right = "R"

    public var chineseDisplayName: String {
        switch self {
        case .up:
            return "上"
        case .down:
            return "下"
        case .left:
            return "左"
        case .right:
            return "右"
        }
    }
}

public extension GestureSignature {
    var chineseDisplayName: String {
        tokens.map(\.chineseDisplayName).joined(separator: "、")
    }
}

public struct KeyboardShortcutAction: Codable, Equatable {
    public var keyCode: UInt16
    public var modifiers: [KeyboardModifier]

    public init(keyCode: UInt16, modifiers: [KeyboardModifier]) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Recorded shortcuts always include at least one modifier (e.g. ⌘A uses keyCode 0).
    public var isRecorded: Bool {
        !modifiers.isEmpty
    }
}

public enum KeyboardModifier: String, Codable, Equatable, CaseIterable {
    case command
    case option
    case control
    case shift
}

public enum GestureActionKind: String, Codable, Equatable, CaseIterable, Identifiable {
    case keyboardShortcut
    case openApplication
    case openURL
    case systemCommand
    case runShortcut
    case shellScript

    public var id: String { rawValue }
}

public enum GestureAction: Equatable {
    case keyboardShortcut(KeyboardShortcutAction)
    case openApplication(OpenApplicationAction)
    case openURL(OpenURLAction)
    case systemCommand(SystemCommandAction)
    case runShortcut(RunShortcutAction)
    case shellScript(ShellScriptAction)

    public var kind: GestureActionKind {
        switch self {
        case .keyboardShortcut:
            return .keyboardShortcut
        case .openApplication:
            return .openApplication
        case .openURL:
            return .openURL
        case .systemCommand:
            return .systemCommand
        case .runShortcut:
            return .runShortcut
        case .shellScript:
            return .shellScript
        }
    }

    public var isConfigured: Bool {
        switch self {
        case let .keyboardShortcut(shortcut):
            return shortcut.isRecorded
        case let .openApplication(application):
            return !application.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let .openURL(urlAction):
            guard let scheme = urlAction.url.scheme else { return false }
            return !scheme.isEmpty
        case .systemCommand:
            return true
        case let .runShortcut(shortcut):
            return !shortcut.shortcutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case let .shellScript(script):
            return !script.script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Whether executing this action requires a resolved target application process.
    public var requiresTargetApplication: Bool {
        switch self {
        case .keyboardShortcut:
            return true
        case .openApplication, .openURL, .systemCommand, .runShortcut, .shellScript:
            return false
        }
    }
}

extension GestureAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case keyCode
        case modifiers
        case bundleIdentifier
        case url
        case command
        case shortcutName
        case passClipboardText
        case shell
        case script
        case timeoutSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(GestureActionKind.self, forKey: .type)
        switch kind {
        case .keyboardShortcut:
            let keyCode = try container.decode(UInt16.self, forKey: .keyCode)
            let modifiers = try container.decode([KeyboardModifier].self, forKey: .modifiers)
            self = .keyboardShortcut(KeyboardShortcutAction(keyCode: keyCode, modifiers: modifiers))
        case .openApplication:
            let bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
            self = .openApplication(OpenApplicationAction(bundleIdentifier: bundleIdentifier))
        case .openURL:
            let url = try container.decode(URL.self, forKey: .url)
            self = .openURL(OpenURLAction(url: url))
        case .systemCommand:
            let command = try container.decode(SystemCommandAction.self, forKey: .command)
            self = .systemCommand(command)
        case .runShortcut:
            let shortcutName = try container.decode(String.self, forKey: .shortcutName)
            let passClipboardText = try container.decodeIfPresent(Bool.self, forKey: .passClipboardText) ?? false
            self = .runShortcut(
                RunShortcutAction(shortcutName: shortcutName, passClipboardText: passClipboardText)
            )
        case .shellScript:
            let shell = try container.decodeIfPresent(String.self, forKey: .shell) ?? ShellScriptAction.defaultShell
            let script = try container.decode(String.self, forKey: .script)
            let timeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .timeoutSeconds)
                ?? ShellScriptAction.defaultTimeoutSeconds
            self = .shellScript(
                ShellScriptAction(shell: shell, script: script, timeoutSeconds: timeoutSeconds)
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .type)
        switch self {
        case let .keyboardShortcut(shortcut):
            try container.encode(shortcut.keyCode, forKey: .keyCode)
            try container.encode(shortcut.modifiers, forKey: .modifiers)
        case let .openApplication(application):
            try container.encode(application.bundleIdentifier, forKey: .bundleIdentifier)
        case let .openURL(urlAction):
            try container.encode(urlAction.url, forKey: .url)
        case let .systemCommand(command):
            try container.encode(command, forKey: .command)
        case let .runShortcut(shortcut):
            try container.encode(shortcut.shortcutName, forKey: .shortcutName)
            if shortcut.passClipboardText {
                try container.encode(shortcut.passClipboardText, forKey: .passClipboardText)
            }
        case let .shellScript(script):
            try container.encode(script.shell, forKey: .shell)
            try container.encode(script.script, forKey: .script)
            try container.encode(script.timeoutSeconds, forKey: .timeoutSeconds)
        }
    }
}

public struct OpenApplicationAction: Codable, Equatable {
    public var bundleIdentifier: String

    public init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
    }
}

public struct OpenURLAction: Codable, Equatable {
    public var url: URL

    public init(url: URL) {
        self.url = url
    }
}

public enum SystemCommandAction: String, Codable, Equatable, CaseIterable {
    case showDesktop
    case lockScreen
    case missionControl
    case appExpose
    case launchpad
}

public struct RunShortcutAction: Codable, Equatable {
    public var shortcutName: String
    public var passClipboardText: Bool

    public init(shortcutName: String, passClipboardText: Bool = false) {
        self.shortcutName = shortcutName
        self.passClipboardText = passClipboardText
    }
}

public struct ShellScriptAction: Codable, Equatable {
    public static let defaultShell = "/bin/zsh"
    public static let defaultTimeoutSeconds = 10
    public static let availableShells = ["/bin/zsh", "/bin/bash", "/usr/bin/env python3"]
    public static let availableTimeouts = [5, 10, 30]

    public var shell: String
    public var script: String
    public var timeoutSeconds: Int

    public init(
        shell: String = ShellScriptAction.defaultShell,
        script: String,
        timeoutSeconds: Int = ShellScriptAction.defaultTimeoutSeconds
    ) {
        self.shell = shell
        self.script = script
        self.timeoutSeconds = timeoutSeconds
    }
}
