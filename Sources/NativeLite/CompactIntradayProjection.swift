import Foundation

/// Projects a regular-session mini chart using exchange minutes, including lunch seams.
struct CompactIntradayProjection: Equatable {
    struct Point: Equatable {
        let fraction:Double
        let price:Double
        let startsSegment:Bool
    }
    let points:[Point]
    let lastDate:Date?
    let minimum:Double?
    let maximum:Double?

    static func tradingMinute(_ date:Date,currency:Currency) -> Int {
        let c=ExchangeCalendar.calendar(currency)
        let minute=c.component(.hour,from:date)*60+c.component(.minute,from:date)
        let lunch=currency == .cny ? 690 : currency == .hkd ? 720 : 780
        return minute-min(max(0,minute-lunch),780-lunch)
    }
    init(bars:[TrendBar],currency:Currency) {
        let calendar=ExchangeCalendar.calendar(currency)
        let valid=bars.filter {$0.date.timeIntervalSince1970.isFinite && $0.close.isFinite && $0.close>0}
        let latest=valid.map(\.date).max()
        let sorted=valid.filter { bar in latest.map {calendar.isDate(bar.date,inSameDayAs:$0)} ?? false }
            .sorted {$0.date<$1.date}
        let minutes=sorted.map {Self.tradingMinute($0.date,currency:currency)}
        let first=minutes.first ?? 0, span=max(1,(minutes.last ?? first)-first)
        var output:[Point]=[]
        for i in sorted.indices {
            let starts=i==0 || !calendar.isDate(sorted[i-1].date,inSameDayAs:sorted[i].date) || minutes[i]-minutes[i-1]>5
            output.append(Point(fraction:Double(minutes[i]-first)/Double(span),price:sorted[i].close,startsSegment:starts))
        }
        points=output; lastDate=sorted.last?.date
        minimum=output.map(\.price).min(); maximum=output.map(\.price).max()
    }
    func previousClose(_ value:Double?,quoteDate:Date?,currency:Currency) -> Double? {
        guard let value, value.isFinite, value>0, let quoteDate, let lastDate,
              ExchangeCalendar.calendar(currency).isDate(quoteDate,inSameDayAs:lastDate) else { return nil }
        return value
    }
}
