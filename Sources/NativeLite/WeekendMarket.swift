import Foundation

struct WeekendQuote {
    var price: Decimal
    var time: Date
    var source: String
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
        if let live, live.price>0, live.time>=start, live.time<end,
           (-5...60).contains(now.timeIntervalSince(live.time)) {
            var quote=regular
            quote.price=live.price; quote.previousClose=regular.price
            quote.sourceTime=live.time; quote.fetchedAt=now; quote.vendor=live.source
            return quote
        }
        if let post=archive[ExchangeCalendar.Phase.post.rawValue], !post.snapshot, post.quote.price>0,
           post.quote.sourceTime>=ExchangeCalendar.close(last,.usd), post.quote.sourceTime<=now,
           ExchangeCalendar.calendar(.usd).isDate(post.quote.sourceTime,inSameDayAs:last) {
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
            guard let base=closes[symbol], result[symbol]==nil, sane(price,base), time>=start, time<end,
                  (-5...60).contains(now.timeIntervalSince(time)) else { return }
            result[symbol]=WeekendQuote(price:price,time:time,source:source)
        }
        var req=URLRequest(url:URL(string:"https://api.hyperliquid.xyz/info")!,timeoutInterval:5)
        req.httpMethod="POST"; req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody=Data(#"{"type":"metaAndAssetCtxs","dex":"xyz"}"#.utf8)
        if let (data,res)=try? await URLSession.shared.data(for:req), (res as? HTTPURLResponse)?.statusCode==200,
           let root=try? JSONSerialization.jsonObject(with:data) as? [Any], root.count>=2,
           let meta=root[0] as? [String:Any], let universe=meta["universe"] as? [[String:Any]], let contexts=root[1] as? [[String:Any]] {
            let excluded=Set("CL GOLD SILVER COPPER PLATINUM PALLADIUM NATGAS URANIUM BRENTOIL WTI HO RB OIL GAS JPY EUR GBP AUD CAD CHF CNH DXY KRW USD XYZ100 SP500 US500 USTECH JP225 KR200 NIFTY US2000 VIX 10Y US10Y US30Y BTC ETH SOL XRP HYPE QNT BOT CAR".split(separator:" ").map(String.init))
            for (row,ctx) in zip(universe,contexts) {
                guard row["isDelisted"] as? Bool != true, let name=row["name"] as? String,
                      number(ctx["midPx"]) != nil, let price=number(ctx["markPx"]) else { continue }
                let symbol=canonical(String(name.split(separator:":").last ?? ""))
                if !excluded.contains(symbol) { accept(symbol,price,now,"Trade.xyz 标记价") }
            }
        }
        if result.count<closes.count,
           let bytes=try? await MarketService.request("https://fapi.binance.com/fapi/v1/exchangeInfo"),
           let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any], let rows=root["symbols"] as? [[String:Any]] {
            var catalog: [String:String]=[:]
            for row in rows where row["status"] as? String=="TRADING" && row["quoteAsset"] as? String=="USDT" && row["underlyingType"] as? String=="EQUITY" {
                guard let vendor=row["symbol"] as? String, let base=row["baseAsset"] as? String,
                      ["TRADIFI_PERPETUAL","PERPETUAL"].contains(row["contractType"] as? String ?? "") else { continue }
                catalog[vendor]=canonical(base)
            }
            if !catalog.isEmpty, let data=try? await MarketService.request("https://fapi.binance.com/fapi/v1/premiumIndex"),
               let rows=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] {
                for row in rows {
                    guard let symbol=catalog[row["symbol"] as? String ?? ""], let price=number(row["markPrice"]),
                          let ms=row["time"] as? Double else { continue }
                    accept(symbol,price,Date(timeIntervalSince1970:ms/1000),"Binance TradFi 标记价")
                }
            }
        }
        if result.count<closes.count,
           let data=try? await MarketService.request("https://api.perpetuals.polymarket.com/v1/info/instruments?category=equity"),
           let rows=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] {
            var catalog: [Int:(String,String)]=[:]
            for row in rows where row["category"] as? String=="equity" && row["instrument_type"] as? String=="perpetual" && row["close_only"] as? Bool != true {
                guard let id=row["instrument_id"] as? Int, let vendor=row["symbol"] as? String,
                      let display=row["display_symbol"] as? String, display.hasSuffix("-USD") else { continue }
                catalog[id]=(vendor,canonical(String(display.dropLast(4))))
            }
            if let data=try? await MarketService.request("https://api.perpetuals.polymarket.com/v1/info/tickers"),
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
        guard let start=windowStart(entries:entries,now:now),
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
                if let live=weekend[symbol], live.price>0, (-5...60).contains(now.timeIntervalSince(live.time)) {
                    marks[symbol] = .init(start:start,end:min(now,live.time),baseline:q.price,price:live.price,frozen:false)
                } else if let post=archive[symbol]?[ExchangeCalendar.Phase.post.rawValue], !post.snapshot,
                          post.quote.price>0, post.quote.sourceTime>=start, post.quote.sourceTime<=now,
                          ExchangeCalendar.calendar(.usd).isDate(post.quote.sourceTime,inSameDayAs:last) {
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
