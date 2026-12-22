import AppKit
import Foundation
import GestureFlowCore

enum GestureEngineFeedback: Equatable {
    case recognized(trigger: GestureTrigger, name: String)
    case unmatched(trigger: GestureTrigger, signature: GestureSignature)
    case rejected(trigger: GestureTrigger)
    case actionFailed(trigger: GestureTrigger, signature: GestureSignature, message: String)
}

final class GestureEngine {
    typealias AppConfigurationProvider = () -> AppConfiguration
    typealias GestureConfigurationProvider = () -> GestureConfiguration
    typealias FeedbackHandler = (GestureEngineFeedback) -> Void

    private let appConfigurationProvider: AppConfigurationProvider
    private let gestureConfigurationProvider: GestureConfigurationProvider
    private let permissionService: PermissionService
    private let eventTap: MouseEventTapControlling
    private let recognizer: GestureRecognizer
    private let matcher: GestureMatcher
    private let actionExecutor: ActionExecuting
    private let feedbackHandler: FeedbackHandler
    private let overlay: GestureOverlayDisplaying
    private let scheduleGestureCompletion: (@escaping () -> Void) -> Void
    private var isTimeoutMarkerVisible = false
    /// Resolved at gesture start (before the fullscreen overlay is shown) for stable under-mouse targeting.
    private var pendingGestureTarget: ResolvedGestureTarget?
    private var liveRecognizer = IncrementalGestureRecognizer()
    private var activeGestureTrigger: GestureTrigger?
    /// Memoizes the live match for the current gesture so a stable signature (the common case while
    /// dragging a straight segment) does not re-filter every configured gesture on each mouse sample.
    private var hasCachedLiveMatch = false
    private var cachedLiveMatchSignature: GestureSignature?
    private var cachedLiveMatchResult: GestureMatchResult = .none

    private(set) var isRunning = false

    init(
        appConfigurationProvider: @escaping AppConfigurationProvider,
        gestureConfigurationProvider: @escaping GestureConfigurationProvider,
        permissionService: PermissionService,
        eventTap: MouseEventTapControlling,
        recognizer: GestureRecognizer = GestureRecognizer(),
        matcher: GestureMatcher = GestureMatcher(),
        overlay: GestureOverlayDisplaying = NoopGestureOverlay(),
        actionExecutor: ActionExecuting = ActionExecutor(),
        feedbackHandler: @escaping FeedbackHandler = { feedback in
            print("GestureFlow feedback: \(feedback)")
        },
        scheduleGestureCompletion: @escaping (@escaping () -> Void) -> Void = {
            DispatchQueue.main.async(execute: $0)
        }
    ) {
        self.appConfigurationProvider = appConfigurationProvider
        self.gestureConfigurationProvider = gestureConfigurationProvider
        self.permissionService = permissionService
        self.eventTap = eventTap
        self.recognizer = recognizer
        self.matcher = matcher
        self.overlay = overlay
        self.actionExecutor = actionExecutor
        self.feedbackHandler = feedbackHandler
        self.scheduleGestureCompletion = scheduleGestureCompletion
        installCallbacks()
    }

    @discardableResult
    func start(promptIfUntrusted: Bool = true) -> Bool {
        guard !isRunning else { return true }
        guard permissionService.isAccessibilityTrusted else {
            if promptIfUntrusted {
                permissionService.promptForAccessibilityPermission()
            }
            return false
        }

        isRunning = eventTap.start()
        return isRunning
    }

    func stop() {
        guard isRunning else { return }
        eventTap.stop()
        isTimeoutMarkerVisible = false
        overlay.cancelGesture()
        isRunning = false
    }

    private func installCallbacks() {
        eventTap.onGestureBegan = { [weak self] trigger, point, gestureTarget in
            self?.clearTimeoutMarkerIfNeeded()
            self?.handleGestureBegan(trigger: trigger, at: point, gestureTarget: gestureTarget)
        }
        eventTap.onGestureMoved = { [weak self] point in
            self?.handleGestureMoved(to: point)
        }
        eventTap.onGestureEnded = { [weak self] trigger, points in
            self?.handleGestureEnded(trigger: trigger, points: points)
        }
        eventTap.onGestureCancelled = { [weak self] in
            self?.clearTimeoutMarkerIfNeeded()
            self?.pendingGestureTarget = nil
            self?.clearActiveGesture()
            self?.overlay.cancelGesture()
        }
        eventTap.onRightClickTimeout = { [weak self] point in
            self?.showTimeoutMarker(at: point)
        }
        eventTap.onRightClickTimeoutCleared = { [weak self] in
            self?.clearTimeoutMarkerIfNeeded()
        }
    }

