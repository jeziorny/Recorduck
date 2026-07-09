import Foundation
import NagrywaczCore

public actor ManualTestClock: WallClock {
    private var currentDate: Date

    public init(now: Date) {
        currentDate = now
    }

    public func now() -> Date {
        currentDate
    }

    public func advance(by interval: TimeInterval) {
        currentDate = currentDate.addingTimeInterval(interval)
    }
}
