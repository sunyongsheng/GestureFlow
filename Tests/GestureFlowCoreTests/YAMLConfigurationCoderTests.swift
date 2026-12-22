import XCTest
@testable import GestureFlowCore

final class YAMLConfigurationCoderTests: XCTestCase {
    func testEncodesAndDecodesAppConfiguration() throws {
        let configuration = AppConfiguration(
            isEnabled: true,
            feedback: FeedbackConfiguration(
                trailColorHex: "#AABBCC",
                trailWidth: 5,
                trailOpacity: 0.5
            )
        )

        let data = try YAMLConfigurationCoder.encode(configuration)
        let decoded = try YAMLConfigurationCoder.decode(AppConfiguration.self, from: data)

        XCTAssertEqual(decoded, configuration)
    }

    func testEncodesNonASCIIGestureNamesAsLiteralUTF8() throws {
        let configuration = GestureConfiguration(
            gestures: [
                GestureDefinition(
                    name: "关闭窗口",
                    trigger: .rightMouse,
                    signature: GestureSignature(tokens: [.down, .right]),
                    shortcut: KeyboardShortcutAction(keyCode: 13, modifiers: [.command])
                )
            ]
        )

        let data = try YAMLConfigurationCoder.encode(configuration)
        let yaml = try XCTUnwrap(String(data: data, encoding: .utf8))

        XCTAssertTrue(yaml.contains("关闭窗口"))
        XCTAssertFalse(yaml.contains("\\u"))
    }

    func testEncodesAndDecodesAllGestureActionTypes() throws {
        let actions: [GestureAction] = [
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 13, modifiers: [.command, .shift])),
            .openApplication(OpenApplicationAction(bundleIdentifier: "com.apple.Terminal")),
            .openURL(OpenURLAction(url: URL(string: "https://github.com/notifications")!)),
            .systemCommand(.missionControl),
            .runShortcut(RunShortcutAction(shortcutName: "截图翻译", passClipboardText: true)),
            .shellScript(ShellScriptAction(shell: "/bin/zsh", script: "pbpaste | jq .", timeoutSeconds: 15))
        ]

        let configuration = GestureConfiguration(
            gestures: actions.enumerated().map { index, action in
                GestureDefinition(
                    name: "Action \(index)",
                    trigger: .rightMouse,
                    signature: GestureSignature(tokens: [.right]),
                    action: action
                )
            }
        )

        let data = try YAMLConfigurationCoder.encode(configuration)
        let decoded = try YAMLConfigurationCoder.decode(GestureConfiguration.self, from: data)

        XCTAssertEqual(decoded.gestures.map(\.action), actions)
    }

    func testDecodesLegacyShortcutFieldForBackwardCompatibility() throws {
        let legacyYAML = """
        gestures:
          - id: A7C4E1B2-3D5F-4A89-9C0E-1F2A3B4C5D6E
            name: Close Window
            isEnabled: true
            trigger: rightMouse
            signature:
              tokens:
                - D
                - R
            shortcut:
              keyCode: 13
              modifiers:
                - command
        """

        let decoded = try YAMLConfigurationCoder.decode(
            GestureConfiguration.self,
            from: Data(legacyYAML.utf8)
        )

        XCTAssertEqual(decoded.gestures.count, 1)
        XCTAssertEqual(
            decoded.gestures[0].action,
            .keyboardShortcut(KeyboardShortcutAction(keyCode: 13, modifiers: [.command]))
        )
    }
}
