import Foundation

public enum ExtendedQuotePriority: Sendable {
    public static func rank(for source: String) -> Int {
        switch source {
        case "百度股市通":
            return 3
        case "东方财富":
            return 2
        case "TradingView":
            return 1
        default:
            return 2
        }
    }

    public static func shouldReplace(
        existingSource: String,
        existingTime: Date,
        incomingSource: String,
        incomingTime: Date
    ) -> Bool {
        let existingRank = rank(for: existingSource)
        let incomingRank = rank(for: incomingSource)
        if incomingRank > existingRank { return true }
        if incomingRank < existingRank { return false }
        return incomingTime >= existingTime
    }
}
