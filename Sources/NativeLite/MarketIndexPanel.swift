import SwiftUI
import AppKit
import QuartzCore

enum IndexPresentation {
    static let priority=["s_usINX","s_usIXIC","s_usDJI","gzN225","sh000001","sh000300","hkHSI","hkHSTECH","sz399001","sh000688","sh000905","sz399006","ukUKX","ftDAX30","gzFCHI","gzTWII","gzENSEX","gzKS11","gzS51","ftE3X","gzGSPTSE","gzFTSTI","ftFTSEMIB","gzAEX","gzIBEX","gzMXX","ftFBMKLCI","gzPSI20"]
    private static let flags:[String:String]=["s_usINX":"US","s_usIXIC":"US","s_usDJI":"US","sh000001":"CN","sh000300":"CN","sz399001":"CN","sh000688":"CN","sh000905":"CN","sz399006":"CN","hkHSI":"HK","hkHSTECH":"HK","gzTWII":"TW","gzN225":"JP","gzKS11":"KR","gzENSEX":"IN","gzFTSTI":"SG","gzPSI20":"SG","ftFBMKLCI":"MY","ukUKX":"GB","ftDAX30":"DE","gzFCHI":"FR","ftFTSEMIB":"IT","gzAEX":"NL","gzIBEX":"ES","ftE3X":"EU","gzGSPTSE":"CA","gzMXX":"MX","gzS51":"AU"]
    static func flag(_ id:String) -> String { flags[id] ?? "" }
    static func location(_ id:String) -> String {
        if id.hasPrefix("sh") { return "上海" }
        if id.hasPrefix("sz") { return "深圳" }
        let names=["US":"美国","HK":"香港","TW":"台湾","JP":"东京","KR":"韩国","IN":"印度","SG":"新加坡","MY":"马来西亚","GB":"伦敦","DE":"德国","FR":"法国","IT":"意大利","NL":"荷兰","ES":"西班牙","EU":"欧洲","CA":"加拿大","MX":"墨西哥","AU":"澳洲"]
        return names[flag(id)] ?? ""
    }
    static func group(_ i:MarketIndex) -> String {
        if i.id.hasPrefix("s_us") { return "美国" }
        if ["CN","HK","TW"].contains(flag(i.id)) { return "中国" }
        if i.id=="gzS51" { return "澳洲" }
        return ["america":"美洲","asia":"亚洲","europe":"欧洲","other":"澳洲"][i.region] ?? "其他"
    }
    static let groups=["美国","中国","美洲","亚洲","欧洲","澳洲","其他"]
    private static let formatter:NumberFormatter = {
        let f=NumberFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
        f.numberStyle = .decimal; f.usesGroupingSeparator=true; f.groupingSeparator=","; f.groupingSize=3
        f.minimumFractionDigits=2; f.maximumFractionDigits=2
        return f
    }()
    static let priorityRanks=Dictionary(uniqueKeysWithValues:priority.enumerated().map {($0.element,$0.offset)})
    static func value(_ raw:String) -> String {
        guard let n=Decimal(string:raw), n.isFinite else { return raw }
        return formatter.string(from:NSDecimalNumber(decimal:n)) ?? raw
    }
    static func change(_ raw:String) -> String {
        guard let n=Double(raw), n.isFinite else { return "—" }
        return String(format:"%+.2f%%",n)
    }
    static func status(_ status:String, fetched:Date?, now:Date) -> String {
        guard fresh(fetched,now:now) else { return "缓存行情" }
        switch status.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() {
        case "open": return "交易中"
        case "close","closed": return "已休市"
        case "break": return "午间休市"
        case "open-delayed","delayed","delay","stale": return "行情延迟"
        default: return "状态未知"
        }
    }
    static func fresh(_ fetched:Date?, now:Date) -> Bool {
        guard let fetched else { return false }
        return (0...120).contains(now.timeIntervalSince(fetched))
    }
    static func live(_ status:String, fetched:Date?, now:Date) -> Bool {
        fresh(fetched,now:now) && status.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()=="open"
    }
}

