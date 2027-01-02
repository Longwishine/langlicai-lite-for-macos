import Foundation

struct ExtendedMark: Codable {
    var quote: Quote
    var phase: ExchangeCalendar.Phase
    var start: Date
    var source: String
    var snapshot: Bool = false

    struct Clock {
        let now:Date
        let phase:ExchangeCalendar.Phase
        let close:Date?
        let began:Date?
        init(now:Date) {
            self.now=now
            phase=ExchangeCalendar.phase(now)
            let closeDate=ExchangeCalendar.latestClosed(now,.usd).map {ExchangeCalendar.close($0,.usd)}
            close=closeDate
            let cal=ExchangeCalendar.calendar(.usd), day=cal.startOfDay(for:now)
            switch phase {
            case .pre: began=ExchangeCalendar.at(day,minute:240,currency:.usd)
            case .post: began=closeDate
            case .night:
                let prior=cal.component(.hour,from:now)>=20 ? day : cal.date(byAdding:.day,value:-1,to:day)
                began=prior.map {ExchangeCalendar.at($0,minute:1200,currency:.usd)}
            default: began=nil
            }
        }
    }
    /// A cached observation belongs to one session and one regular close.
    /// Snapshots have an observation time but no verified trade timestamp.
    func isCurrent(at now:Date) -> Bool { isCurrent(clock:Clock(now:now)) }
    func isCurrent(clock:Clock) -> Bool {
        guard clock.phase==phase, start==clock.close, let began=clock.began, quote.price>0 else { return false }
        let stamp=snapshot ? quote.fetchedAt : quote.sourceTime
        return stamp>=began && stamp<=clock.now
    }
}
enum ExtendedArchive {
    static func merge(_ old:[String:[String:ExtendedMark]],_ fresh:[String:ExtendedMark],now:Date) -> [String:[String:ExtendedMark]] {
        var result=old
        for (symbol,mark) in fresh where !mark.snapshot && [.post,.night].contains(mark.phase) &&
            mark.quote.price>0 && mark.quote.sourceTime<=now && mark.quote.sourceTime >= mark.start {
            let key=mark.phase.rawValue
            if mark.quote.sourceTime > (result[symbol]?[key]?.quote.sourceTime ?? .distantPast) {
                result[symbol,default:[:]][key]=mark
            }
        }
        return result
    }
    static func inherited(_ marks:[String:ExtendedMark],now:Date) -> ExtendedMark? {
        guard ExchangeCalendar.phase(now) == .pre else { return nil }
        let cal=ExchangeCalendar.calendar(.usd)
        let today=cal.startOfDay(for:now)
        guard let previous=ExchangeCalendar.previous(today,.usd) else { return nil }
        let night=marks[ExchangeCalendar.Phase.night.rawValue]
        let post=marks[ExchangeCalendar.Phase.post.rawValue]
        for var mark in [night,post].compactMap({$0}) {
            let stamp=mark.quote.sourceTime
            guard !mark.snapshot, stamp<=now,
                  let closed=ExchangeCalendar.latestClosed(stamp,.usd), cal.isDate(closed,inSameDayAs:previous),
                  mark.quote.price>0 else { continue }
            mark.source += " · 继承估值"
            return mark
        }
        return nil
    }
}
extension MarketService {
    /// Eastmoney's extended fields are snapshots without a verified trade
    /// timestamp. Keep the observation time separate from the trade time.
    static func eastmoneySnapshot(data:Data,symbol:String,market:Int,regular:Quote,now:Date) -> ExtendedMark? {
        guard let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              root["rc"] as? Int==0, let row=root["data"] as? [String:Any],
              (row["f57"] as? String)?.uppercased()==symbol.replacingOccurrences(of:".",with:"_").uppercased(),
              row["f107"] as? Int==market, let precision=row["f59"] as? Int, (0...8).contains(precision),
              let regularStamp=row["f86"] as? NSNumber,
              let day=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        let close=ExchangeCalendar.close(day,.usd), cal=ExchangeCalendar.calendar(.usd)
        let stamp=Date(timeIntervalSince1970:regularStamp.doubleValue)
        guard cal.isDate(stamp,inSameDayAs:day), stamp>=close.addingTimeInterval(-60), stamp<=now else { return nil }
        let phase=ExchangeCalendar.phase(now), field:String
        switch phase {
        case .pre: guard row["f833"] as? Int==5 else { return nil }; field="f482"
        case .post: field="f486"
        case .night: guard row["f833"] as? Int==2 else { return nil }; field="f826"
        default: return nil
        }
        guard let raw=Decimal(string:String(describing:row[field] ?? "")), raw>0 else { return nil }
        let price=raw/pow(Decimal(10),precision)
        let quote=Quote(symbol:symbol,name:regular.name,price:price,previousClose:nil,sourceTime:.distantPast,
                        fetchedAt:now,capitalization:regular.capitalization)
        return ExtendedMark(quote:quote,phase:phase,start:close,source:"东方财富",snapshot:true)
    }
    static func extended(_ symbol: String, regular: Quote, now: Date, deadline:Date?=nil,
                         evidence:NightEvidenceCollector?=nil) async -> ExtendedMark? {
        let limit=deadline ?? now.addingTimeInterval(24)
        let phase=ExchangeCalendar.phase(now)
        func get(_ address:String) async -> Data? {
            let remaining=limit.timeIntervalSinceNow
            guard !Task.isCancelled, remaining>0, ExchangeCalendar.phase(Date())==phase else { return nil }
            return try? await request(address,timeout:min(5,remaining))
        }
        guard currencyForSymbol(symbol) == .usd, [.pre,.post,.night].contains(phase),
              let code=code(symbol), let lastDay=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        let cal=ExchangeCalendar.calendar(.usd), start=ExchangeCalendar.close(lastDay,.usd)
        guard cal.isDate(regular.sourceTime,inSameDayAs:lastDay), regular.sourceTime<=now,
              regular.sourceTime>=ExchangeCalendar.at(lastDay,minute:570,currency:.usd) else { return nil }
        func mark(_ price: Decimal,_ time: Date,_ source: String) -> ExtendedMark? {
            let received=Date()
            guard !Task.isCancelled, received<limit, ExchangeCalendar.phase(received)==phase,
                  price>0, time>=start || phase == .pre, time<=received,
                  ExchangeCalendar.phase(time)==phase else { return nil }
            return ExtendedMark(quote:Quote(symbol:symbol,name:regular.name,price:price,previousClose:regular.price,
                sourceTime:time,fetchedAt:received,capitalization:regular.capitalization),phase:phase,start:start,source:source)
        }
        let fmt=DateFormatter(); fmt.locale=Locale(identifier:"en_US_POSIX"); fmt.timeZone=cal.timeZone
        fmt.dateFormat="yyyy-MM-dd HH:mm:ss"
        var cachedBaidu:ExtendedMark?
        if phase == .night {
            let preferred=regular.name.localizedCaseInsensitiveContains("ETF") ? "etf" : "stock"
            let alternate=preferred=="etf" ? "stock" : "etf"
            var best:ExtendedMark?
            var noTrade=0
            for source in ["merge","blueocean"] {
                for kind in [preferred,alternate] {
                    guard let bytes=await get("https://finance.pae.baidu.com/sapi/v1/quotation?financeType=\(kind)&market=us&code=\(symbol)&period=overnight&nightSource=\(source)&quoteMode=realtime") else { break }
                    guard let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                          String(describing:root["ResultCode"] ?? "")=="0",
                          let data=root["Result"] as? [String:Any], data["period"] as? String=="overnight",
                          data["currentSection"] as? String=="NIGHT",
                          let info=data["basicinfos"] as? [String:Any], (info["code"] as? String)?.uppercased()==symbol,
                          info["exchange"] as? String=="US" else { continue }
                    if NightEvidencePolicy.baiduNoTrade(data:data) { noTrade+=1 }
                    for row in data["detailInfos"] as? [[String:Any]] ?? [] {
                        guard let seconds=Double(String(describing:row["time"] ?? "")),
                              let volume=Double(String(describing:row["volume"] ?? "")), volume>0,
                              let price=Decimal(string:String(describing:row["price"] ?? "")) else { continue }
                        if let candidate=mark(price,Date(timeIntervalSince1970:seconds),"百度股市通"),
                           candidate.quote.sourceTime > (best?.quote.sourceTime ?? .distantPast) { best=candidate }
                    }
                    if let best, Date().timeIntervalSince(best.quote.sourceTime)<=900 { return best }
                }
            }
            cachedBaidu=best
            await evidence?.record(.baidu,best != nil ? .trade : noTrade==4 ? .noTrade : .unavailable)
        }
        if phase != .night,
           let bytes=await get("https://finance.pae.baidu.com/selfselect/getstockquotation?group=quotation_minute_us&market_type=us&code=\(symbol)&newFormat=1&all=1"),
           let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any], String(describing:root["ResultCode"] ?? "")=="0",
           let data=root["Result"] as? [String:Any], data["code"]==nil,
           let info=data["basicinfos"] as? [String:Any], (info["code"] as? String)?.uppercased()==symbol, info["exchange"] as? String=="US",
           let trade=data["outMarketInfo"] as? [String:Any],
           String(describing:trade["type"] ?? "") == (phase == .pre ? "1" : "2"),
           let price=Decimal(string:String(describing:trade["price"] ?? "")) {
            fmt.dateFormat="yyyy-MM-dd"
            let stamp=fmt.string(from:now)+" "+(trade["time"] as? String ?? "")
            fmt.dateFormat="yyyy-MM-dd HH:mm:ss"
            if let time=fmt.date(from:stamp), let candidate=mark(price,time,"百度股市通") { return candidate }
        }
        func eastmoney() async -> ExtendedMark? {
            let em=symbol.replacingOccurrences(of:".",with:"_")
            let preferred=regular.vendor.flatMap { vendor -> Int? in
                if vendor.hasSuffix(".OQ") { return 105 }
                if vendor.hasSuffix(".N") { return 106 }
                if vendor.hasSuffix(".AM") { return 107 }
                return nil
            }
            var markets:[Int]=[]
            for market in [preferred,105,106,107].compactMap({$0}) where !markets.contains(market) { markets.append(market) }
            for market in markets {
                let url="https://push2highdec.eastmoney.com/api/qt/stock/get?secid=\(market).\(em)&forcect=1&fields=f43,f57,f86,f107,f59,f833,f482,f483,f484,f486,f487,f488,f826,f827,f828&ut=f057cbcbce2a86e2866ab8877db1d059&fltt=1&invt=2&dect=1"
                if let bytes=await get(url) {
                    let received=Date()
                    if let snapshot=eastmoneySnapshot(data:bytes,symbol:symbol,market:market,regular:regular,now:received),
                       snapshot.phase==phase { return snapshot }
                    if phase == .night, NightEvidencePolicy.eastmoneyState(data:bytes,symbol:symbol,market:market,now:received) == .noTrade {
                        await evidence?.record(.eastmoney,.noTrade)
                        return nil
                    }
                }
            }
            if phase == .night { await evidence?.record(.eastmoney,.unavailable) }
            return nil
        }
        if phase != .night, let snapshot=await eastmoney() { return snapshot }
        var tencent: ExtendedMark?
        let vendor=regular.vendor.map {"us"+$0} ?? code
        if let bytes=await get("https://web.ifzq.gtimg.cn/appstock/app/usfqkline/get?param=\(vendor),day,,,1,qfq"),
           let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
           let all=root["data"] as? [String:Any], let stock=all[vendor] as? [String:Any], let pan=stock["pandata"] as? [String:Any] {
            let tag=pan["tag"] as? String ?? ""
            let allowed=phase == .pre ? tag == "before" : phase == .post ? tag == "after" : ["night","overnight"].contains(tag)
            if allowed, let price=Decimal(string:String(describing:pan["last"] ?? "")),
               (Double(String(describing:pan["volume"] ?? "")) ?? 0)>0,
               let time=fmt.date(from:pan["time"] as? String ?? "") { tencent=mark(price,time,"腾讯自选股") }
        }
        if phase == .night {
            if let tencent, Date().timeIntervalSince(tencent.quote.sourceTime)<=900 { return tencent }
            if let cachedBaidu { _=await eastmoney(); return cachedBaidu }
            if let tencent { return tencent }
            if let snapshot=await eastmoney() { return snapshot }
        }
        return tencent
    }

}

