import Foundation

/// US regular-session minute fallback for empty or flat Tencent histories.
enum BaiduIntradayHistory {
    private static let calendar = ExchangeCalendar.calendar(.usd)

    private static func validSymbol(_ symbol:String) -> Bool {
        symbol.range(of:"^[A-Z][A-Z0-9.\\-]{0,19}$",options:.regularExpression) != nil
    }

    private static func price(_ text:String) -> Double? {
        guard text.count<=48,
              text.range(of:#"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#,
                         options:.regularExpression) != nil else { return nil }
        let parts=text.lowercased().split(separator:"e",omittingEmptySubsequences:false)
        let exponent=parts.count==2 ? Int(parts[1]) : 0
        guard let exponent, (-48...48).contains(exponent) else { return nil }
        let mantissa=String(parts[0]).trimmingCharacters(in:CharacterSet(charactersIn:"+-"))
        let digits=mantissa.split(separator:".",omittingEmptySubsequences:false)
        let precision=digits.joined().drop(while:{$0=="0"}).count
        let scale=(digits.count==2 ? digits[1].count : 0)-exponent
        guard precision<=24, (-8...12).contains(scale),
              let value=Double(text), value.isFinite, value>0 else { return nil }
        return value
    }

    static func needsFallback(_ bars:[TrendBar]) -> Bool {
        guard let last=bars.last else { return true }
        guard let day=calendar.dateInterval(of:.day,for:last.date) else { return false }
        var count=0
        var prices=Set<Double>()
        for bar in bars where bar.date >= day.start && bar.date < day.end {
            count+=1
            prices.insert(bar.close)
            if prices.count>1 { return false }
        }
        return count>=10
    }

    /// Accept only the requested US symbol and timestamps in its regular session.
    static func parse(data:Data,symbol:String,now:Date) -> [TrendBar] {
        guard validSymbol(symbol),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              String(describing:root["ResultCode"] ?? "")=="0",
              let result=root["Result"] as? [String:Any], result["code"]==nil,
              let info=result["basicinfos"] as? [String:Any],
              (info["code"] as? String)?.uppercased()==symbol,
              info["exchange"] as? String=="US",
              let rows=result["priceinfo"] as? [[String:Any]] else { return [] }
        let cutoff=now.addingTimeInterval(-7*86400)
        var points:[Date:TrendBar]=[:]
        for row in rows {
            let stampText=String(describing:row["time"] ?? "")
            let priceText=String(describing:row["price"] ?? "")
            guard let seconds=Int64(stampText), seconds>0,
                  let price=Self.price(priceText) else { continue }
            let date=Date(timeIntervalSince1970:Double(seconds))
            guard date>=cutoff, date<=now, ExchangeCalendar.tradingDay(date,.usd) else { continue }
            let minute=calendar.component(.hour,from:date)*60+calendar.component(.minute,from:date)
            let close=ExchangeCalendar.close(date,.usd)
            let closeMinute=calendar.component(.hour,from:close)*60+calendar.component(.minute,from:close)
            guard LiveTrendSampling.regular(date,.usd) || minute==closeMinute else { continue }
            points[date]=TrendBar(date:date,open:price,high:price,low:price,close:price,source:"百度")
        }
        return points.values.sorted {$0.date<$1.date}
    }

    /// Retain Tencent when the fallback is unavailable or offers no improvement.
    static func merge(tencent:[TrendBar],baidu:[TrendBar],fiveDays:Bool) -> [TrendBar] {
        guard needsFallback(tencent), !baidu.isEmpty else { return tencent }
        if !tencent.isEmpty && Set(baidu.map(\.close)).count<=1 { return tencent }
        if !fiveDays { return baidu }
        guard let last=baidu.last else { return tencent }
        let combined=(tencent.filter {!calendar.isDate($0.date,inSameDayAs:last.date)}+baidu)
            .sorted {$0.date<$1.date}
        let days=Set(combined.map {calendar.startOfDay(for:$0.date)}).sorted()
        let allowed=Set(days.suffix(5))
        return combined.filter {allowed.contains(calendar.startOfDay(for:$0.date))}
    }

    static func fetch(symbol:String,now:Date,fiveDays:Bool,tencent:[TrendBar]) async -> [TrendBar] {
        guard validSymbol(symbol), needsFallback(tencent) else { return tencent }
        var url=URLComponents()
        url.scheme="https"
        url.host="finance.pae.baidu.com"
        url.path="/selfselect/getstockquotation"
        url.queryItems=[
            URLQueryItem(name:"group",value:"quotation_minute_us"),
            URLQueryItem(name:"market_type",value:"us"),
            URLQueryItem(name:"code",value:symbol),
            URLQueryItem(name:"newFormat",value:"1"),
            URLQueryItem(name:"all",value:"1")
        ]
        guard let address=url.url?.absoluteString,
              let data=try? await MarketService.request(address,timeout:4), !Task.isCancelled else { return tencent }
        return merge(tencent:tencent,baidu:parse(data:data,symbol:symbol,now:now),fiveDays:fiveDays)
    }
}
