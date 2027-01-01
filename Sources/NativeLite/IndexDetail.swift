import SwiftUI

struct IndexSeriesResult:Sendable {
    var bars:[TrendBar]=[]
    var previous:Double?=nil
    var zone:TimeZone?=nil
}

enum IndexSeries {
    static func previousClose(_ raw:Any?) -> Double? {
        let value=(raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap(Double.init)
        return value.flatMap {$0.isFinite && $0>0 ? $0 : nil}
    }
    /// Exchange zones for global indices. Tencent indices use their currency calendar.
    private static let zones=["gzN225":"Asia/Tokyo","gzKS11":"Asia/Seoul","gzTWII":"Asia/Taipei",
            "gzENSEX":"Asia/Kolkata","gzFTSTI":"Asia/Singapore","ftFBMKLCI":"Asia/Kuala_Lumpur",
            "ukUKX":"Europe/London","ftDAX30":"Europe/Berlin","gzFCHI":"Europe/Paris",
            "ftE3X":"Europe/Paris","ftFTSEMIB":"Europe/Rome","gzIBEX":"Europe/Madrid",
            "gzAEX":"Europe/Amsterdam","gzPSI20":"Europe/Lisbon","gzGSPTSE":"America/Toronto",
            "gzMXX":"America/Mexico_City","gzS51":"Australia/Sydney"]
    static func displayZone(_ id:String) -> TimeZone? {
        zones[id].flatMap(TimeZone.init(identifier:))
    }
    static func chartMarket(_ id:String) -> Currency {
        if id.hasPrefix("sh") || id.hasPrefix("sz") { return .cny }
        if id.hasPrefix("hk") { return .hkd }
        return .usd
    }
    static let yahoo: [String:String] = [
        "gzN225":"^N225","gzGSPTSE":"^GSPTSE","gzMXX":"^MXX","ukUKX":"^FTSE","ftDAX30":"^GDAXI",
        "gzFCHI":"^FCHI","ftE3X":"E3X.FGI","ftFTSEMIB":"FTSEMIB.MI","gzIBEX":"^IBEX",
        "gzAEX":"^AEX","gzPSI20":"PSI20.LS","gzKS11":"^KS11","gzTWII":"^TWII",
        "gzENSEX":"^BSESN","gzFTSTI":"^STI","ftFBMKLCI":"^KLSE","gzS51":"^AXJO"
    ]
    static func tencent(_ id: String) -> String? {
        if ["s_usDJI","s_usIXIC","s_usINX"].contains(id) { return "us." + id.dropFirst(4) }
        if id == "hkHSI" || id == "hkHSTECH" || id.range(of:"^(sh|sz)[0-9]{6}$",options:.regularExpression) != nil { return id }
        return nil
    }
    static func fetch(_ id: String, period: String) async -> [TrendBar] {
        await fetchResult(id,period:period).bars
    }
    static func yahooBars(times:[Double],quote:[String:Any],closes:[Any],now:Date) -> [TrendBar] {
        // JSON arrays may bridge through NSArray. Decode each field once so
        // processing a long series does not repeatedly bridge whole arrays.
        let opens=quote["open"] as? [Any]
        let highs=quote["high"] as? [Any]
        let lows=quote["low"] as? [Any]
        let cutoff=now.timeIntervalSince1970
        func value(_ values:[Any]?,_ i:Int,_ fallback:Double) -> Double {
            guard let values, i<values.count, let v=values[i] as? Double, v.isFinite, v>0 else { return fallback }
            return v
        }
        return times.enumerated().compactMap { i,t in
            guard i<closes.count, let c=closes[i] as? Double, c.isFinite, c>0, t.isFinite, t<=cutoff else { return nil }
            return TrendBar(date:Date(timeIntervalSince1970:t),open:value(opens,i,c),high:value(highs,i,c),low:value(lows,i,c),close:c)
        }
    }
    static func fetchResult(_ id:String,period:String) async -> IndexSeriesResult {
        let minute=["today","five"].contains(period)
        if let code=tencent(id) {
            if minute {
                let path=code.hasPrefix("us.") ? "dayus" : "day"
                guard let data=try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/query?code=\(code)"),
                      let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
                      let days=stock["data"] as? [[String:Any]] else { return IndexSeriesResult() }
                let calendar=ExchangeCalendar.calendar(chartMarket(id))
                let latest=days.sorted { ($0["date"] as? String ?? "") > ($1["date"] as? String ?? "") }
                let bars=latest.prefix(period == "five" ? 5 : 1).flatMap { day -> [TrendBar] in
                    guard let date=day["date"] as? String, let rows=day["data"] as? [String],
                          let parser=ExchangeMinuteParser(date:date,calendar:calendar) else { return [] }
                    return rows.compactMap { row in
                        let parts=row.split(separator:" ")
                        guard parts.count>=2, let time=parser.time(parts[0]), let price=Double(parts[1]), price.isFinite, price>0 else { return nil }
                        return TrendBar(date:time,open:price,high:price,low:price,close:price)
                    }
                }.sorted {$0.date<$1.date}
                return IndexSeriesResult(bars:bars,previous:previousClose(latest.first?["prec"]))
            }
            guard let data=try? await MarketService.request("https://web.ifzq.gtimg.cn/appstock/app/kline/kline?param=\(code),\(period),,,120"),
                  let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
                  let rows=stock[period] as? [[Any]] else { return IndexSeriesResult() }
            let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=TimeZone(identifier:code.hasPrefix("us.") ? "America/New_York" : "Asia/Shanghai"); f.dateFormat="yyyy-MM-dd"
            let bars=rows.compactMap { row -> TrendBar? in
                guard row.count>=5, let date=f.date(from:String(describing:row[0])),
                      let o=Double(String(describing:row[1])), let c=Double(String(describing:row[2])),
                      let h=Double(String(describing:row[3])), let l=Double(String(describing:row[4])), min(o,c,h,l)>0 else { return nil }
                return TrendBar(date:date,open:o,high:h,low:l,close:c)
            }.sorted {$0.date<$1.date}
            return IndexSeriesResult(bars:bars)
        }
        guard let key=yahoo[id] else { return IndexSeriesResult() }
        let spec=["today":"5d&interval=1m","five":"5d&interval=1m","day":"1y&interval=1d","week":"5y&interval=1wk","month":"10y&interval=1mo"][period]
        guard let spec, let encoded=key.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
              let data=try? await MarketService.request("https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=\(spec)"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any], let chart=root["chart"] as? [String:Any],
              let result=(chart["result"] as? [[String:Any]])?.first, let meta=result["meta"] as? [String:Any],
              meta["symbol"] as? String == key, meta["instrumentType"] as? String == "INDEX",
              let times=result["timestamp"] as? [Double], let ind=result["indicators"] as? [String:Any],
              let quote=(ind["quote"] as? [[String:Any]])?.first, let closes=quote["close"] as? [Any] else { return IndexSeriesResult() }
        let bars=yahooBars(times:times,quote:quote,closes:closes,now:Date())
        if period == "today", let last=bars.last {
            var cal=Calendar(identifier:.gregorian)
            cal.timeZone=TimeZone(identifier:meta["exchangeTimezoneName"] as? String ?? "UTC") ?? .gmt
            return IndexSeriesResult(bars:bars.filter {cal.isDate($0.date,inSameDayAs:last.date)},zone:cal.timeZone)
        }
        return IndexSeriesResult(bars:bars,zone:(meta["exchangeTimezoneName"] as? String).flatMap(TimeZone.init(identifier:)))
    }
}

struct IndexDetail: View {
    @Environment(\.windowDismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let index: MarketIndex
    @State private var period="today"
    @State private var bars: [TrendBar]=[]
    @State private var selected:TrendBar?
    @State private var sourceZone:TimeZone?
    @State private var previousClose:Double?
    @State private var loading=false
    private let periods=["today","five","day","week","month"]
    private var range:FinancialRange {
        switch period {
        case "five": return .fiveDays
        case "day": return .daily
        case "week": return .weekly
        case "month": return .monthly
        default: return .day
        }
    }
    private func caption(_ bar:TrendBar) -> String {
        let zone=sourceZone ?? IndexSeries.displayZone(index.id) ?? ExchangeCalendar.calendar(IndexSeries.chartMarket(index.id)).timeZone
        let stamp=FinancialDateLabels.shared.string(bar.date,zone:zone,pattern:range.candle ? "yyyy-MM-dd" : "MM-dd HH:mm")
        if selected != nil && range.candle {
            return "\(stamp)  开\(StockPriceFormat.number(bar.open))  高\(StockPriceFormat.number(bar.high))  低\(StockPriceFormat.number(bar.low))  收\(StockPriceFormat.number(bar.close))"
        }
        let price=StockPriceFormat.number(bar.close)
        if range.candle {
            let source=IndexSeries.tencent(index.id) != nil ? "腾讯行情" : "Yahoo Finance"
            return source+"    "+stamp+"    收 "+price
        }
        return stamp+"    "+price
    }
    var body: some View {
        ScrollView {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(index.name).font(.title2.bold())
                Spacer()
                CopyImageButton { IndexShareArtwork(index:index,bars:bars,period:period,dark:scheme == .dark) }
                AndroidCloseButton { dismiss() }
            }
            HStack(alignment:.firstTextBaseline,spacing:10) {
                Text(IndexPresentation.value(index.value)).font(.system(size:26,weight:.bold))
                Text(IndexPresentation.change(index.change)).font(.system(size:16,weight:.semibold))
                    .foregroundStyle((Double(index.change) ?? 0)>=0 ? Ink.up : Ink.down)
            }
            SegmentBar(options:periods,selection:$period,label:{["today":"全天","five":"5日","day":"日K","week":"周K","month":"月K"][$0] ?? $0},expanded:true)
            if bars.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius:14).fill(Ink.pill)
                    if loading { ProgressView() } else { Text("暂无该指数走势").foregroundStyle(Ink.muted) }
                }.frame(height:135)
            } else {
                if let bar=selected ?? bars.last {
                    Text(caption(bar)).font(.system(size:10.5)).foregroundStyle(Ink.muted)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                FinancialChart(bars:bars,range:range,markets:[IndexSeries.chartMarket(index.id)],
                    baseline:period == "today" ? previousClose : nil,stock:true,
                    indexZone:sourceZone ?? IndexSeries.displayZone(index.id),selected:$selected)
                    .frame(height:135)
            }
            Text(IndexSeries.tencent(index.id) != nil ? "腾讯行情 · 可能延迟" : "Yahoo Finance · 可能延迟")
                .font(.caption).foregroundStyle(Ink.muted)
        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .task(id:period) {
            loading=true; bars=[]; selected=nil; sourceZone=nil; previousClose=nil
            let result=await IndexSeries.fetchResult(index.id,period:period)
            if !Task.isCancelled {
                bars=result.bars; sourceZone=result.zone; previousClose=result.previous; loading=false
            }
        }
    }
}
