import SwiftUI
import Charts

enum IndexSeries {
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
        let minute=["today","five"].contains(period)
        if let code=tencent(id) {
            if minute {
                let path=code.hasPrefix("us.") ? "dayus" : "day"
                guard let data=try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/query?code=\(code)"),
                      let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
                      let days=stock["data"] as? [[String:Any]] else { return [] }
                let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
                f.timeZone=TimeZone(identifier:code.hasPrefix("us.") ? "America/New_York" : "Asia/Shanghai")
                f.dateFormat="yyyyMMdd HHmm"
                let latest=days.sorted { ($0["date"] as? String ?? "") > ($1["date"] as? String ?? "") }
                return latest.prefix(period == "five" ? 5 : 1).flatMap { day -> [TrendBar] in
                    guard let date=day["date"] as? String, let rows=day["data"] as? [String] else { return [] }
                    return rows.compactMap { row in
                        let parts=row.split(separator:" ")
                        guard parts.count>=2, let time=f.date(from:date+" "+parts[0]), let price=Double(parts[1]), price>0 else { return nil }
                        return TrendBar(date:time,open:price,high:price,low:price,close:price)
                    }
                }.sorted {$0.date<$1.date}
            }
            guard let data=try? await MarketService.request("https://web.ifzq.gtimg.cn/appstock/app/kline/kline?param=\(code),\(period),,,120"),
                  let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let all=root["data"] as? [String:Any], let stock=all[code] as? [String:Any],
                  let rows=stock[period] as? [[Any]] else { return [] }
            let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=TimeZone(identifier:code.hasPrefix("us.") ? "America/New_York" : "Asia/Shanghai"); f.dateFormat="yyyy-MM-dd"
            return rows.compactMap { row in
                guard row.count>=5, let date=f.date(from:String(describing:row[0])),
                      let o=Double(String(describing:row[1])), let c=Double(String(describing:row[2])),
                      let h=Double(String(describing:row[3])), let l=Double(String(describing:row[4])), min(o,c,h,l)>0 else { return nil }
                return TrendBar(date:date,open:o,high:h,low:l,close:c)
            }.sorted {$0.date<$1.date}
        }
        guard let key=yahoo[id] else { return [] }
        let spec=["today":"5d&interval=1m","five":"5d&interval=1m","day":"1y&interval=1d","week":"5y&interval=1wk","month":"10y&interval=1mo"][period]
        guard let spec, let encoded=key.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
              let data=try? await MarketService.request("https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=\(spec)"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any], let chart=root["chart"] as? [String:Any],
              let result=(chart["result"] as? [[String:Any]])?.first, let meta=result["meta"] as? [String:Any],
              meta["symbol"] as? String == key, meta["instrumentType"] as? String == "INDEX",
              let times=result["timestamp"] as? [Double], let ind=result["indicators"] as? [String:Any],
              let quote=(ind["quote"] as? [[String:Any]])?.first, let closes=quote["close"] as? [Any] else { return [] }
        let bars: [TrendBar]=times.enumerated().compactMap { i,t in
            guard i<closes.count, let c=closes[i] as? Double, c>0, t<=Date().timeIntervalSince1970 else { return nil }
            func value(_ field:String) -> Double {
                guard let a=quote[field] as? [Any], i<a.count, let v=a[i] as? Double, v>0 else { return c }; return v
            }
            return TrendBar(date:Date(timeIntervalSince1970:t),open:value("open"),high:value("high"),low:value("low"),close:c)
        }
        if period == "today", let last=bars.last {
            var cal=Calendar(identifier:.gregorian)
            cal.timeZone=TimeZone(identifier:meta["exchangeTimezoneName"] as? String ?? "UTC") ?? .gmt
            return bars.filter {cal.isDate($0.date,inSameDayAs:last.date)}
        }
        return bars
    }
}

struct IndexDetail: View {
    @Environment(\.windowDismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let index: MarketIndex
    @State private var period="today"
    @State private var bars: [TrendBar]=[]
    @State private var loading=false
    private let periods=["today","five","day","week","month"]
    var body: some View {
        ScrollView {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(index.name).font(.title2.bold())
                Spacer()
                CopyImageButton { IndexShareArtwork(index:index,bars:bars,period:period,dark:scheme == .dark) }
                AndroidCloseButton { dismiss() }
            }
            Text(index.value).font(.system(size:32,weight:.bold))
            Text(index.change + "%").foregroundStyle((Double(index.change) ?? 0)>=0 ? Ink.up : Ink.down)
            SegmentBar(options:periods,selection:$period,label:{["today":"全天","five":"5日","day":"日K","week":"周K","month":"月K"][$0] ?? $0})
            if bars.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius:14).fill(Ink.pill)
                    if loading { ProgressView() } else { Text("暂无该指数走势").foregroundStyle(Ink.muted) }
                }.frame(height:230)
            } else {
                Chart(bars) { b in
                    if ["day","week","month"].contains(period) {
                        RuleMark(x:.value("日期",b.date),yStart:.value("最低",b.low),yEnd:.value("最高",b.high))
                            .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                        BarMark(x:.value("日期",b.date),yStart:.value("开",min(b.open,b.close)),yEnd:.value("收",max(b.open,b.close)))
                            .foregroundStyle(b.close>=b.open ? Ink.up : Ink.down)
                    } else {
                        LineMark(x:.value("时间",b.date),y:.value("指数",b.close)).foregroundStyle(Ink.up)
                    }
                }.chartYScale(domain:.automatic(includesZero:false)).frame(height:230)
            }
            Text(IndexSeries.tencent(index.id) != nil ? "腾讯行情 · 可能延迟" : "Yahoo Finance · 可能延迟")
                .font(.caption).foregroundStyle(Ink.muted)
        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .task(id:period) {
            loading=true; bars=[]
            let result=await IndexSeries.fetch(index.id,period:period)
            if !Task.isCancelled { bars=result; loading=false }
        }
    }
}
