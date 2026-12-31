import Foundation

struct TradingSession {
    let title:String
    let next:String
    let start:Date
    let end:Date
    let icon:String
    func progress(at now:Date) -> Double {
        guard end>start else { return 0 }
        return min(1,max(0,now.timeIntervalSince(start)/end.timeIntervalSince(start)))
    }
    func countdown(at now:Date) -> String {
        let seconds=Int(max(0,end.timeIntervalSince(now)))
        let days=seconds/86400
        let clock=String(format:"%02d:%02d:%02d",(seconds/3600)%24,(seconds/60)%60,seconds%60)
        return days>0 ? "\(days)天 "+clock : clock
    }
    static func resolve(_ now:Date) -> TradingSession {
        let c=ExchangeCalendar.calendar(.usd)
        let day=c.startOfDay(for:now)
        func at(_ day:Date,_ minute:Int) -> Date { ExchangeCalendar.at(day,minute:minute,currency:.usd) }
        func add(_ day:Date,_ n:Int) -> Date { c.date(byAdding:.day,value:n,to:day)! }
        if let (start,end)=ExchangeCalendar.weekendWindow(now) {
            let weekday=c.component(.weekday,from:now)
            let actualWeekend=weekday == 7 || weekday == 1 || (weekday == 6 && c.component(.hour,from:now)>=20)
            if actualWeekend { return TradingSession(title:"周末",next:"夜盘",start:start,end:end,icon:"calendar") }
            var probe=day
            while probe<end {
                let friday=at(probe,1200)
                if c.component(.weekday,from:probe)==6 && friday>now && friday<end {
                    return TradingSession(title:"休市",next:"周末",start:start,end:friday,icon:"calendar")
                }
                probe=add(probe,1)
            }
            return TradingSession(title:"休市",next:"夜盘",start:start,end:end,icon:"calendar")
        }
        switch ExchangeCalendar.phase(now) {
        case .pre:
            return TradingSession(title:"盘前",next:"盘中",start:at(day,240),end:at(day,570),icon:"sun.horizon")
        case .regular:
            return TradingSession(title:"盘中",next:"盘后",start:at(day,570),end:ExchangeCalendar.close(day,.usd),icon:"building.columns")
        case .post:
            let close=ExchangeCalendar.close(day,.usd)
            let half=c.component(.hour,from:close)==13
            let tomorrow=add(day,1)
            let next=c.component(.weekday,from:tomorrow)==7 ? "周末" : ExchangeCalendar.tradingDay(tomorrow,.usd) ? "夜盘" : "休市"
            return TradingSession(title:"盘后",next:next,start:close,end:at(day,half ? 1020 : 1200),icon:"sunset")
        case .night:
            let minute=c.component(.hour,from:now)*60+c.component(.minute,from:now)
            let start=minute>=1200 ? at(day,1200) : at(add(day,-1),1200)
            let end=minute>=1200 ? at(add(day,1),240) : at(day,240)
            return TradingSession(title:"夜盘",next:"盘前",start:start,end:end,icon:"moon.stars")
        case .closed:
            var next=add(day,1)
            for _ in 0..<370 {
                if ExchangeCalendar.tradingDay(next,.usd) { break }
                next=add(next,1)
            }
            let overnight=at(add(next,-1),1200)
            let target=now<overnight ? overnight : at(next,240)
            let last=ExchangeCalendar.latestClosed(now,.usd).map { ExchangeCalendar.close($0,.usd) } ?? now
            return TradingSession(title:"休市",next:now<overnight ? "夜盘" : "盘前",start:last,end:target,icon:"calendar")
        }
    }
}
