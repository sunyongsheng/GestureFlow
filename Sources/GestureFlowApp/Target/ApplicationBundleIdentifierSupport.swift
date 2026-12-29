import AppKit
import Foundation

enum ApplicationBundleIdentifierSupport {
    static func parentBundleIdentifier(forHelperBundleIdentifier bundleIdentifier: String) -> String? {
        let lowercased = bundleIdentifier.lowercased()
        guard let helperRange = lowercased.range(of: ".helper") else {
            return nil
        }
        let endIndex = bundleIdentifier.index(
            bundleIdentifier.startIndex,
            offsetBy: lowercased.distance(from: lowercased.startIndex, to: helperRange.lowerBound)
        )
        let parent = String(bundleIdentifier[..<endIndex])
        return parent.isEmpty ? nil : parent
    }

    /// Returns the outermost enclosing `.app` bundle URL strictly containing `bundleURL`, if any.
    static func enclosingApplicationURL(for bundleURL: URL) -> URL? {
        var outermostAppURL: URL?
        var current = bundleURL.standardizedFileURL.deletingLastPathComponent()

        while !current.path.isEmpty && current.path != "/" {
            if current.pathExtension.lowercased() == "app" {
                outermostAppURL = current
            }
            let parent = current.deletingLastPathComponent()
            if parent == current {
                break
            }
            current = parent
        }

        return outermostAppURL
    }

    /// Returns the bundle identifier of the outermost enclosing `.app` for a non-regular nested
    /// helper/sub-application process (for example, `WeChatAppEx.app` embedded inside `WeChat.app`).
    /// Regular apps (such as `Simulator.app` inside `Xcode.app`) are left untouched.
    static func enclosingParentBundleIdentifier(
        for application: NSRunningApplication,
        bundleIdentifierLoader: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier }
    ) -> String? {
        guard application.activationPolicy != .regular,
              let processURL = application.bundleURL ?? application.executableURL,
              let enclosingURL = enclosingApplicationURL(for: processURL),
              let parentBundleIdentifier = bundleIdentifierLoader(enclosingURL),
              parentBundleIdentifier != application.bundleIdentifier else {
            return nil
        }
        return parentBundleIdentifier
    }
}