final class IndexPulseDot:NSView {
    private var pulsing=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.backgroundColor=NSColor.white.cgColor
        layer?.cornerRadius=2.15
    }
    required init?(coder:NSCoder) { fatalError() }
    func setPulsing(_ enabled:Bool) {
        guard pulsing != enabled else { return }
        pulsing=enabled
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity=0.9
        CATransaction.commit()
        if enabled {
            let pulse=CABasicAnimation(keyPath:"opacity")
            pulse.fromValue=0.43; pulse.toValue=0.89
            pulse.duration=0.9; pulse.autoreverses=true; pulse.repeatCount = .infinity
            pulse.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            layer.add(pulse,forKey:"tradingPulse")
        } else {
            layer.removeAnimation(forKey:"tradingPulse")
        }
    }
}

private struct IndexPulseSurface:NSViewRepresentable {
    let pulsing:Bool
    func makeNSView(context:Context) -> IndexPulseDot {
        let dot=IndexPulseDot(frame:.zero)
        dot.setPulsing(pulsing)
        return dot
    }
    func updateNSView(_ view:IndexPulseDot,context:Context) { view.setPulsing(pulsing) }
    static func dismantleNSView(_ view:IndexPulseDot,coordinator:()) { view.setPulsing(false) }
}

private struct IndexTradingPulse:View {
    let expires:Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var fresh=true
    var body:some View {
        let valid=fresh && expires > .now
        IndexPulseSurface(pulsing:valid && !reduceMotion && scenePhase == .active)
            .frame(width:4.3,height:4.3).opacity(valid ? 1 : 0).frame(width:8,height:8)
            .task(id:expires) {
                let remaining=expires.timeIntervalSinceNow
                fresh=remaining>0
                guard remaining>0 else { return }
                do { try await Task.sleep(for:.seconds(remaining)) } catch { return }
                if !Task.isCancelled { fresh=false }
            }
            .accessibilityHidden(true)
    }
}

