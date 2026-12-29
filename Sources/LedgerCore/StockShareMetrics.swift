import Foundation

public enum StockShareOrigin: String, Sendable {
    case picks = "MyPicks Watchlist"
    case holdings = "MyHoldings Watchlist"
    case market = "MarketIndex Watchlist"

    public var symbol: String {
        switch self {
        case .picks: return "star.fill"
        case .holdings: return "briefcase.fill"
        case .market: return "globe.asia.australia"
        }
    }
}

public struct StockShareMetrics: Sendable {
    public let origin: StockShareOrigin
    public let rate: Decimal
    public let title: String?
    public let basis: Decimal
    public let basisLabel: String
    public let secondary: Decimal?
    public let secondaryLabel: String?
    public let heldBadge: Bool

    public init?(origin: StockShareOrigin, price: Decimal, sessionBasis: Decimal?, sessionLabel: String?,
                 addedPrice: Decimal? = nil, addedAt: Date? = nil, position: Position? = nil, now: Date = .now) {
        guard price > 0, !price.isNaN else { return nil }
        let average = position.flatMap { $0.shares > 0 && $0.cost > 0 ? $0.cost / $0.shares : nil }
        let validAdded = addedPrice.flatMap { $0 > 0 && !$0.isNaN ? $0 : nil }
        let validSession = sessionBasis.flatMap { $0 > 0 && !$0.isNaN ? $0 : nil }
        let sessionRate = validSession.map { (price - $0) / $0 }
        let primaryBasis = average ?? validAdded
        let sinceRate = primaryBasis.map { (price - $0) / $0 }
        self.origin = origin
        heldBadge = origin == .picks && average != nil
        switch origin {
        case .holdings:
            guard let position, let average, let sinceRate else { return nil }
            rate = sinceRate
            title = Self.days(position.openedAt, now: now).map { "已持仓 \($0) 天" }
            basis = average
            basisLabel = "持仓均价"
            secondary = price * position.shares - position.cost
            secondaryLabel = "未实现盈亏"
        case .picks:
            if let primaryBasis, let sinceRate {
                let holding = average != nil
                let baseTitle = holding ? "开仓至今涨跌幅" : "加入至今涨跌幅"
                let days = Self.days(holding ? position?.openedAt : addedAt, now: now)
                title = baseTitle + (days.map { holding ? " · 已开仓 \($0)天" : " · 已加入 \($0)天" } ?? "")
                rate = sinceRate
                basis = primaryBasis
                basisLabel = holding ? "开仓价" : "加入时价"
                secondary = sessionRate
                secondaryLabel = sessionLabel.map { "\($0)涨跌" } ?? "今日涨跌"
            } else {
                guard let validSession, let sessionRate else { return nil }
                rate = sessionRate
                title = sessionLabel.map { "\($0)涨跌幅" } ?? "最新涨跌幅"
                basis = validSession
                basisLabel = sessionLabel == nil ? "昨收" : "基准价"
                secondary = nil
                secondaryLabel = nil
            }
        case .market:
            guard let validSession, let sessionRate else { return nil }
            rate = sessionRate
            title = "最新涨跌幅"
            basis = validSession
            basisLabel = "昨收"
            secondary = nil
            secondaryLabel = nil
        }
    }

    private static func days(_ since: Date?, now: Date) -> Int? {
        guard let since, since.timeIntervalSince1970 > 0, since <= now else { return nil }
        return Int(now.timeIntervalSince(since) / 86_400)
    }
}
