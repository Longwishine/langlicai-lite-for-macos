import Foundation

private struct ExchangeDay:Hashable {
    let currency:Currency
    let year:Int
    let month:Int
    let day:Int
    init(_ date:Date,_ currency:Currency) {
        let parts=ExchangeCalendar.calendar(currency).dateComponents([.year,.month,.day],from:date)
        self.currency=currency; year=parts.year ?? 0; month=parts.month ?? 0; day=parts.day ?? 0
    }
}

/// Exchange holidays and closing times are constant for a civil date.
private final class ExchangeDayCache: @unchecked Sendable {
    static let shared=ExchangeDayCache()
    private let lock=NSLock()
    private var trading:[ExchangeDay:Bool]=[:]
    private var closes:[ExchangeDay:Date]=[:]
    func tradingDay(_ key:ExchangeDay) -> Bool? {
        lock.lock(); defer { lock.unlock() }; return trading[key]
    }
    func close(_ key:ExchangeDay) -> Date? {
        lock.lock(); defer { lock.unlock() }; return closes[key]
    }
    func store(_ value:Bool,for key:ExchangeDay) {
        lock.lock(); defer { lock.unlock() }
        if trading.count>=4096 { trading.removeAll(keepingCapacity:true) }
        trading[key]=value
    }
    func store(_ value:Date,for key:ExchangeDay) {
        lock.lock(); defer { lock.unlock() }
        if closes.count>=4096 { closes.removeAll(keepingCapacity:true) }
        closes[key]=value
    }
}