private actor IndexTrendCache {
    static let shared=IndexTrendCache()
    private var cache:[String:(IndexSeriesResult,Date)]=[:]
    private var tasks:[String:Task<IndexSeriesResult,Never>]=[:]
    private var active=0
    private var waiting:[CheckedContinuation<Void,Never>]=[]
    private func acquire() async {
        if active<4 { active+=1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func release() {
        if waiting.isEmpty { active-=1 } else { waiting.removeFirst().resume() }
    }
    private func fetch(_ id:String) async -> IndexSeriesResult {
        await acquire()
        let result=await IndexSeries.fetchResult(id,period:"today")
        release()
        return result
    }
    func snapshot(_ ids:[String]) -> [String:IndexSeriesResult] {
        var result:[String:IndexSeriesResult]=[:]
        for id in ids {
            if let (series,date)=cache[id], Date().timeIntervalSince(date)<120 { result[id]=series }
        }
        return result
    }
    func series(_ id:String) async -> IndexSeriesResult {
        if let (series,date)=cache[id], Date().timeIntervalSince(date)<120 { return series }
        if let task=tasks[id] { return await task.value }
        let task=Task { await self.fetch(id) }
        tasks[id]=task
        let result=await task.value
        tasks[id]=nil; cache[id]=(result,Date())
        return result
    }
}

/// Normalize once per response so resizing does not rescan every index series.
struct IndexSparklineProjection:Equatable {
    let values:[Double]
    let previous:Double?
    init(bars:[TrendBar]=[],previous:Double?=nil) {
        let prices=bars.map(\.close).filter {$0.isFinite && $0>0}
        let reference=IndexSeries.previousClose(previous)
        let low=min(prices.min() ?? 0,reference ?? .greatestFiniteMagnitude)
        let high=max(prices.max() ?? 0,reference ?? 0)
        let span=high>low ? high-low : max(1,low*0.002)
        values=prices.map {(high-$0)/span}
        self.previous=reference.map {(high-$0)/span}
    }
}

private struct IndexSparkline:View, Equatable {
    let index:MarketIndex
    var revision:Date? = nil
    @State private var projection=IndexSparklineProjection()
    static func == (lhs:Self,rhs:Self) -> Bool {
        lhs.index.id==rhs.index.id && lhs.index.change==rhs.index.change && lhs.revision==rhs.revision
    }
    var tint:Color {
        guard let n=Double(index.change) else { return Ink.muted }
        return n>0 ? Ink.up : n<0 ? Ink.down : Ink.muted
    }
    var body:some View {
        Canvas { context,size in
            let values=projection.values
            func y(_ fraction:Double) -> CGFloat { 4+CGFloat(fraction)*max(1,size.height-8) }
            if values.count<2 {
                var guide=Path()
                guide.move(to:CGPoint(x:2,y:size.height/2)); guide.addLine(to:CGPoint(x:size.width-2,y:size.height/2))
                context.stroke(guide,with:.color(Ink.muted.opacity(0.35)),style:StrokeStyle(lineWidth:1,dash:[2.5,2.5]))
            }
            if values.count>1 {
                if let previous=projection.previous {
                    var guide=Path()
                    guide.move(to:CGPoint(x:2,y:y(previous)))
                    guide.addLine(to:CGPoint(x:size.width-2.6,y:y(previous)))
                    context.stroke(guide,with:.color(Ink.muted.opacity(0.4)),style:StrokeStyle(lineWidth:0.85,dash:[2.5,2.5]))
                }
                var line=Path(), end=CGPoint.zero
                for (i,v) in values.enumerated() {
                    end=CGPoint(x:2+CGFloat(i)/CGFloat(values.count-1)*max(1,size.width-4.6),
                        y:y(v))
                    if i==0 { line.move(to:end) } else { line.addLine(to:end) }
                }
                var area=line
                area.addLine(to:CGPoint(x:end.x,y:size.height-2)); area.addLine(to:CGPoint(x:2,y:size.height-2)); area.closeSubpath()
                context.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.17),tint.opacity(0)]),startPoint:CGPoint(x:0,y:4),endPoint:CGPoint(x:0,y:size.height-2)))
                context.stroke(line,with:.color(tint),style:StrokeStyle(lineWidth:1.35,lineCap:.round,lineJoin:.round))
                context.fill(Path(ellipseIn:CGRect(x:end.x-2,y:end.y-2,width:4,height:4)),with:.color(tint))
            }
        }
            .task(id:index.id+"|"+String(revision?.timeIntervalSince1970 ?? 0)) {
                let result=await IndexTrendCache.shared.series(index.id)
                if !Task.isCancelled { projection=IndexSparklineProjection(bars:result.bars,previous:result.previous) }
            }
            .accessibilityHidden(true)
    }
}

