import AppKit
import CoreGraphics
import Foundation
import GestureFlowCore

enum MouseEventTapDecision: Equatable {
    case passEvent
    case suppressEvent
}

enum MouseEventTapInput: Equatable {
    case rightMouseDown(at: GesturePoint)
    case rightMouseDragged(to: GesturePoint)
    case rightMouseUp(at: GesturePoint)
    case middleMouseDown(at: GesturePoint)
    case middleMouseDragged(to: GesturePoint)
    case middleMouseUp(at: GesturePoint)
    case tapDisabledByTimeout
    case tapDisabledByUserInput
}

protocol MouseEventTapControlling: AnyObject {
    var onGestureBegan: ((GestureTrigger, GesturePoint, ResolvedGestureTarget) -> Void)? { get set }
    var onGestureMoved: ((GesturePoint) -> Void)? { get set }
    var onGestureEnded: ((GestureTrigger, [GesturePoint]) -> Void)? { get set }
    var onGestureCancelled: (() -> Void)? { get set }
    var onRightClickTimeout: ((GesturePoint) -> Void)? { get set }
    var onRightClickTimeoutCleared: (() -> Void)? { get set }

    func start() -> Bool
    func stop()
}

final class MouseEventTap: MouseEventTapControlling {
    private static let syntheticEventSignature: Int64 = 0x47465731

    var onGestureBegan: ((GestureTrigger, GesturePoint, ResolvedGestureTarget) -> Void)?
    var onGestureMoved: ((GesturePoint) -> Void)?
    var onGestureEnded: ((GestureTrigger, [GesturePoint]) -> Void)?
    var onGestureCancelled: (() -> Void)?
    var onRightClickTimeout: ((GesturePoint) -> Void)?
    var onRightClickTimeoutCleared: (() -> Void)?

    private let triggerConfigurationProvider: () -> GestureTriggerConfiguration
    private let gestureActivationGate: (GesturePoint) -> GestureActivation?
    private let eventTapEnabler: (Bool) -> Void
    private let screenFramesProvider: () -> [CGRect]
    private let desktopFrameProvider: () -> CGRect
    private let syntheticClickPoster: (GestureTrigger, GesturePoint) -> Void
    private let mouseButtonResetter: (GestureTrigger, GesturePoint) -> Void
    private let nowProvider: () -> TimeInterval
    private let holdTimeoutScheduler: (TimeInterval, @escaping () -> Void) -> DispatchWorkItem
    private var pendingClick: PendingClick?
    private var activeGesture: ActiveGesture?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var acceptsCGEvents = true
    private var pendingMouseButtonReset: PendingMouseButtonReset?
    private var pendingClickTimeoutWorkItem: DispatchWorkItem?
    private var suppressedTriggerUntilUp: GestureTrigger?
    private var timedOutClickTrigger: GestureTrigger?
    /// Cached main-screen height used for Quartz→AppKit Y flipping on every incoming event.
    /// Invalidated when the screen configuration changes.
    private var cachedMainScreenHeight: CGFloat?
    private var screenParametersObserver: NSObjectProtocol?

    init(
        triggerConfigurationProvider: @escaping () -> GestureTriggerConfiguration,
        gestureActivationGate: @escaping (GesturePoint) -> GestureActivation?,
        eventTapEnabler: @escaping (Bool) -> Void = { _ in },
        screenFramesProvider: @escaping () -> [CGRect] = {
            NSScreen.screens.map(\.frame)
        },
        desktopFrameProvider: @escaping () -> CGRect = {
            NSScreen.screens
                .map(\.frame)
                .reduce(NSScreen.main?.frame ?? .zero) { partial, frame in
                    partial.union(frame)
                }
        },
        syntheticClickPoster: ((GestureTrigger, GesturePoint) -> Void)? = nil,
        mouseButtonResetter: ((GestureTrigger, GesturePoint) -> Void)? = nil,
        nowProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        holdTimeoutScheduler: @escaping (TimeInterval, @escaping () -> Void) -> DispatchWorkItem = { delay, action in
            let workItem = DispatchWorkItem(block: action)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
            return workItem
        }
    ) {
        let resolvedSyntheticClickPoster = syntheticClickPoster
            ?? MouseEventTap.makeSyntheticClickPoster(
                screenFramesProvider: screenFramesProvider,
                desktopFrameProvider: desktopFrameProvider
            )
        let resolvedMouseButtonResetter = mouseButtonResetter
            ?? MouseEventTap.makeMouseButtonResetter(
                screenFramesProvider: screenFramesProvider,
                desktopFrameProvider: desktopFrameProvider
            )
        self.syntheticClickPoster = resolvedSyntheticClickPoster
        self.mouseButtonResetter = resolvedMouseButtonResetter
        self.triggerConfigurationProvider = triggerConfigurationProvider
        self.gestureActivationGate = gestureActivationGate
        self.eventTapEnabler = eventTapEnabler
        self.screenFramesProvider = screenFramesProvider
        self.desktopFrameProvider = desktopFrameProvider
        self.nowProvider = nowProvider
        self.holdTimeoutScheduler = holdTimeoutScheduler
    }

