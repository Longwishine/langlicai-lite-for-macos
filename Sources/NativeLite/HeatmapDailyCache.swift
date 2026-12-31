import Foundation

actor HeatmapDailyCache {
    static let shared=HeatmapDailyCache()
    private var entries:[String:([TrendBar],Date)]=[:]
    private var pending:[String:Task<[TrendBar],Never>]=[:]

    func bars(_ quote:Quote, days:Int=40) async -> [TrendBar] {
        let symbol=quote.symbol+"|"+String(days)
        if let (bars,date)=entries[symbol], Date().timeIntervalSince(date)<(bars.isEmpty ? 30 : 600) { return bars }
        if let task=pending[symbol] { return await task.value }
        let task=Task { await Self.fetch(quote,days:days) }
        pending[symbol]=task
        let result=await task.value
        pending[symbol]=nil
        entries[symbol]=(result,Date())
        return result
    }

    private static func fetch(_ q:Quote, days:Int) async -> [TrendBar] {
        let currency=currencyForSymbol(q.symbol)
        guard let basic=MarketService.code(q.symbol) else { return [] }
        var code=basic
        if currency == .usd, let vendor=q.vendor, vendor.hasPrefix(q.symbol+"."),
           vendor.range(of:"^[A-Z0-9.\\-]+$",options:.regularExpression) != nil { code="us"+vendor }
        let path=currency == .usd ? "usfqkline" : "fqkline"
        let query="/appstock/app/\(path)/get?param=\(code),day,,,\(days),qfq"
        for host in ["https://proxy.finance.qq.com/ifzqgtimg","https://web.ifzq.gtimg.cn"] {
            guard !Task.isCancelled,
                  let bytes=try? await MarketService.request(host+query),
                  let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                  let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
                  let rows=(stock["qfqday"] ?? stock["day"]) as? [[Any]] else { continue }
            let f=DateFormatter()
            f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=ExchangeCalendar.calendar(currency).timeZone; f.dateFormat="yyyy-MM-dd"
            let bars=rows.compactMap { row -> TrendBar? in
                guard row.count>=5, let day=f.date(from:String(describing:row[0])),
                      let o=Double(String(describing:row[1])), let c=Double(String(describing:row[2])),
                      let h=Double(String(describing:row[3])), let l=Double(String(describing:row[4])),
                      min(o,c,h,l)>0, c.isFinite else { return nil }
                return TrendBar(date:day,open:o,high:h,low:l,close:c)
            }.sorted {$0.date<$1.date}
            if !bars.isEmpty { return bars }
        }
        return []
    }
}