struct IndexFlag:View {
    let code:String
    var width:CGFloat=24
    var body:some View {
        Canvas { context,size in
            var c=context
            c.scaleBy(x:size.width/24,y:size.height/16)
            func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:Color) {
                c.fill(Path(CGRect(x:x,y:y,width:w,height:h)),with:.color(color))
            }
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Color) {
                c.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(color))
            }
            let red=Color(red:0.86,green:0.17,blue:0.12), blue=Color(red:0.12,green:0.25,blue:0.61)
            switch code {
            case "CN","HK":
                rect(0,0,24,16,red)
                if code=="CN" {
                    circle(5.3,4.8,2.5,.yellow)
                    for (x,y) in [(9.0,2.8),(11,5),(10.5,8),(8.5,9)] { circle(x,y,0.7,.yellow) }
                } else {
                    for i in 0..<5 {
                        let a=Double(i)*Double.pi*2/5-Double.pi/2
                        circle(12+CGFloat(cos(a))*2.9,8+CGFloat(sin(a))*2.9,1.5,.white)
                    }
                    circle(12,8,1,red)
                }
            case "TW":
                rect(0,0,24,16,red); rect(0,0,12,8,blue); circle(6,4,2,.white)
            case "US":
                rect(0,0,24,16,.white)
                for i in 0..<7 { rect(0,CGFloat(i)*32/13,24,16/13,red) }
                rect(0,0,10.5,16*7/13,blue)
                for x in 0..<4 { for y in 0..<3 { circle(1.4+CGFloat(x)*2.5,1.4+CGFloat(y)*2.7,0.55,.white) } }
            case "JP": rect(0,0,24,16,.white); circle(12,8,4,red)
            case "KR":
                rect(0,0,24,16,.white); circle(12,8,4,blue)
                var half=Path(); half.move(to:CGPoint(x:8,y:8))
                half.addArc(center:CGPoint(x:12,y:8),radius:4,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
                half.closeSubpath(); c.fill(half,with:.color(red))
                for (x,y) in [(4.0,3.0),(18,3),(4,12),(18,12)] { rect(x,y,2,0.8,.black) }
            case "IN":
                rect(0,0,24,16,Color(red:0.8,green:0.44,blue:0.14)); rect(0,16/3,24,16/3,.white)
                rect(0,32/3,24,16/3,.green); circle(12,8,1.8,blue)
            case "SG":
                rect(0,0,24,8,red); rect(0,8,24,8,.white); circle(5.5,4,2.5,.white); circle(7,4,2.2,red)
            case "MY":
                rect(0,0,24,16,.white)
                for i in 0..<7 { rect(0,CGFloat(i)*16/7,24,8/7,red) }
                rect(0,0,12,9,blue); circle(5,4.5,2.5,.yellow); circle(6,4.5,2.2,blue)
            case "GB":
                rect(0,0,24,16,blue)
                for flip in [false,true] {
                    var p=Path(); p.move(to:CGPoint(x:0,y:flip ? 16 : 0)); p.addLine(to:CGPoint(x:24,y:flip ? 0 : 16))
                    c.stroke(p,with:.color(.white),lineWidth:3.8); c.stroke(p,with:.color(red),lineWidth:1.5)
                }
                rect(9,0,6,16,.white); rect(0,5,24,6,.white)
                rect(10.4,0,3.2,16,red); rect(0,6.4,24,3.2,red)
            case "DE":
                rect(0,0,24,16,.black); rect(0,16/3,24,16/3,red); rect(0,32/3,24,16/3,.yellow)
            case "FR","IT","MX":
                let first=code=="FR" ? blue : Color.green
                rect(0,0,8,16,first); rect(8,0,8,16,.white); rect(16,0,8,16,red)
                if code=="MX" { circle(12,8,1.6,.brown) }
            case "NL":
                rect(0,0,24,16,red); rect(0,16/3,24,16/3,.white); rect(0,32/3,24,16/3,blue)
            case "ES":
                rect(0,0,24,16,red); rect(0,4,24,8,.yellow)
            case "EU":
                rect(0,0,24,16,blue)
                for i in 0..<12 {
                    let a=Double(i)*Double.pi/6
                    circle(12+CGFloat(cos(a))*5,8+CGFloat(sin(a))*5,0.7,.yellow)
                }
            case "CA":
                rect(0,0,24,16,red); rect(6,0,12,16,.white); circle(12,8,2.5,red)
            case "AU":
                rect(0,0,24,16,blue); rect(4,0,2,8,.white); rect(0,3,11,2,.white)
                rect(4.5,0,1,8,red); rect(0,3.5,11,1,red)
                for (x,y) in [(18.0,4.0),(20,8),(17,12),(6,12)] { circle(x,y,0.9,.white) }
            default: rect(0,0,24,16,.gray)
            }
        }.frame(width:width,height:width*2/3).clipShape(RoundedRectangle(cornerRadius:2))
            .accessibilityHidden(true)
    }
}

enum MarketIndexRows {
    static func starts(count:Int,wide:Bool) -> [Int] {
        Array(stride(from:0,to:max(0,count),by:wide ? 2 : 1))
    }
}