enum ExchangeCalendar {
    static let a_2026: Set<String> = ["2026-01-01","2026-01-02","2026-02-16","2026-02-17","2026-02-18","2026-02-19","2026-02-20","2026-02-23","2026-04-06","2026-05-01","2026-05-04","2026-05-05","2026-06-19","2026-09-25","2026-10-01","2026-10-02","2026-10-05","2026-10-06","2026-10-07"]
    // Confirmed by SSE's 2027 schedule (2026-12-24), HKEX circular CT/077/26,
    // and the NYSE holiday calendar. Mainland and HK dates cover 2026–2027.
    static let a_2027: Set<String> = ["2027-01-01","2027-02-05","2027-02-08","2027-02-09","2027-02-10","2027-02-11","2027-02-12","2027-04-05","2027-05-03","2027-05-04","2027-05-05","2027-06-09","2027-09-15","2027-10-01","2027-10-04","2027-10-05","2027-10-06","2027-10-07"]
    static let hk_2026: Set<String> = ["2026-01-01","2026-02-17","2026-02-18","2026-02-19","2026-04-03","2026-04-06","2026-04-07","2026-05-01","2026-05-25","2026-06-19","2026-07-01","2026-10-01","2026-10-19","2026-12-25"]
    static let hk_2027: Set<String> = ["2027-01-01","2027-02-08","2027-02-09","2027-03-26","2027-03-29","2027-04-05","2027-05-13","2027-06-09","2027-07-01","2027-09-16","2027-10-01","2027-10-08","2027-12-27"]
    static let hk_half_days: Set<String> = ["2026-02-16","2026-12-24","2026-12-31","2027-02-05","2027-12-24","2027-12-31"]
    // NYSE's published 2027 calendar. December 31 is a regular session
    // because January 1, 2028 falls on Saturday.
    static let us_2027_holidays:[String:String] = [
        "2027-01-01":"元旦休市", "2027-01-18":"马丁·路德·金纪念日休市",
        "2027-02-15":"总统日休市", "2027-03-26":"耶稣受难日休市",
        "2027-05-31":"阵亡将士纪念日休市", "2027-06-18":"六月节休市",
        "2027-07-05":"独立日休市", "2027-09-06":"劳动节休市",
        "2027-11-25":"感恩节休市", "2027-12-24":"圣诞节休市"
    ]
    static let us_2027_early_closes:Set<String> = ["2027-11-26"]
}
extension ExchangeCalendar {
    static func calendar(_ currency: Currency) -> Calendar {
        var c = Calendar(identifier:.gregorian)
        c.timeZone = TimeZone(identifier:currency == .usd ? "America/New_York" : currency == .hkd ? "Asia/Hong_Kong" : "Asia/Shanghai")!
        return c
    }
    static func dayKey(_ date: Date, _ currency: Currency) -> String {
        let day=ExchangeDay(date,currency)
        return String(format:"%04d-%02d-%02d",day.year,day.month,day.day)
    }
    static func date(_ year: Int, _ month: Int, _ day: Int, _ c: Calendar) -> Date {
        c.date(from:DateComponents(year:year,month:month,day:day))!
    }
    static func observed(_ d: Date, _ c: Calendar) -> Date {
        let w = c.component(.weekday,from:d)
        return c.date(byAdding:.day,value:w == 7 ? -1 : w == 1 ? 1 : 0,to:d)!
    }
    static func nth(_ n: Int, weekday: Int, month: Int, year: Int, cal: Calendar) -> Date {
        let first = date(year,month,1,cal)
        let delta = (weekday-cal.component(.weekday,from:first)+7)%7 + (n-1)*7
        return cal.date(byAdding:.day,value:delta,to:first)!
    }
    static func easter(_ y: Int, _ c: Calendar) -> Date {
        let a=y%19, b=y/100, c0=y%100, d=b/4, e=b%4, f=(b+8)/25, g=(b-f+1)/3
        let h=(19*a+b-d-g+15)%30, i=c0/4, k=c0%4, l=(32+2*e+2*i-h-k)%7
        let m=(a+11*h+22*l)/451
        return date(y,(h+l-7*m+114)/31,(h+l-7*m+114)%31+1,c)
    }
    static func supported(_ day:Date,_ currency:Currency) -> Bool {
        currency == .usd || (2026...2027).contains(calendar(currency).component(.year,from:day))
    }
    static func tradingDay(_ d: Date, _ currency: Currency) -> Bool {
        let key=ExchangeDay(d,currency)
        if let value=ExchangeDayCache.shared.tradingDay(key) { return value }
        let value=computeTradingDay(d,currency)
        ExchangeDayCache.shared.store(value,for:key)
        return value
    }
    static func computeTradingDay(_ d: Date, _ currency: Currency) -> Bool {
        guard supported(d,currency) else { return false }
        let c=calendar(currency), w=c.component(.weekday,from:d), y=c.component(.year,from:d)
        if w == 1 || w == 7 { return false }
        let key=dayKey(d,currency)
        if currency == .cny { return !(y == 2026 ? a_2026 : a_2027).contains(key) && (2026...2027).contains(y) }
        if currency == .hkd { return !(y == 2026 ? hk_2026 : hk_2027).contains(key) && (2026...2027).contains(y) }
        if y == 2027 { return us_2027_holidays[key] == nil }
        var holidays = Set<Date>()
        for year in (y-1)...(y+1) {
            let ny = date(year,1,1,c)
            holidays.insert(c.component(.weekday,from:ny) == 7 ? ny : observed(ny,c))
            for (m,day) in [(6,19),(7,4),(12,25)] { holidays.insert(observed(date(year,m,day,c),c)) }
        }
        holidays.insert(nth(3,weekday:2,month:1,year:y,cal:c))
        holidays.insert(nth(3,weekday:2,month:2,year:y,cal:c))
        holidays.insert(c.date(byAdding:.day,value:-2,to:easter(y,c))!)
        let may31=date(y,5,31,c)
        holidays.insert(c.date(byAdding:.day,value:-((c.component(.weekday,from:may31)+5)%7),to:may31)!)
        holidays.insert(nth(1,weekday:2,month:9,year:y,cal:c))
        holidays.insert(nth(4,weekday:5,month:11,year:y,cal:c))
        return !holidays.contains(c.startOfDay(for:d))
    }
    static func previous(_ d: Date, _ currency: Currency) -> Date? {
        guard supported(d,currency) else { return nil }
        let c=calendar(currency)
        var day=c.startOfDay(for:d)
        for _ in 0..<370 {
            day=c.date(byAdding:.day,value:-1,to:day)!
            guard supported(day,currency) else { return nil }
            if tradingDay(day,currency) { return day }
        }
        return nil
    }
    static func at(_ day: Date, minute: Int, currency: Currency) -> Date {
        calendar(currency).date(bySettingHour:minute/60,minute:minute%60,second:0,of:day)!
    }
    static func close(_ day: Date, _ currency: Currency) -> Date {
        let key=ExchangeDay(day,currency)
        if let value=ExchangeDayCache.shared.close(key) { return value }
        let value=computeClose(day,currency)
        ExchangeDayCache.shared.store(value,for:key)
        return value
    }
    static func computeClose(_ day: Date, _ currency: Currency) -> Date {
        let c=calendar(currency), y=c.component(.year,from:day)
        let key=dayKey(day,currency)
        if currency == .cny { return at(day,minute:900,currency:currency) }
        if currency == .hkd { return at(day,minute:hk_half_days.contains(key) ? 730 : 970,currency:currency) }
        if y == 2027 { return at(day,minute:us_2027_early_closes.contains(key) ? 780 : 960,currency:currency) }
        let thanksgiving=nth(4,weekday:5,month:11,year:y,cal:c)
        let next=c.date(byAdding:.day,value:1,to:thanksgiving)!
        let early=((key.hasSuffix("-07-03") || key.hasSuffix("-12-24")) && tradingDay(day,.usd)) || c.isDate(day,inSameDayAs:next)
        return at(day,minute:early ? 780 : 960,currency:currency)
    }
    static func latestClosed(_ now: Date, _ currency: Currency) -> Date? {
        guard supported(now,currency) else { return nil }
        let c=calendar(currency), day=c.startOfDay(for:now)
        if tradingDay(day,currency), now >= close(day,currency) { return day }
        return previous(day,currency)
    }
    static func usHolidayName(_ day:Date) -> String? {
        let c=calendar(.usd), d=c.startOfDay(for:day), y=c.component(.year,from:d)
        if y == 2027 { return us_2027_holidays[dayKey(d,.usd)] }
        let newYear=date(y,1,1,c), nextNewYear=date(y+1,1,1,c)
        func same(_ other:Date) -> Bool { c.isDate(d,inSameDayAs:other) }
        if same(c.component(.weekday,from:newYear)==7 ? newYear : observed(newYear,c)) ||
            (c.component(.weekday,from:nextNewYear) != 7 && same(observed(nextNewYear,c))) { return "元旦休市" }
        if same(nth(3,weekday:2,month:1,year:y,cal:c)) { return "马丁·路德·金纪念日休市" }
        if same(nth(3,weekday:2,month:2,year:y,cal:c)) { return "总统日休市" }
        if same(c.date(byAdding:.day,value:-2,to:easter(y,c))!) { return "耶稣受难日休市" }
        let may31=date(y,5,31,c)
        if same(c.date(byAdding:.day,value:-((c.component(.weekday,from:may31)+5)%7),to:may31)!) { return "阵亡将士纪念日休市" }
        if same(observed(date(y,6,19,c),c)) { return "六月节休市" }
        if same(observed(date(y,7,4,c),c)) { return "独立日休市" }
        if same(nth(1,weekday:2,month:9,year:y,cal:c)) { return "劳动节休市" }
        if same(nth(4,weekday:5,month:11,year:y,cal:c)) { return "感恩节休市" }
        if same(observed(date(y,12,25,c),c)) { return "圣诞节休市" }
        return nil
    }
    enum Phase: String, Codable { case regular, pre, post, night, closed }
    static func phase(_ now: Date) -> Phase {
        let c=calendar(.usd), day=c.startOfDay(for:now)
        let minute=c.component(.hour,from:now)*60+c.component(.minute,from:now)
        let tomorrow=c.date(byAdding:.day,value:1,to:day)!
        if (minute >= 1200 && tradingDay(tomorrow,.usd)) || (minute < 240 && tradingDay(day,.usd)) { return .night }
        guard tradingDay(day,.usd) else { return .closed }
        if (240..<570).contains(minute) { return .pre }
        let closeMinute=c.component(.hour,from:close(day,.usd))*60
        if minute >= closeMinute && minute < (closeMinute == 780 ? 1020 : 1200) { return .post }
        if minute >= 570 && minute < closeMinute { return .regular }
        return .closed
    }
}