    deinit {
        stop()
    }

    func start() -> Bool {
        guard eventTap == nil else { return true }

        let mask = [
            CGEventType.rightMouseDown,
            .rightMouseDragged,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseDragged,
            .otherMouseUp
        ].reduce(CGEventMask(0)) { result, type in
            result | (CGEventMask(1) << type.rawValue)
        }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }

            let tap = Unmanaged<MouseEventTap>
                .fromOpaque(userInfo)
                .takeUnretainedValue()
            let decision = tap.handleIncomingCGEvent(type: type, event: event)
            return decision == .suppressEvent ? nil : Unmanaged.passUnretained(event)
        }

        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0) else {
            CFMachPortInvalidate(createdTap)
            return false
        }

        eventTap = createdTap
        runLoopSource = source
        acceptsCGEvents = true
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        setEventTapEnabled(true)
        observeScreenParameterChangesIfNeeded()
        return true
    }

    func stop() {
        let buttonReset = pendingMouseButtonReset
            ?? activeGesture.flatMap { gesture in
                gesture.points.last.map {
                    PendingMouseButtonReset(trigger: gesture.trigger, point: $0)
                }
            }
            ?? pendingClick.flatMap { pending in
                pending.points.last.map {
                    PendingMouseButtonReset(trigger: pending.trigger, point: $0)
                }
            }
        acceptsCGEvents = false
        cancelPendingClickTimeout()

        if let eventTap {
            setEventTapEnabled(false)
            CFMachPortInvalidate(eventTap)
        }

        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        }

        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        cachedMainScreenHeight = nil

        eventTap = nil
        runLoopSource = nil
        pendingClick = nil
        activeGesture = nil
        pendingMouseButtonReset = nil
        suppressedTriggerUntilUp = nil
        clearClickTimeoutIfNeeded()
        buttonReset.map(releaseMouseButtonIfNeeded)
    }

    private func observeScreenParameterChangesIfNeeded() {
        guard screenParametersObserver == nil else { return }
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cachedMainScreenHeight = nil
        }
    }

    func handle(_ input: MouseEventTapInput) -> MouseEventTapDecision {
        switch input {
        case let .rightMouseDown(point):
            return beginPendingClick(trigger: .rightMouse, at: point)
        case let .rightMouseDragged(point):
            return moveGesture(trigger: .rightMouse, to: point)
        case let .rightMouseUp(point):
            return endGesture(trigger: .rightMouse, at: point)
        case let .middleMouseDown(point):
            return beginPendingClick(trigger: .middleMouse, at: point)
        case let .middleMouseDragged(point):
            return moveGesture(trigger: .middleMouse, to: point)
        case let .middleMouseUp(point):
            return endGesture(trigger: .middleMouse, at: point)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            return recoverFromDisabledEvent()
        }
    }

    func handleIncomingCGEvent(type: CGEventType, event: CGEvent) -> MouseEventTapDecision {
        guard acceptsCGEvents else { return .passEvent }
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventSignature {
            return .passEvent
        }
        guard let input = semanticInput(from: type, event: event) else {
            return .passEvent
        }
        return handle(input)
    }

    private func semanticInput(from type: CGEventType, event: CGEvent) -> MouseEventTapInput? {
        let point = appKitScreenPoint(from: event.location)

        switch type {
        case .rightMouseDown:
            return .rightMouseDown(at: point)
        case .rightMouseDragged:
            return .rightMouseDragged(to: point)
        case .rightMouseUp:
            return .rightMouseUp(at: point)
        case .otherMouseDown where event.mouseButtonNumber == 2:
            return .middleMouseDown(at: point)
        case .otherMouseDragged where event.mouseButtonNumber == 2
            || activeGesture?.trigger == .middleMouse
            || pendingClick?.trigger == .middleMouse
            || suppressedTriggerUntilUp == .middleMouse:
            return .middleMouseDragged(to: point)
        case .otherMouseUp where event.mouseButtonNumber == 2:
            return .middleMouseUp(at: point)
        case .tapDisabledByTimeout:
            return .tapDisabledByTimeout
        case .tapDisabledByUserInput:
            return .tapDisabledByUserInput
        default:
            return nil
        }
    }

    private func beginPendingClick(trigger: GestureTrigger, at point: GesturePoint) -> MouseEventTapDecision {
        guard let activation = gestureActivationGate(point) else {
            return .passEvent
        }

        if suppressedTriggerUntilUp == trigger {
            suppressedTriggerUntilUp = nil
        }
        clearClickTimeoutIfNeeded()
        pendingClick = PendingClick(
            trigger: trigger,
            origin: point,
            points: [point],
            beganAt: nowProvider(),
            exceededHoldTimeout: false,
            activation: activation
        )
        pendingMouseButtonReset = nil
        schedulePendingClickTimeout()
        return .suppressEvent
    }

    private func moveGesture(trigger: GestureTrigger, to point: GesturePoint) -> MouseEventTapDecision {
        if suppressedTriggerUntilUp == trigger {
            return .suppressEvent
        }

        if var gesture = activeGesture, gesture.trigger == trigger {
            guard shouldAcceptSample(point, after: gesture.points) else {
                return .suppressEvent
            }
            gesture.points.append(point)
            activeGesture = gesture
            onGestureMoved?(point)
            return .suppressEvent
        }

        guard var pending = pendingClick, pending.trigger == trigger else { return .passEvent }
        guard shouldAcceptSample(point, after: pending.points) else {
            return .suppressEvent
        }
        pending.points.append(point)

        if pendingHasExceededHoldTimeout(&pending) {
            cancelPendingClickTimeout()
            pendingClick = nil
            suppressedTriggerUntilUp = trigger
            clearClickTimeoutIfNeeded()
            replaySyntheticClickDuringHeldSequence(trigger: trigger, at: point)
            return .suppressEvent
        }

        pendingClick = pending

        guard pathLength(of: pending.points) >= currentTriggerConfiguration().movementThreshold else {
            return .suppressEvent
        }

        cancelPendingClickTimeout()
        pendingClick = nil
        promotePendingClickToGesture(pending)
        return .suppressEvent
    }

    private func endGesture(trigger: GestureTrigger, at point: GesturePoint) -> MouseEventTapDecision {
        if suppressedTriggerUntilUp == trigger {
            suppressedTriggerUntilUp = nil
            return .suppressEvent
        }

        if var gesture = activeGesture, gesture.trigger == trigger {
            if shouldAcceptSample(point, after: gesture.points) {
                gesture.points.append(point)
            }
            activeGesture = nil
            clearClickTimeoutIfNeeded()
            finishConsumedGesture(
                trigger: trigger,
                points: gesture.points,
                releasePoint: gesture.points.last ?? point
            )
            return .suppressEvent
        }

        guard var pending = pendingClick, pending.trigger == trigger else {
            if timedOutClickTrigger == trigger {
                clearClickTimeoutIfNeeded()
                syntheticClickPoster(trigger, point)
                return .suppressEvent
            }
            return .passEvent
        }
        cancelPendingClickTimeout()
        if shouldAcceptSample(point, after: pending.points) {
            pending.points.append(point)
        }
        pendingClick = nil

        if pendingHasExceededHoldTimeout(&pending) {
            clearClickTimeoutIfNeeded()
            syntheticClickPoster(trigger, pending.points.last ?? point)
            return .suppressEvent
        }

        if pathLength(of: pending.points) >= currentTriggerConfiguration().movementThreshold {
            onGestureBegan?(trigger, pending.points[0], pending.activation.target)
            if pending.points.count > 2 {
                for bufferedPoint in pending.points.dropFirst().dropLast() {
                    onGestureMoved?(bufferedPoint)
                }
            }
            finishConsumedGesture(trigger: trigger, points: pending.points, releasePoint: point)
            return .suppressEvent
        }

        syntheticClickPoster(trigger, pending.points.last ?? point)
        return .suppressEvent
    }

    private func promotePendingClickToGesture(_ pending: PendingClick) {
        let resolvedTarget = pending.activation.target
        activeGesture = ActiveGesture(
            trigger: pending.trigger,
            points: pending.points,
            resolvedTarget: resolvedTarget
        )
        onGestureBegan?(pending.trigger, pending.points[0], resolvedTarget)
        for bufferedPoint in pending.points.dropFirst() {
            onGestureMoved?(bufferedPoint)
        }
    }

    private func finishConsumedGesture(
        trigger: GestureTrigger,
        points: [GesturePoint],
        releasePoint: GesturePoint
    ) {
        let buttonReset = PendingMouseButtonReset(trigger: trigger, point: releasePoint)
        pendingMouseButtonReset = buttonReset
        onGestureEnded?(trigger, points)
        releaseMouseButtonIfNeeded(buttonReset)
        pendingMouseButtonReset = nil
    }

    private func pathLength(of points: [GesturePoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { total, pair in
            total + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
    }

    private func shouldAcceptSample(_ point: GesturePoint, after acceptedPoints: [GesturePoint]) -> Bool {
        guard let lastPoint = acceptedPoints.last else { return true }
        let maximumDistance = currentTriggerConfiguration().maximumSampleDistance
        guard maximumDistance > 0 else { return true }
        return hypot(point.x - lastPoint.x, point.y - lastPoint.y) <= maximumDistance
    }

    private func recoverFromDisabledEvent() -> MouseEventTapDecision {
        let buttonReset = pendingMouseButtonReset
            ?? activeGesture.flatMap { gesture in
                gesture.points.last.map {
                    PendingMouseButtonReset(trigger: gesture.trigger, point: $0)
                }
            }
            ?? pendingClick.flatMap { pending in
                pending.points.last.map {
                    PendingMouseButtonReset(trigger: pending.trigger, point: $0)
                }
            }
        if activeGesture != nil || pendingClick != nil {
            onGestureCancelled?()
        }
        cancelPendingClickTimeout()
        pendingClick = nil
        activeGesture = nil
        pendingMouseButtonReset = nil
        suppressedTriggerUntilUp = nil
        clearClickTimeoutIfNeeded()
        buttonReset.map(releaseMouseButtonIfNeeded)
        setEventTapEnabled(true)
        return .passEvent
    }

    private func setEventTapEnabled(_ isEnabled: Bool) {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: isEnabled)
        }
        eventTapEnabler(isEnabled)
    }

    private func releaseMouseButtonIfNeeded(_ reset: PendingMouseButtonReset) {
        mouseButtonResetter(reset.trigger, reset.point)
    }

    private func replaySyntheticClickDuringHeldSequence(trigger: GestureTrigger, at point: GesturePoint) {
        let reset = PendingMouseButtonReset(trigger: trigger, point: point)
        releaseMouseButtonIfNeeded(reset)
        syntheticClickPoster(trigger, point)
    }

    private func currentTriggerConfiguration() -> GestureTriggerConfiguration {
        triggerConfigurationProvider()
    }

    private func pendingHasExceededHoldTimeout(_ pending: inout PendingClick) -> Bool {
        guard !pending.exceededHoldTimeout else { return true }

        let elapsedMilliseconds = (nowProvider() - pending.beganAt) * 1000
        let hasExceededTimeout = elapsedMilliseconds > Double(currentTriggerConfiguration().holdTimeoutMilliseconds)
        if hasExceededTimeout {
            pending.exceededHoldTimeout = true
        }
        return hasExceededTimeout
    }

    private func schedulePendingClickTimeout() {
        cancelPendingClickTimeout()
        let delay = Double(currentTriggerConfiguration().holdTimeoutMilliseconds) / 1000
        pendingClickTimeoutWorkItem = holdTimeoutScheduler(delay) { [weak self] in
            self?.handlePendingClickTimeout()
        }
    }

    private func cancelPendingClickTimeout() {
        pendingClickTimeoutWorkItem?.cancel()
        pendingClickTimeoutWorkItem = nil
    }

    private func handlePendingClickTimeout() {
        guard var pending = pendingClick else { return }
        guard !pending.exceededHoldTimeout else { return }

        pending.exceededHoldTimeout = true
        pendingClick = pending
        timedOutClickTrigger = pending.trigger
        onRightClickTimeout?(pending.origin)
    }

    private func clearClickTimeoutIfNeeded() {
        guard timedOutClickTrigger != nil else { return }
        timedOutClickTrigger = nil
        onRightClickTimeoutCleared?()
    }

    private func appKitScreenPoint(from quartzPoint: CGPoint) -> GesturePoint {
        let appKitY = currentMainScreenHeight() - quartzPoint.y
        return GesturePoint(x: quartzPoint.x, y: appKitY)
    }

    private func currentMainScreenHeight() -> CGFloat {
        if let cachedMainScreenHeight {
            return cachedMainScreenHeight
        }
        let height = Self.mainScreenHeight(from: screenFramesProvider())
        cachedMainScreenHeight = height
        return height
    }

    private static func mainScreenHeight(from screenFrames: [CGRect]) -> CGFloat {
        screenFrames.first(where: { $0.origin == .zero })?.height
            ?? screenFrames.first?.height
            ?? 0
    }

    private static func makeMouseButtonResetter(
        screenFramesProvider: @escaping () -> [CGRect],
        desktopFrameProvider: @escaping () -> CGRect
    ) -> (GestureTrigger, GesturePoint) -> Void {
        { trigger, point in
            let mainScreenHeight = mainScreenHeight(from: screenFramesProvider())
            let quartzPoint = CGPoint(
                x: point.x,
                y: mainScreenHeight - point.y
            )

            let mouseType: CGEventType
            let mouseButton: CGMouseButton
            switch trigger {
            case .rightMouse:
                mouseType = .rightMouseUp
                mouseButton = .right
            case .middleMouse:
                mouseType = .otherMouseUp
                mouseButton = .center
            }

            guard let event = CGEvent(
                mouseEventSource: nil,
                mouseType: mouseType,
                mouseCursorPosition: quartzPoint,
                mouseButton: mouseButton
            ) else {
                return
            }

            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventSignature)
            event.post(tap: .cghidEventTap)
        }
    }

    private static func makeSyntheticClickPoster(
        screenFramesProvider: @escaping () -> [CGRect],
        desktopFrameProvider: @escaping () -> CGRect
    ) -> (GestureTrigger, GesturePoint) -> Void {
        { trigger, point in
            let mainScreenHeight = mainScreenHeight(from: screenFramesProvider())
            let quartzPoint = CGPoint(
                x: point.x,
                y: mainScreenHeight - point.y
            )

            let eventTypes: [CGEventType]
            let mouseButton: CGMouseButton
            switch trigger {
            case .rightMouse:
                eventTypes = [.rightMouseDown, .rightMouseUp]
                mouseButton = .right
            case .middleMouse:
                eventTypes = [.otherMouseDown, .otherMouseUp]
                mouseButton = .center
            }

            for eventType in eventTypes {
                guard let event = CGEvent(
                    mouseEventSource: nil,
                    mouseType: eventType,
                    mouseCursorPosition: quartzPoint,
                    mouseButton: mouseButton
                ) else {
                    continue
                }

                event.setIntegerValueField(.eventSourceUserData, value: syntheticEventSignature)
                event.post(tap: .cghidEventTap)
            }
        }
    }
}

private struct ActiveGesture {
    var trigger: GestureTrigger
    var points: [GesturePoint]
    var resolvedTarget: ResolvedGestureTarget
}

private struct PendingClick {
    var trigger: GestureTrigger
    var origin: GesturePoint
    var points: [GesturePoint]
    var beganAt: TimeInterval
    var exceededHoldTimeout: Bool
    var activation: GestureActivation
}

private struct PendingMouseButtonReset {
    var trigger: GestureTrigger
    var point: GesturePoint
}

private extension CGEvent {
    var mouseButtonNumber: Int64 {
        getIntegerValueField(.mouseEventButtonNumber)
    }
}
