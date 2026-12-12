import Foundation

public struct GoalSnapshot: Sendable {
    public let daily: Goals
    public let current: Goals

    public init(
        daily: Goals,
        current: Goals
    ) {
        self.daily = daily
        self.current = current
    }
}
