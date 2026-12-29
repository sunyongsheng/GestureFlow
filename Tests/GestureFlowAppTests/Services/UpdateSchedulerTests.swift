import XCTest
@testable import GestureFlowApp
import GestureFlowCore

final class UpdateSchedulerTests: XCTestCase {
    func testShouldNeverCheckWhenFrequencyIsOff() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let scheduler = UpdateScheduler(frequency: .off, now: { now })

        XCTAssertFalse(scheduler.shouldPerformCheck(lastCheckDate: nil))
        XCTAssertFalse(scheduler.shouldPerformCheck(lastCheckDate: Date(timeIntervalSince1970: 0)))
    }

    func testShouldCheckWhenNeverCheckedBeforeForPeriodicFrequencies() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        for frequency in [AutomaticUpdateFrequency.daily, .weekly, .monthly] {
            let scheduler = UpdateScheduler(frequency: frequency, now: { now })
            XCTAssertTrue(
                scheduler.shouldPerformCheck(lastCheckDate: nil),
                "Expected due check for \(frequency.rawValue) when never checked"
            )
        }
    }

    func testShouldCheckBoundaryForDailyWeeklyAndMonthly() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let cases: [(AutomaticUpdateFrequency, TimeInterval)] = [
            (.daily, 86_400),
            (.weekly, 604_800),
            (.monthly, 2_592_000)
        ]

        for (frequency, interval) in cases {
            let scheduler = UpdateScheduler(frequency: frequency, now: { now })
            XCTAssertFalse(
                scheduler.shouldPerformCheck(lastCheckDate: now.addingTimeInterval(-(interval - 1))),
                "Should not be due 1 second before interval for \(frequency.rawValue)"
            )
            XCTAssertTrue(
                scheduler.shouldPerformCheck(lastCheckDate: now.addingTimeInterval(-interval)),
                "Should be due at exact interval boundary for \(frequency.rawValue)"
            )
            XCTAssertTrue(
                scheduler.shouldPerformCheck(lastCheckDate: now.addingTimeInterval(-(interval + 60))),
                "Should be due after interval for \(frequency.rawValue)"
            )
        }
    }

    func testHeartbeatTimerFiresAndStopsCleanly() {
        let notificationCenter = NotificationCenter()
        let scheduler = UpdateScheduler(
            frequency: .daily,
            heartbeatInterval: 0.02,
            wakeNotificationCenter: notificationCenter
        )
        let fired = expectation(description: "Heartbeat tick fires")
        var tickCount = 0

        scheduler.start(frequency: .daily) {
            tickCount += 1
            if tickCount == 1 {
                fired.fulfill()
            }
        }

        XCTAssertTrue(scheduler.isRunning)
        wait(for: [fired], timeout: 1.0)

        scheduler.stop()
        XCTAssertFalse(scheduler.isRunning)

        let countAfterStop = tickCount
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertEqual(tickCount, countAfterStop)
    }

    func testWakeNotificationTriggersTickWhileRunningAndStopsAfterStop() {
        let notificationCenter = NotificationCenter()
        let wakeName = Notification.Name("UpdateSchedulerTests.didWake")
        let scheduler = UpdateScheduler(
            frequency: .weekly,
            heartbeatInterval: 3600,
            wakeNotificationCenter: notificationCenter,
            wakeNotificationName: wakeName
        )
        var tickCount = 0

        scheduler.start(frequency: .weekly) {
            tickCount += 1
        }

        notificationCenter.post(name: wakeName, object: nil)
        XCTAssertEqual(tickCount, 1)

        scheduler.stop()
        notificationCenter.post(name: wakeName, object: nil)
        XCTAssertEqual(tickCount, 1)
    }

    func testStartWithOffDoesNotScheduleOrObserveWake() {
        let notificationCenter = NotificationCenter()
        let wakeName = Notification.Name("UpdateSchedulerTests.didWakeOff")
        let scheduler = UpdateScheduler(
            frequency: .weekly,
            heartbeatInterval: 0.02,
            wakeNotificationCenter: notificationCenter,
            wakeNotificationName: wakeName
        )
        var tickCount = 0

        scheduler.start(frequency: .off) {
            tickCount += 1
        }

        XCTAssertFalse(scheduler.isRunning)
        XCTAssertEqual(scheduler.frequency, .off)
        notificationCenter.post(name: wakeName, object: nil)
        XCTAssertEqual(tickCount, 0)
    }

    func testSwitchingFrequencyReplacesPreviousObserverWithoutDuplicateTicks() {
        let notificationCenter = NotificationCenter()
        let wakeName = Notification.Name("UpdateSchedulerTests.didWakeSwitch")
        let scheduler = UpdateScheduler(
            frequency: .weekly,
            heartbeatInterval: 3600,
            wakeNotificationCenter: notificationCenter,
            wakeNotificationName: wakeName
        )
        var tickCount = 0

        scheduler.start(frequency: .weekly) {
            tickCount += 1
        }
        scheduler.start(frequency: .daily) {
            tickCount += 1
        }

        XCTAssertEqual(scheduler.frequency, .daily)
        notificationCenter.post(name: wakeName, object: nil)
        XCTAssertEqual(tickCount, 1)

        scheduler.stop()
    }
}
