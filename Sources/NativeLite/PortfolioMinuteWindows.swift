import Foundation

/// The full-day change uses session profit when spot prices are active.
/// A previous-close reference is used for the historical chart otherwise.
enum PortfolioTrendDayChange {
    static func displayTotal(regularSpot:Bool,valuation:Valuation) -> Decimal? {
        regularSpot ? valuation.total : nil
    }
    static func windowNote(first:Date?,last:Date,span:TimeInterval) -> String {
        guard let first, last.timeIntervalSince(first)>=span else { return "从左到右绘制" }
        return "右对齐最新"
    }
    static func baseline(live:Valuation?,previousClose:Double?) -> Double? {
        if let live, live.dayComplete, live.opening>0 {
            let value=NSDecimalNumber(decimal:live.opening).doubleValue
            if value.isFinite { return value }
        }
        return previousClose.flatMap {$0.isFinite && $0>0 ? $0 : nil}
    }
    static func resolve(live:Valuation?,previousClose:Double?,last:Double) -> (amount:Decimal,base:Decimal)? {
        if let live, live.dayComplete, live.opening>0 { return (live.day,live.opening) }
        guard let previousClose, previousClose.isFinite, previousClose>0, last.isFinite, last>0 else { return nil }
        let base=Decimal(previousClose)
        return (Decimal(last)-base,base)
    }
}

/// Window policy for portfolio valuations. A point represents a complete valuation
/// at an observed time. Closed-market inputs retain their earlier observation time.
enum PortfolioMinuteWindows {
    /// Append a complete live valuation without replacing a newer observation
    /// or joining it to a history segment with different constituent coverage.
    static func appendingLive(_ history:[TrendBar],sample:AssetSample,positions:Int) -> [TrendBar] {
        guard let last=history.last, positions>0,
              PortfolioCoverage.indices(last,expected:positions)==Set(0..<positions),
              sample.date>=last.date else { return history }
        let value=NSDecimalNumber(decimal:sample.usd).doubleValue
        guard value.isFinite, value>0 else { return history }
        let point=TrendBar(date:sample.date,open:value,high:value,low:value,close:value,source:"本地采样")
        if sample.date==last.date { return Array(history.dropLast())+[point] }
        return history+[point]
    }
    /// Calendar windows use the primary market's time zone. Short windows
    /// end at the latest observed valuation.
    static func window(_ bars:[TrendBar],period:String,currencies:[Currency]) -> [TrendBar] {
        guard let end=bars.last, !currencies.isEmpty else { return [] }
        // Mixed valuations are already filtered to the primary session by weightedMinutes.
        // Keep the original observation timestamps and values.
        let markets=Set(currencies)
        let market=FinancialPlot.primaryMarket(markets)
        if period=="5m" || period=="1h" {
            let seconds:TimeInterval=period=="5m" ? 300 : 3600
            return bars.filter {$0.date>=end.date.addingTimeInterval(-seconds)}
        }
        let calendar=ExchangeCalendar.calendar(market)
        if period=="5d" {
            let days=Set(bars.map {calendar.startOfDay(for:$0.date)}).sorted()
            let allowed=Set(days.suffix(5))
            return bars.filter {allowed.contains(calendar.startOfDay(for:$0.date))}
        }
        return bars.filter {calendar.isDate($0.date,inSameDayAs:end.date)}
    }

    /// Preserve historical minute anchors alongside local observations. Only
    /// identical timestamps are replaced by the local observation.
    static func merge(history:[TrendBar],local:[TrendBar],period:String,currencies:[Currency]) -> [TrendBar] {
        guard !local.isEmpty else {
            return Set(currencies).count>1 ? window(history,period:period,currencies:currencies) : history
        }
        var byDate:[Date:TrendBar]=[:]
        for bar in history { byDate[bar.date]=bar }
        for bar in local { byDate[bar.date]=bar }
        let combined=byDate.values.sorted {$0.date<$1.date}
        if Set(currencies).count>1 { return window(combined,period:period,currencies:currencies) }
        // Single-market history retains the established session window.
        if period=="5m" || period=="1h" {
            guard let last=combined.last else { return [] }
            let span:TimeInterval=period=="5m" ? 300 : 3600
            return combined.filter {$0.date>=last.date.addingTimeInterval(-span)}
        }
        let market=FinancialPlot.primaryMarket(Set(currencies))
        let calendar=ExchangeCalendar.calendar(market)
        if period=="5d" {
            let days=Set(combined.map {calendar.startOfDay(for:$0.date)}).sorted()
            let allowed=Set(days.suffix(5))
            return combined.filter {allowed.contains(calendar.startOfDay(for:$0.date))}
        }
        guard let last=combined.last else { return [] }
        return combined.filter {calendar.isDate($0.date,inSameDayAs:last.date)}
    }
}
