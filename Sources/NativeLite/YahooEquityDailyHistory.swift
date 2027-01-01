import Foundation
import CoreFoundation

/// An optional whole-series fallback for US daily equity charts.
/// Yahoo's adjusted close supplies the adjustment factor for every OHLC field.
/// Do not append these bars to Tencent qfq bars or use them for ledger valuation.
enum YahooEquityDailyHistory {
    enum Period:String, CaseIterable {
        case day, week, month
        var range:String {
            switch self {
            case .day: return "1y"
            case .week: return "5y"
            case .month: return "10y"
            }
        }
    }
    private static let exchanges:Set<String>=["NMS","NGM","NCM","NYQ","ASE","PCX","BTS","BATS","IEX"]

    /// Permit plain US tickers and single-letter share classes. Yahoo uses a
    /// hyphen for the latter. The response must match the exact mapped symbol.
    static func yahooSymbol(_ symbol:String) -> String? {
        guard currencyForSymbol(symbol) == .usd,
              let match=symbol.range(of:"^[A-Z][A-Z0-9]{0,9}([.-][A-Z])?$",options:.regularExpression),
              match==symbol.startIndex..<symbol.endIndex else { return nil }
        return symbol.replacingOccurrences(of:".",with:"-")
    }

    static func url(symbol:String,period:Period = .day) -> URL? {
        guard let ticker=yahooSymbol(symbol) else { return nil }
        var components=URLComponents()
        components.scheme="https"
        components.host="query1.finance.yahoo.com"
        components.path="/v8/finance/chart/"+ticker
        components.queryItems=[
            URLQueryItem(name:"range",value:period.range),
            URLQueryItem(name:"interval",value:"1d"),
            URLQueryItem(name:"includeAdjustedClose",value:"true")
        ]
        return components.url
    }

    static func fetch(symbol:String,period:Period = .day,now:Date=Date()) async -> [TrendBar] {
        guard let address=url(symbol:symbol,period:period),
              let data=try? await MarketService.request(address.absoluteString) else { return [] }
        return parse(data:data,symbol:symbol,period:period,now:now)
    }

    static func parse(data:Data,symbol:String,period:Period = .day,now:Date) -> [TrendBar] {
        guard let ticker=yahooSymbol(symbol),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let chart=root["chart"] as? [String:Any],
              chart["error"] == nil || chart["error"] is NSNull,
              let results=chart["result"] as? [[String:Any]], results.count==1,
              let result=results.first, let meta=result["meta"] as? [String:Any],
              meta["symbol"] as? String == ticker,
              meta["instrumentType"] as? String == "EQUITY",
              meta["currency"] as? String == "USD",
              let exchange=meta["exchangeName"] as? String, exchanges.contains(exchange),
              meta["exchangeTimezoneName"] as? String == "America/New_York",
              meta["dataGranularity"] as? String == "1d",
              let times=result["timestamp"] as? [Any],
              let indicators=result["indicators"] as? [String:Any],
              let quotes=indicators["quote"] as? [[String:Any]], quotes.count==1,
              let quote=quotes.first,
              let adjusted=indicators["adjclose"] as? [[String:Any]], adjusted.count==1,
              let adj=adjusted.first?["adjclose"] as? [Any], adj.count==times.count,
              let opens=quote["open"] as? [Any], opens.count==times.count,
              let highs=quote["high"] as? [Any], highs.count==times.count,
              let lows=quote["low"] as? [Any], lows.count==times.count,
              let closes=quote["close"] as? [Any], closes.count==times.count,
              let zone=TimeZone(identifier:"America/New_York") else { return [] }

        func number(_ value:Any) -> Double? {
            guard let n=value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            let x=n.doubleValue
            return x.isFinite && x>0 ? x : nil
        }
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=zone
        var bars:[Date:TrendBar]=[:]
        for i in times.indices {
            guard let t=number(times[i]), t<=now.timeIntervalSince1970,
                  let o=number(opens[i]), let h=number(highs[i]),
                  let l=number(lows[i]), let c=number(closes[i]), let adjustedClose=number(adj[i]),
                  h>=max(o,c), l<=min(o,c), h>=l else { continue }
            let stamp=Date(timeIntervalSince1970:t)
            let minute=calendar.component(.hour,from:stamp)*60+calendar.component(.minute,from:stamp)
            guard (2...6).contains(calendar.component(.weekday,from:stamp)),
                  (570...960).contains(minute) else { continue }
            let day=calendar.startOfDay(for:stamp)
            guard bars[day]==nil else { return [] }
            let factor=adjustedClose/c
            let values=[o*factor,h*factor,l*factor,adjustedClose]
            guard values.allSatisfy({$0.isFinite && $0>0}) else { continue }
            bars[day]=TrendBar(date:day,open:values[0],high:max(values[1],values[0],values[3]),low:min(values[2],values[0],values[3]),
                               close:values[3],source:"Yahoo 前复权")
        }
        // Aggregate already-adjusted daily OHLC in New York civil time.
        // Weeks start Monday. The timestamp is the last observed trading day
        // of the period, including the current incomplete week or month.
        let daily=bars.values.sorted {$0.date<$1.date}
        guard period != .day else { return Array(daily.suffix(FinancialPlot.stockCandleLimit)) }
        func periodStart(_ day:Date) -> Date {
            if period == .week {
                let offset=(calendar.component(.weekday,from:day)+5)%7
                return calendar.date(byAdding:.day,value:-offset,to:day) ?? day
            }
            return calendar.date(from:calendar.dateComponents([.year,.month],from:day)) ?? day
        }
        var aggregated:[TrendBar]=[], previousKey:Date?
        for bar in daily {
            let key=periodStart(bar.date)
            if key==previousKey, let last=aggregated.indices.last {
                aggregated[last].high=max(aggregated[last].high,bar.high)
                aggregated[last].low=min(aggregated[last].low,bar.low)
                aggregated[last].close=bar.close
                aggregated[last].date=bar.date
            } else {
                aggregated.append(bar)
                previousKey=key
            }
        }
        return Array(aggregated.suffix(FinancialPlot.stockCandleLimit))
    }
}