struct SessionResult {
    var amount: Decimal = 0
    var opening: Decimal = 0
    var complete = true
    var conversionComplete = true
    var hasMarks = false
    var unavailable = 0
}
enum QuoteUniverse {
    static func symbols(entries:[Entry],holdings:[Position],watchlist:[String],now:Date) -> Set<String> {
        let sold=entries.filter {!$0.voided && $0.kind == .sell && $0.date>now.addingTimeInterval(-7*86400) && $0.date<=now}.map(\.symbol)
        return Set(holdings.map(\.symbol)+watchlist+sold)
    }
}
enum SessionPerformance {
    struct Mark {
        var start:Date
        var end:Date
        var baseline:Decimal
        var price:Decimal
        var frozen:Bool
    }
    static func defaultStart(_ now:Date,_ c:Currency,advanced:Bool) -> Date? {
        if advanced && c == .usd && [.pre,.post,.night].contains(ExchangeCalendar.phase(now)) {
            return ExchangeCalendar.latestClosed(now,c).map { ExchangeCalendar.close($0,c) }
        }
        let cal=ExchangeCalendar.calendar(c), day=cal.startOfDay(for:now)
        let active=ExchangeCalendar.tradingDay(day,c) && now>=ExchangeCalendar.at(day,minute:570,currency:c) && now<ExchangeCalendar.close(day,c)
        let anchor=active ? day : ExchangeCalendar.latestClosed(now,c)
        return anchor.flatMap { ExchangeCalendar.previous($0,c) }.map { ExchangeCalendar.close($0,c) }
    }
    static func calculate(entries: [Entry], quotes: [String:Quote], extended: [String:ExtendedMark],
                          fx: FX?, currency: Currency, now: Date, advanced: Bool = true,
                          weekendStart:Date? = nil, weekendMarks:[String:Mark] = [:]) -> SessionResult {
        let active=entries.filter {!$0.voided && $0.date<=now}
        let state=(try? LedgerState.replay(active)) ?? LedgerState()
        let markClock=ExtendedMark.Clock(now:now)
        var result=SessionResult()
        func convert(_ v:Decimal,_ c:Currency) -> Decimal? { v==0 || c==currency ? v : fx?.safeConvert(v,from:c,to:currency) }
        var starts:[Currency:Date]=[:]
        for c in Set(active.map(\.currency)) {
            if let start=weekendStart ?? defaultStart(now,c,advanced:advanced) { starts[c]=start }
        }
        var symbols=Set(state.holdings.map(\.symbol))
        for e in active where e.kind == .sell && e.date > (starts[e.currency] ?? now) && e.date > now.addingTimeInterval(-7*86400) {
            symbols.insert(e.symbol)
        }
        guard !symbols.isEmpty else { return result }
        for symbol in symbols {
            let c=currencyForSymbol(symbol), cal=ExchangeCalendar.calendar(c)
            guard let selected=starts[c] else { result.unavailable+=1; result.complete=false; continue }
            var mark:Mark?
            if weekendStart != nil { mark=weekendMarks[symbol] }
            else if let ext=extended[symbol], !ext.snapshot, c == .usd, ext.isCurrent(clock:markClock),
               let base=ext.quote.previousClose, base>0 {
                mark=Mark(start:ext.start,end:ext.quote.sourceTime,baseline:base,price:ext.quote.price,frozen:false)
            } else if !(advanced && c == .usd && [.pre,.post,.night].contains(ExchangeCalendar.phase(now))),
                      let q=quotes[symbol], let base=q.previousClose, base>0, q.price>0, q.sourceTime<=now {
                let day=cal.startOfDay(for:q.sourceTime), today=cal.startOfDay(for:now)
                let expected:Date?
                if ExchangeCalendar.tradingDay(today,c) && now>=ExchangeCalendar.at(today,minute:570,currency:c) {
                    expected=today
                } else { expected=ExchangeCalendar.latestClosed(now,c) }
                if let expected, cal.isDate(day,inSameDayAs:expected), let previous=ExchangeCalendar.previous(day,c) {
                    mark=Mark(start:ExchangeCalendar.close(previous,c),end:q.sourceTime,baseline:base,price:q.price,
                              frozen:q.sourceTime>=ExchangeCalendar.close(day,c))
                }
            }
            let start=mark?.start ?? selected, through=mark?.frozen == true ? mark!.end : now
            starts[c]=min(starts[c] ?? start,start)
            var opening:Decimal=0, change:Decimal=0, net:Decimal=0, adjustment:Decimal=0
            var unpriced=false, windowTrade=false
            for e in active where e.symbol==symbol && e.kind.isTrade {
                let sign:Decimal=e.kind == .buy ? 1 : -1
                if e.date<=start { opening += e.shares*sign }
                else {
                    adjustment += e.amount*sign
                    if e.date<=through {
                        windowTrade=true; change += e.shares*sign; net += e.amount*sign
                        if let mark, e.date>mark.end { unpriced=true }
                    }
                }
            }
            let ending=opening+change
            let valid=opening>=0 && ending>=0 && (opening==0 || (mark?.baseline ?? 0)>0) &&
                (ending==0 || ((mark?.price ?? 0)>0 && !unpriced))
            let estimate=mark?.baseline ?? quotes[symbol]?.price ?? 0
            if weekendStart != nil && c != .usd {
                // Domestic markets are closed during the US weekend window.
            } else if valid && (mark != nil || (windowTrade && opening==0 && ending==0)) {
                let pnl=ending*(mark?.price ?? 0)-opening*(mark?.baseline ?? 0)-net
                if let value=convert(pnl,c) { result.amount+=value; result.hasMarks=true }
                else { result.complete=false; result.conversionComplete=false }
            } else { result.unavailable+=1; result.complete=false }
            if let basis=convert(opening*estimate+adjustment,c) { result.opening+=basis }
            else { result.complete=false; result.conversionComplete=false }
        }
        for (c,cash) in state.cash {
            if let v=convert(cash,c) { result.opening+=v }
            else { result.complete=false; result.conversionComplete=false }
        }
        for e in active where e.kind == .deposit || e.kind == .withdrawal {
            if let start=starts[e.currency], e.date>start {
                if let flow=convert(e.amount,e.currency) { result.opening -= e.kind == .deposit ? flow : -flow }
                else { result.complete=false; result.conversionComplete=false }
            }
        }
        return result
    }
}