    private func handleGestureBegan(
        trigger: GestureTrigger,
        at point: GesturePoint,
        gestureTarget: ResolvedGestureTarget
    ) {
        let work = { [self] in
            self.pendingGestureTarget = gestureTarget
            self.activeGestureTrigger = trigger
            self.liveRecognizer = IncrementalGestureRecognizer()
            self.liveRecognizer.append(point)
            self.resetLiveMatchCache()
            let appearance = GestureTrailAppearance(feedback: self.appConfigurationProvider().feedback)
            self.overlay.beginGesture(at: self.displayPoint(for: point), appearance: appearance)
            self.refreshLiveGestureFeedback(at: point)
        }
        runOnMain(work)
    }

    private func handleGestureMoved(to point: GesturePoint) {
        let work = { [self] in
            guard self.activeGestureTrigger != nil else { return }
            self.liveRecognizer.append(point)
            let displayPoint = self.displayPoint(for: point)
            self.overlay.appendGesturePoint(displayPoint)
            self.refreshLiveGestureFeedback(at: point)
        }
        runOnMain(work)
    }

    private func handleGestureEnded(trigger: GestureTrigger, points: [GesturePoint]) {
        runOnMain { [self] in
            let gestureTarget = self.pendingGestureTarget
            self.pendingGestureTarget = nil
            self.clearActiveGesture()
            self.clearTimeoutMarkerIfNeeded()
            // The tap reports the release from inside its event callback; activating the target and
            // delivering the shortcut there would hold the system mouse event stream until they finish.
            self.scheduleGestureCompletion { [weak self] in
                self?.finishGestureEnded(trigger: trigger, points: points, gestureTarget: gestureTarget)
            }
        }
    }

    private func finishGestureEnded(
        trigger: GestureTrigger,
        points: [GesturePoint],
        gestureTarget: ResolvedGestureTarget?
    ) {
        let completionPoint = points.last

        let hideAfter = overlayHideDelay()

        guard let signature = recognizer.recognize(points: points) else {
            overlay.completeGesture(with: .rejected, at: completionPoint, hideAfter: hideAfter)
            feedbackHandler(.rejected(trigger: trigger))
            return
        }

        guard let resolvedTarget = gestureTarget else {
            overlay.completeGesture(with: .rejected, at: completionPoint, hideAfter: hideAfter)
            feedbackHandler(.rejected(trigger: trigger))
            return
        }

        let targetPolicy = appConfigurationProvider().gestureTargetApplication
        let match = matcher.match(
            trigger: trigger,
            signature: signature,
            targetBundleIdentifier: resolvedTarget.bundleIdentifier,
            prefixPolicy: .disabled,
            in: gestureConfigurationProvider().gestures
        )
        let matchedGesture = match.gesture

        let requiresTargetApplication = matchedGesture?.action.requiresTargetApplication ?? true

        if targetPolicy == .underMouse, requiresTargetApplication, !resolvedTarget.isValid {
            let overlayCompletion: GestureOverlayCompletion = if let matchedGesture {
                .targetNotFound(
                    gestureID: matchedGesture.id,
                    storedName: matchedGesture.name
                )
            } else {
                .unmatched
            }
            reportGestureFailure(
                overlayCompletion: overlayCompletion,
                trigger: trigger,
                signature: signature,
                message: AppServices.localization.string(.engineUnderMouseTargetMissing),
                at: completionPoint
            )
            return
        }

        guard let gesture = matchedGesture else {
            overlay.completeGesture(with: .unmatched, at: completionPoint, hideAfter: hideAfter)
            feedbackHandler(.unmatched(trigger: trigger, signature: signature))
            return
        }

        guard gesture.action.isConfigured else {
            reportGestureFailure(
                overlayCompletion: .shortcutNotConfigured(
                    gestureID: gesture.id,
                    storedName: gesture.name
                ),
                trigger: trigger,
                signature: signature,
                message: "Action is not configured",
                at: completionPoint
            )
            return
        }

        let targetProcessIdentifier: pid_t?
        if gesture.action.requiresTargetApplication {
            guard let resolvedPID = resolvedTarget.processIdentifier else {
                reportGestureFailure(
                    overlayCompletion: .deliveryFailed(
                        gestureID: gesture.id,
                        storedName: gesture.name
                    ),
                    trigger: trigger,
                    signature: signature,
                    message: AppServices.localization.string(.engineTargetDeliveryFailed),
                    at: completionPoint
                )
                return
            }
            targetProcessIdentifier = resolvedPID
        } else {
            targetProcessIdentifier = resolvedTarget.processIdentifier
        }

        let gestureOrigin = points.first.map { CGPoint(x: $0.x, y: $0.y) }

        do {
            try actionExecutor.execute(
                gesture.action,
                targetProcessIdentifier: targetProcessIdentifier,
                targetBundleIdentifier: resolvedTarget.bundleIdentifier,
                gestureOriginScreenPoint: gestureOrigin
            )
        } catch {
            reportGestureFailure(
                overlayCompletion: .executionFailed(
                    gestureID: gesture.id,
                    storedName: gesture.name
                ),
                trigger: trigger,
                signature: signature,
                message: error.localizedDescription,
                at: completionPoint
            )
            return
        }

        overlay.completeGesture(
            with: .recognized(gestureID: gesture.id, storedName: gesture.name),
            at: completionPoint,
            hideAfter: hideAfter
        )
        feedbackHandler(
            .recognized(
                trigger: trigger,
                name: AppServices.localization.localizedGestureDisplayName(gesture)
            )
        )
    }

