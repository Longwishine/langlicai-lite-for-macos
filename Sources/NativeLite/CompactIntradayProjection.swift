import Foundation

/// Android sparkline padding, expressed in the native reference scale.
enum CompactSparklineGeometry {
    static let scale:CGFloat=0.9375
    static let left:CGFloat=2*scale
    static let right:CGFloat=2.6*scale
    static let vertical:CGFloat=4*scale
    static let dot:CGFloat=1.85*scale
    static func x(_ fraction:Double,width:CGFloat) -> CGFloat {
        left+CGFloat(min(1,max(0,fraction)))*max(0,width-left-right)
    }
    static func y(_ value:Double,lower:Double,upper:Double,height:CGFloat) -> CGFloat {
        let span=upper-lower > 1e-6 ? upper-lower : max(1,lower*0.002)
        return vertical+CGFloat((upper-value)/span)*max(0,height-2*vertical)
    }
}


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
