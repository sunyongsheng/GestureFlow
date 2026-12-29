import AppKit
import Foundation
import GestureFlowCore

final class UpdateScheduler: @unchecked Sendable {
    static let defaultHeartbeatInterval: TimeInterval = 3600

    private(set) var frequency: AutomaticUpdateFrequency
    private let heartbeatInterval: TimeInterval
    private let now: () -> Date
    private let wakeNotificationCenter: NotificationCenter
    private let wakeNotificationName: Notification.Name
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    var isRunning: Bool {
        timer != nil || wakeObserver != nil
    }

    init(
        frequency: AutomaticUpdateFrequency = .defaultValue,
        heartbeatInterval: TimeInterval = UpdateScheduler.defaultHeartbeatInterval,
        wakeNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        wakeNotificationName: Notification.Name = NSWorkspace.didWakeNotification,
        now: @escaping () -> Date = Date.init
    ) {
        self.frequency = frequency
        self.heartbeatInterval = heartbeatInterval
        self.wakeNotificationCenter = wakeNotificationCenter
        self.wakeNotificationName = wakeNotificationName
        self.now = now
    }

    deinit {
        stop()
    }

    func updateFrequency(_ frequency: AutomaticUpdateFrequency) {
        self.frequency = frequency
    }

    func shouldPerformCheck(
        lastCheckDate: Date?,
        frequency: AutomaticUpdateFrequency? = nil
    ) -> Bool {
        let activeFrequency = frequency ?? self.frequency
        guard let interval = activeFrequency.interval else { return false }
        guard let lastCheckDate else { return true }
        return now().timeIntervalSince(lastCheckDate) >= interval
    }

    func start(frequency: AutomaticUpdateFrequency, onTick: @escaping () -> Void) {
        stop()
        self.frequency = frequency
        guard frequency.interval != nil else { return }

        let timer = Timer(timeInterval: heartbeatInterval, repeats: true) { _ in
            onTick()
        }
        timer.tolerance = min(heartbeatInterval * 0.1, 300)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        wakeObserver = wakeNotificationCenter.addObserver(
            forName: wakeNotificationName,
            object: nil,
            queue: nil
        ) { _ in
            onTick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let wakeObserver {
            wakeNotificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }
}