    private func overlayHideDelay() -> TimeInterval {
        let milliseconds = appConfigurationProvider().feedback.overlayHideDelayMilliseconds
        return TimeInterval(milliseconds) / 1000
    }

    private func reportGestureFailure(
        overlayCompletion: GestureOverlayCompletion,
        trigger: GestureTrigger,
        signature: GestureSignature,
        message: String,
        at completionPoint: GesturePoint?
    ) {
        let signatureDescription = signature.tokens.map(\.rawValue).joined(separator: ",")
        print(
            "[GestureFlow] 分发失败 trigger=\(trigger.rawValue) signature=\(signatureDescription) detail=\(message)"
        )
        overlay.completeGesture(
            with: overlayCompletion,
            at: completionPoint,
            hideAfter: overlayHideDelay()
        )
        feedbackHandler(
            .actionFailed(
                trigger: trigger,
                signature: signature,
                message: message
            )
        )
    }

    private func displayPoint(for point: GesturePoint) -> GesturePoint {
        point
    }

    private func refreshLiveGestureFeedback(at point: GesturePoint) {
        guard let trigger = activeGestureTrigger else { return }

        let partialSignature = liveRecognizer.signature
        let liveMatch = liveMatchResult(trigger: trigger, signature: partialSignature)
        let isHighlighted = liveMatch.gesture != nil
        let appearance = GestureTrailAppearance(
            feedback: appConfigurationProvider().feedback,
            isHighlighted: isHighlighted
        )
        let feedback: LiveGestureOverlayFeedback
        if let displayGesture = liveMatch.gesture {
            feedback = LiveGestureOverlayFeedback(
                message: nil,
                matchedGestureID: displayGesture.id,
                matchedGestureStoredName: displayGesture.name,
                showsCard: true
            )
        } else if partialSignature != nil {
            feedback = LiveGestureOverlayFeedback(
                message: AppServices.localization.string(.overlayUnmatchedGesture),
                showsCard: true
            )
        } else {
            feedback = LiveGestureOverlayFeedback(message: nil, showsCard: false)
        }

        overlay.updateLiveGesture(
            at: displayPoint(for: point),
            appearance: appearance,
            feedback: feedback
        )
    }

    private func liveMatchResult(
        trigger: GestureTrigger,
        signature: GestureSignature?
    ) -> GestureMatchResult {
        if hasCachedLiveMatch, cachedLiveMatchSignature == signature {
            return cachedLiveMatchResult
        }

        let result = matcher.match(
            trigger: trigger,
            signature: signature,
            targetBundleIdentifier: pendingGestureTarget?.bundleIdentifier,
            prefixPolicy: .fallbackToPrefix,
            in: gestureConfigurationProvider().gestures
        )
        hasCachedLiveMatch = true
        cachedLiveMatchSignature = signature
        cachedLiveMatchResult = result
        return result
    }

    private func resetLiveMatchCache() {
        hasCachedLiveMatch = false
        cachedLiveMatchSignature = nil
        cachedLiveMatchResult = .none
    }

    private func clearActiveGesture() {
        liveRecognizer = IncrementalGestureRecognizer()
        activeGestureTrigger = nil
        resetLiveMatchCache()
    }

    private func runOnMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    private func showTimeoutMarker(at point: GesturePoint) {
        let appearance = GestureTrailAppearance(feedback: appConfigurationProvider().feedback)
        isTimeoutMarkerVisible = true
        overlay.showMarker(
            GestureOverlayMarker(
                point: displayPoint(for: point),
                style: .timeoutOrigin
            ),
            appearance: appearance
        )
    }

    private func clearTimeoutMarkerIfNeeded() {
        guard isTimeoutMarkerVisible else { return }
        isTimeoutMarkerVisible = false
        overlay.clearMarker()
    }
}
