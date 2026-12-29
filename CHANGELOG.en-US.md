# Changelog

All notable changes to GestureFlow are documented in this file.

## [0.6.1] - 2026-12-29

- Replaced the automatic update toggle in About settings with a check frequency picker (Off, Check Daily, Check Weekly, or Check Monthly).
- Improved automatic update scheduling so check intervals stay accurate across macOS sleep and wake, and prevented duplicate update checks and prompts.
- Fixed gestures on apps with embedded helper sub-apps potentially routing focus or shortcuts to a background helper instead of the host app window.

## [0.6.0] - 2026-12-24

- Redesigned the menu bar icon around the gesture trail.
- Unified the appearance of the gesture and action pickers.
- Fixed the Settings sidebar jumping when a section was expanded.
- Removed unwanted focus outlines from Settings buttons while preserving keyboard navigation.

## [0.5.0] - 2026-12-22

- Assign gestures to open apps or URLs, run system commands, launch macOS shortcuts, or execute shell scripts, in addition to sending keyboard shortcuts.
- Pause gestures for 15 minutes or an hour, or toggle gestures for the current app directly from the menu bar.
- Reorganize General and Advanced settings and make it easier to find apps in the ignored-app picker.
- Show English or Simplified Chinese release notes in the update dialog based on your language preferences.
- Prevent small middle-button movements from triggering unintended clicks or flashing the gesture overlay, while preserving ordinary middle clicks.
- Highlight conflicting gestures in Settings and allow disabled gestures’ shortcuts to be reused.

## [0.4.0] - 2026-10-06

- Use the liquid glass feedback card by default on macOS 26 and later for new installations and after restoring defaults; existing settings are kept.
- Make the liquid glass feedback card look closer to system glass with an edge highlight and a lighter shadow.
- Truncate long gesture names in the feedback card instead of letting them overflow.
- Reduce memory use while drawing gestures from about 330 MB to about 18 MB on a Retina display.
- Keep the trail and live feedback responsive during long gestures and with high polling rate mice.
- Stop mouse input from briefly stalling after a gesture that targets an app in the background.
- Prevent an unresponsive app under the pointer from freezing right clicks for several seconds.
- Speed up ordinary right clicks by looking up the target app only once a drag turns into a gesture.

## [0.3.0] - 2026-09-22

- Redesign the app icon with layered vector gesture artwork and adaptive Light / Dark colors in Icon Composer.
- Add a separate Debug icon badge and refine spacing between gesture strokes.
- Release a held right mouse button when the event tap is disabled to prevent a stuck button state.
- Stabilize settings-window close tests in CI.

## [0.2.10] - 2026-07-17

- Keep the settings window closed when the app is launched at login.
- Fix the settings window opening from the menu bar without taking keyboard focus when another app is frontmost.
- Avoid repeatedly forcing app activation when opening settings from the menu bar.

## [0.2.9] - 2026-07-10

- Reduce CPU usage during gesture drawing by redrawing only the new trail segment instead of the full overlay surface.
- Cache live gesture matching and screen geometry to avoid redundant work on each mouse sample.
- Unify the update check flow through Sparkle in both Debug and Release builds.
- Fix manual "Check for Updates" to skip a redundant GitHub fetch and delegate directly to Sparkle.

## [0.2.8] - 2026-06-25

- Move app language storage from YAML config to UserDefaults so Sparkle's update dialog follows the app language setting.
- Remove trailing periods from all localized UI strings.

## [0.2.7] - 2026-06-25

- Display release notes in the update dialog when a new version is detected.
- Always check for updates on cold launch when automatic updates are enabled, then restart the periodic check timer.
- Make update check interval configurable via `update.checkIntervalHours` in the configuration file (default 168 hours).
- Add menu bar icon visibility toggle in General settings.

## [0.2.6] - 2026-06-23

- Fix gestures on inactive app windows being incorrectly dispatched to the app underneath due to a coordinate system mismatch in accessibility hit testing.

## [0.2.5] - 2026-06-23

- Fix keyboard shortcuts being sent to the wrong window in apps with helper subprocesses: shortcuts like Cmd+W now correctly target the frontmost child window instead of the main window.
- Fix Auto Layout constraint warnings on startup caused by the feedback card view being initialized with zero frame.

## [0.2.4] - 2026-06-22

- Fix gesture trail and feedback popup not appearing on non-primary Spaces (virtual desktops).
- Fix gesture trail and feedback popup not rendering on external displays by using per-screen overlay panels.
- Fix gesture trail offset on non-primary screens when displays have different vertical positions.
- Fix CI build failure caused by missing `Local.xcconfig`.

## [0.2.3] - 2026-06-04

- Fix Sparkle falsely reporting “up to date” when a newer release exists: write `CFBundleVersion` to `sparkle:version` in `appcast.xml` and use `sparkle:shortVersionString` for marketing version checks.

## [0.2.2] - 2026-06-04

- Fetch the latest `appcast.xml` via GitHub release download URL instead of the REST API to avoid HTTP 403 rate limits.
- Allow **Check for Updates** in development builds (appcast check and alerts); Sparkle install remains disabled in Debug.

## [0.2.1] - 2026-06-04

- Fix manual **Check for Updates** on the About page: show a loading indicator, an up-to-date alert, and clear error messages when the GitHub release or appcast metadata is unavailable.

## [0.2.0] - 2026-06-04

- Add in-app updates on the About page: manual **Check for Updates** and an **Automatic Updates** toggle (checks every 7 days while the app is running).
- Discover new releases via the GitHub Releases API and install through Sparkle with the standard update UI.
- Generate a signed `appcast.xml` during the release CI workflow for update verification.

## [0.1.0] - 2026-06-03

- Initial public release workflow with self-signed distribution.
