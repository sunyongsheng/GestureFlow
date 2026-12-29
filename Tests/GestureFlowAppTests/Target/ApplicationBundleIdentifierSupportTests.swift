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
            fileURLWithPath: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app",
            isDirectory: true
        )

        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: nestedURL),
            URL(fileURLWithPath: "/Applications/WeChat.app", isDirectory: true)
        )
    }

    func testEnclosingApplicationURLResolvesOutermostAppBundleForDeeplyNestedHelper() {
        let deeplyNestedURL = URL(
            fileURLWithPath: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app/Contents/Frameworks/WeChatAppEx Framework.framework/Versions/C/Helpers/WeApp.app",
            isDirectory: true
        )

        XCTAssertEqual(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: deeplyNestedURL),
            URL(fileURLWithPath: "/Applications/WeChat.app", isDirectory: true)
        )
    }

    func testEnclosingApplicationURLResolvesDirectoryURLForNonExistentAppPaths() {
        let expectedOuterAppURL = URL(
            fileURLWithPath: "/Applications/NonExistentOuter.app",
            isDirectory: true
        )
        let nestedAppWithoutDirectoryHint = URL(
            fileURLWithPath: "/Applications/NonExistentOuter.app/Contents/MacOS/NestedHelper.app",
            isDirectory: false
        )
        let nestedExecutableURL = URL(
            fileURLWithPath: "/Applications/NonExistentOuter.app/Contents/MacOS/NestedHelper.app/Contents/MacOS/NestedHelper",
            isDirectory: false
        )

        let resolvedFromNestedApp = ApplicationBundleIdentifierSupport.enclosingApplicationURL(
            for: nestedAppWithoutDirectoryHint
        )
        let resolvedFromExecutable = ApplicationBundleIdentifierSupport.enclosingApplicationURL(
            for: nestedExecutableURL
        )

        XCTAssertEqual(resolvedFromNestedApp, expectedOuterAppURL)
        XCTAssertEqual(resolvedFromNestedApp?.hasDirectoryPath, true)
        XCTAssertEqual(resolvedFromExecutable, expectedOuterAppURL)
        XCTAssertEqual(resolvedFromExecutable?.hasDirectoryPath, true)
    }

    func testEnclosingApplicationURLReturnsNilForTopLevelAppBundle() {
        let topLevelURL = URL(fileURLWithPath: "/Applications/WeChat.app", isDirectory: true)
        let nonExistentTopLevelURL = URL(
            fileURLWithPath: "/Applications/NonExistentOuter.app",
            isDirectory: false
        )

        XCTAssertNil(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: topLevelURL)
        )
        XCTAssertNil(
            ApplicationBundleIdentifierSupport.enclosingApplicationURL(for: nonExistentTopLevelURL)
        )
    }
}
