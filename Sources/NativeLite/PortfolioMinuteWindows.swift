import Foundation

/// Window policy for portfolio valuations. A point represents a complete valuation
/// at an observed time. Closed-market inputs retain their earlier observation time.
enum PortfolioMinuteWindows {
    static func anchor(_ bar:TrendBar,currencies:[Currency]) -> Currency? {
        if let inputs=bar.valuationInputs {
            let active=inputs.filter {!$0.carried}.map(\.currency)
            if !active.isEmpty { return FinancialPlot.primaryMarket(Set(active)) }
        }
        let active=Set(currencies.filter {LiveTrendSampling.regular(bar.date,$0)})
        return active.isEmpty ? nil : FinancialPlot.primaryMarket(active)
    }

    /// Short windows end at the latest observed valuation. A full day uses the
    /// civil session date of the market supplying that last observation. Five
    /// days use the last five observed dates in that market's time zone.
    static func window(_ bars:[TrendBar],period:String,currencies:[Currency]) -> [TrendBar] {
        guard let last=bars.last, !currencies.isEmpty else { return [] }
        if period=="5m" || period=="1h" {
            let seconds:TimeInterval=period=="5m" ? 300 : 3600
            return bars.filter {$0.date>=last.date.addingTimeInterval(-seconds)}
        }
        guard let market=anchor(last,currencies:currencies) else { return [] }
        let calendar=ExchangeCalendar.calendar(market)
        if period=="5d" {
            let days=Set(bars.map {calendar.startOfDay(for:$0.date)}).sorted()
            let allowed=Set(days.suffix(5))
            return bars.filter {allowed.contains(calendar.startOfDay(for:$0.date))}
        }
        let openMinute=market == .cny ? 555 : market == .hkd ? 540 : 570
        let open=ExchangeCalendar.at(last.date,minute:openMinute,currency:market)
        return bars.filter {$0.date>=open && calendar.isDate($0.date,inSameDayAs:last.date)}
    }

    /// Keep historical minutes after the first local sample as well. A local
    /// observation replaces only its own minute, preserving other feed minutes.
    static func merge(history:[TrendBar],local:[TrendBar],period:String,currencies:[Currency]) -> [TrendBar] {
        guard !local.isEmpty else {
            return Set(currencies).count>1 ? window(history,period:period,currencies:currencies) : history
        }
        func minute(_ d:Date) -> Int64 { Int64(floor(d.timeIntervalSince1970/60)) }
        let occupied=Set(local.map {minute($0.date)})
        var byDate:[Date:TrendBar]=[:]
        for bar in history where !occupied.contains(minute(bar.date)) { byDate[bar.date]=bar }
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
