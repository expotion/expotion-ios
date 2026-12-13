import Foundation

public struct GoalSnapshot: Sendable {
    public let daily: Goals
    public let current: Goals

    /// Only a fresh response can establish that the account still needs setup.
    public var cached: GoalSnapshot {
        guard current.hasCustomGoals == false else { return self }
        var goals = current
        goals.hasCustomGoals = nil
        return GoalSnapshot(daily: daily, current: goals)
    }

    public init(
        daily: Goals,
        current: Goals
    ) {
        self.daily = daily
        self.current = current
    }
}