struct MarketIndexPanel:View, Equatable {
    let items:[MarketIndex]
    let grouped:Bool
    let wide:Bool
    let fetched:Date?
    var freshnessMinute=0
    var byPerformance=false
    var scope="全部"
    var liveOnly=false
    var allIndices:[MarketIndex]?=nil
    let open:(MarketIndex)->Void
    @Environment(\.colorScheme) private var scheme
    @AppStorage("indexCompact") private var compact=true
    @AppStorage("favoriteIndices") private var favorites=""
    // Ignore the action closure. Parent quote updates unrelated to indices
    // should not rebuild every index row and sparkline.
    static func == (lhs:Self,rhs:Self) -> Bool {
        func same(_ a:[MarketIndex],_ b:[MarketIndex]) -> Bool {
            a.count==b.count && zip(a,b).allSatisfy { x,y in
                x.id==y.id && x.name==y.name && x.region==y.region && x.value==y.value &&
                x.change==y.change && x.status==y.status && x.location==y.location && x.fetchedAt==y.fetchedAt
            }
        }
        return lhs.grouped==rhs.grouped && lhs.wide==rhs.wide &&
            lhs.fetched==rhs.fetched && lhs.freshnessMinute==rhs.freshnessMinute &&
            lhs.byPerformance==rhs.byPerformance && lhs.scope==rhs.scope &&
            lhs.liveOnly==rhs.liveOnly && same(lhs.items,rhs.items) &&
            (lhs.allIndices == nil)==(rhs.allIndices == nil) && same(lhs.allIndices ?? [],rhs.allIndices ?? [])
    }
    private var saved:Set<String> { WeatherPreferences.excluded(favorites) }
    private func toggle(_ id:String) {
        var ids=saved
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        favorites=ids.sorted().joined(separator:"|")
    }
    private func orderedItems(saved:Set<String>) -> [MarketIndex] {
        items.sorted { a,b in
            if byPerformance {
                let x=Double(a.change) ?? -.infinity, y=Double(b.change) ?? -.infinity
                return x == y ? a.name < b.name : x > y
            }
            if saved.contains(a.id) != saved.contains(b.id) { return saved.contains(a.id) }
            let x=IndexPresentation.priorityRanks[a.id] ?? Int.max
            let y=IndexPresentation.priorityRanks[b.id] ?? Int.max
            return x==y ? a.name<b.name : x<y
        }
    }
    private func sections(_ ordered:[MarketIndex]) -> [(String,[MarketIndex])] {
        if !grouped { return [("",ordered)] }
        return IndexPresentation.groups.compactMap { group in
            let rows=ordered.filter { IndexPresentation.group($0)==group }
            return rows.isEmpty ? nil : (group,rows)
        }
    }
    var body:some View {
        let saved=self.saved
        let ordered=orderedItems(saved:saved)
        let sections=self.sections(ordered)
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:7) {
                Image(systemName:"chart.line.uptrend.xyaxis").font(.system(size:15,weight:.bold))
                    .foregroundStyle(Ink.background).frame(width:22,height:22)
                    .background(Ink.text,in:RoundedRectangle(cornerRadius:7))
                watchlistTitle("MarketIndex Watchlist").font(.system(size:15,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
                if !items.isEmpty {
                    ViewModeToggle(compact:$compact)
                    MarketIndicesShareButton(items:ordered,dark:scheme == .dark,fetched:fetched,favorites:saved,
                                            scope:scope,liveOnly:liveOnly,allIndices:allIndices)
                }
            }
            if items.isEmpty { Text("暂无指数数据").foregroundStyle(Ink.muted).padding(12) }
            ForEach(sections,id:\.0) { title,rows in
                section(title,rows:rows,saved:saved)
            }
            if let fetched {
                Text("腾讯指数 · "+fetched.formatted(date:.abbreviated,time:.shortened)+" · 部分海外指数走势来自 Yahoo Finance")
                    .font(.system(size:10)).foregroundStyle(Ink.muted)
            }
        }.foregroundStyle(Ink.text).padding(16).frame(maxWidth:.infinity,alignment:.leading).surface()
    }
    private var paired:Bool { wide }
    private func section(_ title:String,rows:[MarketIndex],saved:Set<String>) -> some View {
        VStack(alignment:.leading,spacing:0) {
            if !title.isEmpty {
                HStack {
                    Text(title).font(.system(size:14,weight:.bold)); Spacer()
                    Text("\(rows.count) 个指数").font(.system(size:11)).foregroundStyle(Ink.muted)
                        .padding(.horizontal,7).padding(.vertical,3).background(Ink.pill,in:RoundedRectangle(cornerRadius:7))
                }.padding(.horizontal,14).padding(.top,11).padding(.bottom,5)
            }
            if compact {
                if paired {
                    HStack(spacing:0) { header; header }
                } else { header }
                Divider()
                if paired {
                    ForEach(MarketIndexRows.starts(count:rows.count,wide:true),id:\.self) { n in
                        HStack(spacing:0) {
                            row(rows[n],saved:saved)
                            if n+1<rows.count { Divider().frame(height:42); row(rows[n+1],saved:saved) }
                            else { Color.clear.frame(maxWidth:.infinity) }
                        }
                        if n+2<rows.count { Divider().padding(.horizontal,14) }
                    }
                } else {
                    ForEach(rows) { i in
                        row(i,saved:saved)
                        if i.id != rows.last?.id { Divider().padding(.leading,52).padding(.trailing,14) }
                    }
                }
            } else {
                if paired {
                    LazyVStack(spacing:10) {
                        ForEach(MarketIndexRows.starts(count:rows.count,wide:true),id:\.self) { n in
                            EqualHeightColumns(spacing:10) {
                                card(rows[n],saved:saved)
                                if n+1<rows.count { card(rows[n+1],saved:saved) } else { Color.clear }
                            }
                        }
                    }.padding(10)
                } else {
                    VStack(spacing:10) { ForEach(rows) { card($0,saved:saved) } }.padding(10)
                }
            }
        }.background(Ink.cardLow,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
    }
    private var header:some View {
        HStack(spacing:4) {
            CompactTrendColumns {
                Text("指数名称").frame(maxWidth:.infinity,alignment:.leading)
                Text("分时走势").frame(maxWidth:.infinity)
                Text("点位 / 涨跌").frame(maxWidth:.infinity,alignment:.trailing)
            }
            Color.clear.frame(width:24,height:1)
        }.font(.system(size:10)).foregroundStyle(Ink.muted).padding(.leading,12).padding(.trailing,3).padding(.vertical,8)
            .frame(maxWidth:.infinity)
    }
    private func tint(_ i:MarketIndex) -> Color {
        guard let n=Double(i.change) else { return Ink.muted }
        return n>0 ? Ink.up : n<0 ? Ink.down : Ink.muted
    }
    private func star(_ i:MarketIndex,saved:Set<String>) -> some View {
        Button { toggle(i.id) } label: {
            Image(systemName:saved.contains(i.id) ? "star.fill" : "star")
                .foregroundStyle(saved.contains(i.id) ? Color.orange : Ink.muted)
                .frame(width:24,height:38)
        }.buttonStyle(.plain).help(saved.contains(i.id) ? "取消置顶" : "置顶指数")
    }
    private func identity(_ i:MarketIndex,expanded:Bool=false) -> some View {
        let stamp=i.fetchedAt ?? fetched
        let now=Date()
        let location=i.location?.isEmpty == false ? i.location! : IndexPresentation.location(i.id)
        let status=IndexPresentation.status(i.status,fetched:stamp,now:now)
        return HStack(spacing:10) {
            IndexFlag(code:IndexPresentation.flag(i.id),width:expanded ? 28 : 24)
            VStack(alignment:.leading,spacing:expanded ? 2 : 3) {
                Text(i.name).font(.system(size:expanded ? 15 : 14.5,weight:.semibold)).lineLimit(1).truncationMode(.tail)
                HStack(spacing:5) {
                    if let stamp, IndexPresentation.live(i.status,fetched:stamp,now:now) {
                        IndexTradingPulse(expires:stamp.addingTimeInterval(120))
                    }
                    Text([location,status].filter {!$0.isEmpty}.joined(separator:" · "))
                        .font(.system(size:11)).foregroundStyle(Ink.muted).lineLimit(1)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func row(_ i:MarketIndex,saved:Set<String>) -> some View {
        HStack(spacing:4) {
            CompactTrendColumns {
                identity(i)
                IndexSparkline(index:i,revision:fetched).equatable().frame(height:36)
                VStack(alignment:.trailing,spacing:3) {
                    Text(IndexPresentation.value(i.value)).font(.system(size:14,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                    Text(IndexPresentation.change(i.change)).font(.system(size:10,weight:.semibold))
                        .foregroundStyle(tint(i)).padding(.horizontal,5).padding(.vertical,2)
                        .background(tint(i).opacity(0.12),in:RoundedRectangle(cornerRadius:6))
                }.frame(maxWidth:.infinity,alignment:.trailing)
            }.contentShape(Rectangle()).onTapGesture { open(i) }
            star(i,saved:saved)
        }.padding(.leading,12).padding(.trailing,3).padding(.vertical,8).frame(maxWidth:.infinity,minHeight:62)
    }
    private func card(_ i:MarketIndex,saved:Set<String>) -> some View {
        VStack(alignment:.leading,spacing:0) {
            HStack { identity(i,expanded:true); star(i,saved:saved) }
            HStack(alignment:.bottom) {
                VStack(alignment:.leading,spacing:4) {
                    Text("最新点位").font(.caption).foregroundStyle(Ink.muted)
                    Text(IndexPresentation.value(i.value)).font(.system(size:paired ? 19 : 21,weight:.bold)).lineLimit(1).minimumScaleFactor(0.6)
                }.frame(maxWidth:.infinity,alignment:.leading)
                VStack(alignment:.trailing,spacing:4) {
                    Text("涨跌幅").font(.caption).foregroundStyle(Ink.muted)
                    Text(IndexPresentation.change(i.change)).font(.system(size:paired ? 15 : 17,weight:.bold)).foregroundStyle(tint(i))
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.horizontal,paired ? 8 : 10).padding(.vertical,3)
                        .background(tint(i).opacity(0.12),in:RoundedRectangle(cornerRadius:9))
                }.frame(maxWidth:.infinity,alignment:.trailing)
            }.padding(.top,paired ? 11 : 13)
            Text("分时走势").font(.system(size:10.5)).foregroundStyle(Ink.muted).padding(.top,10)
            IndexSparkline(index:i,revision:fetched).equatable().frame(height:52).padding(.top,3)
        }.padding(.horizontal,paired ? 13 : 15).padding(.vertical,paired ? 13 : 14)
            .frame(maxWidth:.infinity,maxHeight:paired ? .infinity : nil,alignment:.topLeading)
            .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
            .contentShape(Rectangle()).onTapGesture { open(i) }
    }
}

private struct MarketIndicesShareButton:View {
    let items:[MarketIndex]
    let dark:Bool
    let fetched:Date?
    let favorites:Set<String>
    let scope:String
    let liveOnly:Bool
    let allIndices:[MarketIndex]?
    @State private var feedback:String?
    @State private var reset:Task<Void,Never>?
    var body:some View {
        Button {
            Task { @MainActor in
                let series=await IndexTrendCache.shared.snapshot(items.map(\.id))
                let artwork=MarketIndicesArtwork(items:items,dark:dark,fetched:fetched,favorites:favorites,
                                                bars:series.mapValues(\.bars),previous:series.compactMapValues(\.previous),
                                                scope:scope,liveOnly:liveOnly,allIndices:allIndices)
                let ok=copyArtwork(artwork,scale:artwork.exportScale)
                feedback=ok ? "已复制 · ⌘V" : "复制失败"
                reset?.cancel()
                reset=Task { try? await Task.sleep(for:.seconds(2)); if !Task.isCancelled { feedback=nil } }
            }
        } label: {
            ShareGlyph().frame(width:30,height:30).controlSurface(radius:10,pill:true)
        }.buttonStyle(.plain).help("复制分享图").accessibilityLabel("复制分享图")
            .inlineShareFeedback($feedback)
    }
}
