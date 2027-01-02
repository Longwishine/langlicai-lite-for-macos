import Foundation

/// Performance marks may come from a perpetual contract. Spot fields are
/// independent and retain their own source and observation time.
struct WeekendQuote:Codable {
    var price: Decimal
    var time: Date
    var source: String
    var spotPrice:Decimal? = nil
    var spotTime:Date? = nil
    var spotSource:String? = nil
}
extension ExchangeCalendar {
    static func weekendWindow(_ now: Date) -> (Date,Date)? {
        let c=calendar(.usd)
        guard let last=latestClosed(now,.usd) else { return nil }
        let nextDay=c.date(byAdding:.day,value:1,to:last)!
        var next=nextDay
        for _ in 0..<10 where !tradingDay(next,.usd) { next=c.date(byAdding:.day,value:1,to:next)! }
        guard !c.isDate(next,inSameDayAs:nextDay) else { return nil }
        let early=c.component(.hour,from:close(last,.usd))==13
        let start=at(last,minute:(early ? 17 : 20)*60,currency:.usd)
        let end=at(c.date(byAdding:.day,value:-1,to:next)!,minute:1200,currency:.usd)
        return now>=start && now<end ? (start,end) : nil
    }
}
/// Coalesce full-market requests shared by portfolio and heatmap refreshes.
actor WeekendEndpointCache {
    static let shared=WeekendEndpointCache()
    private struct Entry { let data:Data?; let expires:Date }
    private var entries:[String:Entry]=[:]
    private var running:[String:Task<Data?,Never>]=[:]
    func load(_ url:String,ttl:TimeInterval) async -> Data? {
        if let entry=entries[url], entry.expires>Date() { return entry.data }
        if let task=running[url] { return await task.value }
        let task=Task { try? await MarketService.request(url,timeout:5) }
        running[url]=task
        let data=await task.value
        running[url]=nil
        entries[url]=Entry(data:data,expires:Date().addingTimeInterval(data==nil ? 30 : ttl))
        return data
    }
    func tradeXyz() async -> Data? {
        let key="trade.xyz"
        if let entry=entries[key], entry.expires>Date() { return entry.data }
        if let task=running[key] { return await task.value }
        let task=Task { () -> Data? in
            var req=URLRequest(url:URL(string:"https://api.hyperliquid.xyz/info")!,timeoutInterval:5)
            req.httpMethod="POST"; req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody=Data(#"{"type":"metaAndAssetCtxs","dex":"xyz"}"#.utf8)
            guard let (data,response)=try? await URLSession.shared.data(for:req),
                  (response as? HTTPURLResponse)?.statusCode==200, data.count<=2_097_152 else { return nil }
            return data
        }
        running[key]=task
        let data=await task.value
        running[key]=nil
        entries[key]=Entry(data:data,expires:Date().addingTimeInterval(data==nil ? 30 : 10))
        return data
    }
}
enum WeekendMarket {
    struct ValuationContext {
        let start:Date
        let end:Date
        let last:Date
    }
    static func context(now:Date) -> ValuationContext? {
        guard let (start,end)=ExchangeCalendar.weekendWindow(now),
              let last=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        return ValuationContext(start:start,end:end,last:last)
    }
    static func liveMark(_ mark:WeekendQuote?,now:Date,context:ValuationContext) -> WeekendQuote? {
        guard let mark, mark.price>0, mark.time>=context.start, mark.time<context.end,
              (-5...60).contains(now.timeIntervalSince(mark.time)) else { return nil }
        return mark
    }
    static func postMark(_ mark:ExtendedMark?,regular:Quote,now:Date,context:ValuationContext) -> ExtendedMark? {
        let close=ExchangeCalendar.close(context.last,.usd), calendar=ExchangeCalendar.calendar(.usd)
        guard let mark, !mark.snapshot, mark.phase == .post, mark.start==close,
              mark.quote.symbol==regular.symbol, mark.quote.price>0, mark.quote.sourceTime>=close,
              mark.quote.sourceTime<=close.addingTimeInterval(4*3600+20*60), mark.quote.sourceTime<=now,
              calendar.isDate(mark.quote.sourceTime,inSameDayAs:context.last) else { return nil }
        return mark
    }
    /// Weekend quotes are needed for the entire quote universe, including
    /// watchlist-only symbols. Portfolio performance has a separate scope.
    static func closes(symbols:Set<String>,quotes:[String:Quote],now:Date) -> [String:Decimal] {
        guard let context=context(now:now) else { return [:] }
        let calendar=ExchangeCalendar.calendar(.usd)
        var result:[String:Decimal]=[:]
        for symbol in symbols where currencyForSymbol(symbol) == .usd {
            guard let quote=quotes[symbol], quote.symbol==symbol, quote.price>0,
                  quote.sourceTime<=now, calendar.isDate(quote.sourceTime,inSameDayAs:context.last) else { continue }
            result[symbol]=quote.price
        }
        return result
    }
    /// Tencent's regular quote and after-hours snapshot have separate timestamps.
    /// Accept only the requested US instrument and the last completed session.
    static func parsePost(data:Data,code:String,regular:Quote,now:Date) -> ExtendedMark? {
        guard let context=context(now:now),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              root["code"] as? Int==0, let all=root["data"] as? [String:Any],
              let row=all[code] as? [String:Any],
              let qt=row["qt"] as? [String:Any], let fields=qt[code] as? [String], fields.count>35,
              fields[35]=="USD",
              fields[2].replacingOccurrences(of:"\\.(OQ|N|AM)$",with:"",options:.regularExpression)==regular.symbol,
              let pan=row["pandata"] as? [String:Any], pan["tag"] as? String=="after",
              let price=Decimal(string:String(describing:pan["last"] ?? "")), price>0,
              (Double(String(describing:pan["volume"] ?? "")) ?? 0)>0,
              regular.price>0, regular.sourceTime<=now else { return nil }
        let cal=ExchangeCalendar.calendar(.usd), close=ExchangeCalendar.close(context.last,.usd)
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX"); fmt.timeZone=cal.timeZone
        fmt.dateFormat="yyyy-MM-dd HH:mm:ss"; fmt.isLenient=false
        guard let regularTime=fmt.date(from:fields[30]), fmt.string(from:regularTime)==fields[30],
              regularTime>=close, regularTime<=now, cal.isDate(regularTime,inSameDayAs:context.last),
              (Decimal(string:fields[3]) ?? 0)>0,
              let stamp=pan["time"] as? String, let time=fmt.date(from:stamp), fmt.string(from:time)==stamp,
              cal.isDate(regular.sourceTime,inSameDayAs:context.last), regular.sourceTime>=close,
              cal.isDate(time,inSameDayAs:context.last), time>=close,
              time<=close.addingTimeInterval(4*3600+20*60),
              time<=now else { return nil }
        let quote=Quote(symbol:regular.symbol,name:regular.name,price:price,previousClose:regular.price,
                        sourceTime:time,fetchedAt:now,capitalization:regular.capitalization)
        return ExtendedMark(quote:quote,phase:.post,start:close,source:"腾讯自选股")
    }
    static func fetchPosts(quotes:[String:Quote],now:Date) async -> [String:ExtendedMark] {
        guard context(now:now) != nil else { return [:] }
        let pending=Array(quotes.values)
        return await withTaskGroup(of:(String,ExtendedMark?).self,returning:[String:ExtendedMark].self) { group in
            var next=0, result:[String:ExtendedMark]=[:]
            func start(_ index:Int) {
                let quote=pending[index]
                group.addTask {
                    let vendor=quote.vendor.flatMap { value in
                        ["\(quote.symbol).OQ","\(quote.symbol).N","\(quote.symbol).AM"].contains(value) ? "us"+value : nil
                    }
                    var codes:[String]=[]
                    for code in [quote.symbol.contains(".") ? vendor : nil,"us"+quote.symbol,vendor].compactMap({$0})
                        where !codes.contains(code) { codes.append(code) }
                    for code in codes where !Task.isCancelled {
                        guard let data=try? await MarketService.request(
                            "https://web.ifzq.gtimg.cn/appstock/app/usfqkline/get?param=\(code),day,,,1,qfq",timeout:5)
                        else { continue }
                        if let mark=parsePost(data:data,code:code,regular:quote,now:now) { return (quote.symbol,mark) }
                    }
                    return (quote.symbol,nil)
                }
            }
            while next<min(8,pending.count) { start(next); next+=1 }
            for await (symbol,mark) in group {
                if let mark { result[symbol]=mark }
                if next<pending.count && !Task.isCancelled { start(next); next+=1 }
            }
            return result
        }
    }
    /// Only request a post close when neither a live weekend mark nor a valid
    /// archived post close is available. Failed requests retry after five minutes.
    static func postCandidates(quotes:[String:Quote],live:[String:WeekendQuote],
                               archive:[String:[String:ExtendedMark]],attempts:[String:Date],now:Date) -> [String:Quote] {
        guard let context=context(now:now) else { return [:] }
        return quotes.filter { symbol,quote in
            if let attempted=attempts[symbol], (0..<300).contains(now.timeIntervalSince(attempted)) { return false }
            return valuationQuote(regular:quote,live:live[symbol],archive:archive[symbol] ?? [:],
                                  now:now,context:context)==nil
        }
    }
    /// Preserve the actual source time when using a live weekend mark or a
    /// previously recorded post-market close. A carried mark is never retimed.
    static func valuationQuote(regular:Quote,live:WeekendQuote?,archive:[String:ExtendedMark],now:Date) -> Quote? {
        guard let context=context(now:now) else { return nil }
        return valuationQuote(regular:regular,live:live,archive:archive,now:now,context:context)
    }
    static func valuationQuote(regular:Quote,live:WeekendQuote?,archive:[String:ExtendedMark],now:Date,
                               context:ValuationContext) -> Quote? {
        let start=context.start, end=context.end, last=context.last
        guard regular.price>0, regular.sourceTime<=now,
              ExchangeCalendar.calendar(.usd).isDate(regular.sourceTime,inSameDayAs:last) else { return nil }
        if let live, let price=live.spotPrice, price>0, let time=live.spotTime,
           time>=ExchangeCalendar.close(last,.usd), time<=ExchangeCalendar.close(last,.usd).addingTimeInterval(4*3600+20*60), time<=now,
           ExchangeCalendar.calendar(.usd).isDate(time,inSameDayAs:last) {
            var quote=regular
            quote.price=price; quote.previousClose=regular.price
            quote.sourceTime=time; quote.fetchedAt=now; quote.vendor=live.spotSource ?? "盘后参考"
            return quote
        }
        if let post=postMark(archive[ExchangeCalendar.Phase.post.rawValue],regular:regular,now:now,context:context) {
            var quote=post.quote
            quote.previousClose=regular.price
            return quote
        }
        return nil
    }
    static func isRealWeekend(_ now:Date) -> Bool {
        let cal=ExchangeCalendar.calendar(.usd), weekday=cal.component(.weekday,from:now)
        return weekday==1 || weekday==7 || (weekday==6 && cal.component(.hour,from:now)>=20)
    }
    static func number(_ raw: Any?) -> Decimal? {
        guard let raw, let n=Decimal(string:String(describing:raw)), n>0 else { return nil }; return n
    }
    static func canonical(_ raw: String) -> String {
        let s=raw.uppercased()
        return ["BRKB":"BRK.B","BRK-B":"BRK.B","BFB":"BF.B","BF-B":"BF.B"][s] ?? s
    }
    static func sane(_ value: Decimal,_ base: Decimal) -> Bool {
        base>0 && value/base>=Decimal(string:"0.65")! && value/base<=Decimal(string:"1.45")!
    }
    static func fetch(_ closes: [String:Decimal], now: Date) async -> [String:WeekendQuote] {
        guard !closes.isEmpty, let (start,end)=ExchangeCalendar.weekendWindow(now) else { return [:] }
        var result: [String:WeekendQuote]=[:]
        func accept(_ symbol: String,_ price: Decimal,_ time: Date,_ source: String) {
            let received=Date()
            guard ExchangeCalendar.weekendWindow(received)?.0==start else { return }
            guard let base=closes[symbol], result[symbol]==nil, sane(price,base), time>=start, time<end,
                  (-5...60).contains(received.timeIntervalSince(time)) else { return }
            result[symbol]=WeekendQuote(price:price,time:time,source:source)
        }
        if let data=await WeekendEndpointCache.shared.tradeXyz(),
           let root=try? JSONSerialization.jsonObject(with:data) as? [Any], root.count>=2,
           let meta=root[0] as? [String:Any], let universe=meta["universe"] as? [[String:Any]], let contexts=root[1] as? [[String:Any]] {
            let excluded=Set("CL GOLD SILVER COPPER PLATINUM PALLADIUM NATGAS URANIUM BRENTOIL WTI HO RB OIL GAS JPY EUR GBP AUD CAD CHF CNH DXY KRW USD XYZ100 SP500 US500 USTECH JP225 KR200 NIFTY US2000 VIX 10Y US10Y US30Y BTC ETH SOL XRP HYPE QNT BOT CAR".split(separator:" ").map(String.init))
            for (row,ctx) in zip(universe,contexts) {
                guard row["isDelisted"] as? Bool != true, let name=row["name"] as? String,
                      number(ctx["midPx"]) != nil, let price=number(ctx["markPx"]) else { continue }
                let symbol=canonical(String(name.split(separator:":").last ?? ""))
                if !excluded.contains(symbol) { accept(symbol,price,Date(),"Trade.xyz 标记价") }
            }
        }
        if result.count<closes.count,
           let bytes=await WeekendEndpointCache.shared.load("https://fapi.binance.com/fapi/v1/exchangeInfo",ttl:600),
           let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any], let rows=root["symbols"] as? [[String:Any]] {
            var catalog: [String:String]=[:]
            for row in rows where row["status"] as? String=="TRADING" && row["quoteAsset"] as? String=="USDT" && row["underlyingType"] as? String=="EQUITY" {
                guard let vendor=row["symbol"] as? String, let base=row["baseAsset"] as? String,
                      ["TRADIFI_PERPETUAL","PERPETUAL"].contains(row["contractType"] as? String ?? "") else { continue }
                catalog[vendor]=canonical(base)
            }
            if !catalog.isEmpty, let data=await WeekendEndpointCache.shared.load("https://fapi.binance.com/fapi/v1/premiumIndex",ttl:10),
               let rows=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] {
                for row in rows {
                    guard let symbol=catalog[row["symbol"] as? String ?? ""], let price=number(row["markPrice"]),
                          let ms=row["time"] as? Double else { continue }
                    accept(symbol,price,Date(timeIntervalSince1970:ms/1000),"Binance TradFi 标记价")
                }
            }
        }
        if result.count<closes.count,
           let data=await WeekendEndpointCache.shared.load("https://api.perpetuals.polymarket.com/v1/info/instruments?category=equity",ttl:600),
           let rows=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] {
            var catalog: [Int:(String,String)]=[:]
            for row in rows where row["category"] as? String=="equity" && row["instrument_type"] as? String=="perpetual" && row["close_only"] as? Bool != true {
                guard let id=row["instrument_id"] as? Int, let vendor=row["symbol"] as? String,
                      let display=row["display_symbol"] as? String, display.hasSuffix("-USD") else { continue }
                catalog[id]=(vendor,canonical(String(display.dropLast(4))))
            }
            if let data=await WeekendEndpointCache.shared.load("https://api.perpetuals.polymarket.com/v1/info/tickers",ttl:10),
               let rows=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] {
                for row in rows {
                    guard let id=row["instrument_id"] as? Int, let (vendor,symbol)=catalog[id],
                          row["symbol"] as? String==vendor, let ms=row["timestamp"] as? Double, let price=number(row["mark_price"]) else { continue }
                    accept(symbol,price,Date(timeIntervalSince1970:ms/1000),"Polymarket 标记价")
                }
            }
        }
        return result
    }
    static func windowStart(entries:[Entry],now:Date) -> Date? {
        guard let (window,_)=ExchangeCalendar.weekendWindow(now),
              let last=ExchangeCalendar.latestClosed(window,.usd) else { return nil }
        let start=ExchangeCalendar.close(last,.usd)
        let active=entries.filter {!$0.voided && $0.date<=now}
        let state=(try? LedgerState.replay(active)) ?? LedgerState()
        return state.holdings.contains(where:{$0.currency == .usd}) ||
            active.contains(where:{$0.kind == .sell && $0.currency == .usd && $0.date>start}) ? start : nil
    }
    static func performance(entries: [Entry], quotes: [String:Quote], weekend: [String:WeekendQuote],
                            archive:[String:[String:ExtendedMark]] = [:], fx: FX?, currency: Currency, now: Date) -> SessionResult? {
        guard let start=windowStart(entries:entries,now:now), let context=context(now:now),
              let last=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        let active=entries.filter {!$0.voided && $0.date<=now}
        let state=(try? LedgerState.replay(active)) ?? LedgerState()
        let symbols=Set(state.holdings.map(\.symbol) + active.filter {$0.kind == .sell && $0.date>start}.map(\.symbol))
        var marks:[String:SessionPerformance.Mark]=[:]
        for symbol in symbols {
            let c=currencyForSymbol(symbol)
            guard let q=quotes[symbol], q.price>0, q.sourceTime<=now else { continue }
            if c == .usd {
                guard ExchangeCalendar.calendar(.usd).isDate(q.sourceTime,inSameDayAs:last) else { continue }
                if let live=liveMark(weekend[symbol],now:now,context:context) {
                    marks[symbol] = .init(start:start,end:min(now,live.time),baseline:q.price,price:live.price,frozen:false)
                } else if let post=postMark(archive[symbol]?[ExchangeCalendar.Phase.post.rawValue],
                                           regular:q,now:now,context:context) {
                    marks[symbol] = .init(start:start,end:now,baseline:q.price,price:post.quote.price,frozen:true)
                }
            } else if let day=ExchangeCalendar.latestClosed(now,c),
                      ExchangeCalendar.calendar(c).isDate(q.sourceTime,inSameDayAs:day),
                      !active.contains(where:{$0.symbol==symbol && $0.kind.isTrade && $0.date>start}) {
                marks[symbol] = .init(start:start,end:now,baseline:q.price,price:q.price,frozen:false)
            }
        }
        return SessionPerformance.calculate(entries:entries,quotes:quotes,extended:[:],fx:fx,currency:currency,
                                            now:now,weekendStart:start,weekendMarks:marks)
    }
}
