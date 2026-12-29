import XCTest
@testable import GestureFlowApp

final class ApplicationBundleIdentifierSupportTests: XCTestCase {
    func testParentBundleIdentifierStripsHelperSuffix() {
        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.parentBundleIdentifier(
                forHelperBundleIdentifier: "com.cursor.app.helper"
            ),
            "com.cursor.app"
        )
    }

    func testParentBundleIdentifierStripsNestedHelperSuffix() {
        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.parentBundleIdentifier(
                forHelperBundleIdentifier: "com.google.Chrome.helper.renderer"
            ),
            "com.google.Chrome"
        )
    }

    func testParentBundleIdentifierReturnsNilForNonHelperBundle() {
        XCTAssertNil(
            ApplicationBundleIdentifierSupport.parentBundleIdentifier(
                forHelperBundleIdentifier: "com.google.Chrome"
            )
        )
    }

    func testEnclosingApplicationURLResolvesOuterAppBundleForNestedSubApplication() {
        let nestedURL = URL(
            fileURLWithPath: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app"
        )

        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: nestedURL),
            URL(fileURLWithPath: "/Applications/WeChat.app")
        )
    }

    func testEnclosingApplicationURLResolvesOutermostAppBundleForDeeplyNestedHelper() {
        let deeplyNestedURL = URL(
            fileURLWithPath: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app/Contents/Frameworks/WeChatAppEx Framework.framework/Versions/C/Helpers/WeApp.app"
        )

        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: deeplyNestedURL),
            URL(fileURLWithPath: "/Applications/WeChat.app")
        )
    }

    func testEnclosingApplicationURLReturnsNilForTopLevelAppBundle() {
        let topLevelURL = URL(fileURLWithPath: "/Applications/WeChat.app")

        XCTAssertNil(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: topLevelURL)
        )
    }
}
