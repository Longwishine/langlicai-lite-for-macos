import SwiftUI
import Charts

enum HoldingQuoteSelection {
    /// Captures the same per-row session prices shown in the holdings list.
    @MainActor static func quotes(_ positions:[Position],store:PortfolioStore,now:Date=Date()) -> [String:Quote] {
        var quotes:[String:Quote]=[:]
        for p in positions {
            quotes[p.symbol]=store.rowDisplayQuote(p.symbol,regularOnly:store.isRowRegular(p.symbol),now:now)
        }
        return quotes
    }
}

struct HoldingMetrics: Identifiable {
    let position: Position
    let name: String
    let market: Decimal?
    let pnl: Decimal?
    let nativePnl: Decimal?
    let gainBase: Decimal
    var weight: Decimal?
    var id: String { position.id }
}

struct HoldingsSnapshot {
    let rows: [HoldingMetrics]

    init(state: LedgerState, quotes: [String: Quote], fx: FX?, currency: Currency) {
        func convert(_ value: Decimal, _ from: Currency) -> Decimal? {
            if value == 0 || from == currency { return value }
            return fx?.safeConvert(value,from:from,to:currency)
        }
        var items = state.holdings.map { p -> HoldingMetrics in
            let quote = quotes[p.symbol]
            let value = quote.map { p.shares * $0.price }
            let pnl = value.map { $0 - p.cost }
            return HoldingMetrics(position: p, name: SecuritySearch.resolvedName(p.symbol,position:p.name,quote:quote?.name),
                                  market: value.flatMap { convert($0, p.currency) },
                                  pnl: pnl.flatMap { convert($0, p.currency) }, nativePnl: pnl, gainBase: p.cost)
        }
        items.sort {
            if $0.market == $1.market {
                return $0.position.symbol == $1.position.symbol ? $0.id < $1.id : $0.position.symbol < $1.position.symbol
            }
            guard let a = $0.market else { return false }
            guard let b = $1.market else { return true }
            return a > b
        }
        let cash = state.cash.map { convert($0.value, $0.key) }
        if items.allSatisfy({ $0.market != nil }) && cash.allSatisfy({ $0 != nil }) {
            let cashTotal = cash.compactMap { $0 }.reduce(Decimal.zero, +)
            let allocation = items.compactMap(\.market).reduce(max(Decimal.zero, cashTotal)) { $0 + max(0, $1) }
            if allocation > 0 {
                for i in items.indices { items[i].weight = items[i].market.map { max(0, $0) / allocation } }
            }
        }
        rows = items
    }
}

struct AllocationSlice: Identifiable {
    var id: String
    var name: String
    var value: Decimal
}
struct AllocationCard: View {
    @EnvironmentObject var store: PortfolioStore
    let open:([AllocationSlice])->Void
    var fillHeight=false
    private let colors:[Color] = [(140,184,246),(173,149,231),(90,188,178),(241,187,120),(216,147,178),(142,151,162)]
        .map { Color(red:Double($0.0)/255,green:Double($0.1)/255,blue:Double($0.2)/255) }
    var slices: [AllocationSlice] {
        let d = store.data, target = store.currency
        func converted(_ n: Decimal,_ c: Currency) -> Decimal? {
            c == target || n == 0 ? n : d.fx?.safeConvert(n,from:c,to:target)
        }
        var result: [AllocationSlice] = []
        for p in store.state.holdings {
            guard let q = store.valuationQuotes[p.symbol], let value = converted(p.shares*q.price,p.currency) else { return [] }
            result.append(AllocationSlice(id:p.id,name:p.name,value:value))
        }
        result.sort { $0.value > $1.value }
        var cash: Decimal = 0
        for (c,v) in store.state.cash { guard let x = converted(v,c) else { return [] }; cash += x }
        if cash > 0 { result.append(AllocationSlice(id:"cash",name:"可用现金",value:cash)) }
        return result.filter {$0.value > 0}
    }
    var shown: [AllocationSlice] {
        let all=slices, holdings=all.filter {$0.id != "cash"}
        var result=Array(holdings.prefix(4))
        let rest=holdings.dropFirst(4).reduce(Decimal.zero) {$0+$1.value}
        if rest>0 { result.append(AllocationSlice(id:"other",name:"其他持仓",value:rest)) }
        if let cash=all.first(where:{$0.id=="cash"}) { result.append(cash) }
        return result
    }
    var body: some View {
        let all = slices, visible = shown
        let total = all.reduce(Decimal.zero) {$0+$1.value}
        let cash = store.valuation.cash
        VStack(alignment:.leading,spacing:12) {
            Text("资产分布").font(NativeTypography.heading(15))
                .frame(height:19,alignment:.leading).padding(.leading,-1).offset(y:-3)
            if total > 0 {
                HStack(spacing:14) {
                    ZStack {
                        Chart(Array(visible.enumerated()),id:\.element.id) { index,item in
                            SectorMark(angle:.value("市值",NSDecimalNumber(decimal:item.value).doubleValue),innerRadius:.ratio(0.65),angularInset:0.8)
                                .foregroundStyle(colors[index % colors.count])
                        }.chartLegend(.hidden)
                        let market = store.valuation.market
                        let basis = cash < 0 ? store.valuation.total ?? total : total
                        Text("仓位\n" + percent(market,basis)).font(.system(size:12,weight:.bold)).multilineTextAlignment(.center)
                    }.frame(width:108,height:108)
                    VStack(spacing:0) {
                        ForEach(Array(visible.enumerated()),id:\.element.id) { i,item in
                            HStack(spacing:6.5) {
                                RoundedRectangle(cornerRadius:2).fill(colors[i % colors.count]).frame(width:8,height:8)
                                Text(item.name).lineLimit(1)
                                    .foregroundStyle(Ink.adaptive(0xc8c8c8,0x373c44))
                                Spacer(minLength:2)
                                Text(percent(item.value,total)).font(.custom("HelveticaNeue-Bold",size:11.25))
                            }.font(.system(size:11.25)).foregroundStyle(Ink.text).frame(minHeight:22)
                                .padding(.trailing,-1).offset(y:-0.5)
                        }
                    }
                }
                if cash < 0 { Text("已使用融资  " + money(-cash,store.currency)).font(.caption).foregroundStyle(Ink.muted) }
            } else {
                let missing = !store.state.holdings.isEmpty || store.state.cash.values.contains {$0 != 0}
                Text(missing ? "行情或汇率待更新" : "暂无资产").font(.system(size:13)).foregroundStyle(Ink.muted)
                    .frame(maxWidth:.infinity,minHeight:missing ? (store.state.holdings.count>=5 ? 138 : 118) : 0)
                    .padding(.top,missing ? 12 : 16)
            }
        }.padding(.horizontal,16).padding(.top,19).padding(.bottom,15)
            .frame(maxWidth:.infinity,maxHeight:fillHeight ? .infinity : nil,alignment:.topLeading).surface()
            .contentShape(Rectangle()).onTapGesture { if !all.isEmpty { open(all) } }
    }
}
struct AllocationDetailPanel:View {
    let slices:[AllocationSlice]
    let maxHeight:CGFloat
    let close:()->Void
    var body:some View {
        let total=slices.reduce(Decimal.zero) {$0+$1.value}
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.55)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,15)
            Text("资产分布").font(NativeTypography.heading(18.75)).padding(.bottom,11.25)
            ScrollView {
                VStack(spacing:0) {
                    ForEach(slices) { item in
                        HStack {
                            Text(item.name).lineLimit(1)
                            Spacer()
                            Text(percent(item.value,total)).bold()
                        }.font(.system(size:13.125)).padding(.vertical,7.5)
                    }
                }
            }.scrollIndicators(.hidden).frame(height:min(maxHeight,CGFloat(slices.count)*33))
            Button(action:close) {
                Text("关闭").font(.system(size:14.1,weight:.bold))
                    .frame(maxWidth:.infinity,minHeight:46.875).controlSurface(radius:15,pill:true)
            }.buttonStyle(.plain).padding(.top,11.25)
        }.padding(.horizontal,18.75).padding(.top,11.25).padding(.bottom,16.875)
    }
}

struct WeatherScore {
    var temperature: Int
    var count: Int
    var average: Double
    var title: String {
        switch temperature {
        case ...3: return "暴雨"
        case ...9: return "雷雨"
        case ...14: return "阵雨"
        case ...20: return "阴"
        case ...23: return "多云"
        case ...27: return "晴间多云"
        case ...31: return "晴朗"
        case ...35: return "烈日"
        default: return "热浪"
        }
    }
    var icon: String { temperature <= 9 ? "cloud.bolt.rain.fill" : temperature <= 14 ? "cloud.rain.fill" : temperature <= 23 ? "cloud.fill" : temperature <= 27 ? "cloud.sun.fill" : "sun.max.fill" }
    static func calculate(_ values: [(Double,Double)], holdings: Bool) -> WeatherScore? {
        let valid = values.filter {$0.0.isFinite && $0.1.isFinite && $0.1 > 0}
        guard let maxWeight = valid.map(\.1).max(), maxWeight > 0 else { return nil }
        let total = valid.reduce(0.0) {$0+$1.1/maxWeight}
        let avg = valid.reduce(0.0) {$0+$1.0*$1.1/maxWeight}/total
        let variance = valid.reduce(0.0) { $0+pow($1.0-avg,2)*$1.1/maxWeight }/total
        let worst = valid.map(\.0).min() ?? 0
        let ratio = Double(valid.filter {$0.0 >= 0}.count)/Double(valid.count)
        let raw = 22 + avg*(holdings ? 4.5 : 4) + (ratio-0.5)*(holdings ? 7 : 5)
            - min(holdings ? 10 : 8,max(0,-worst)*(holdings ? 0.75 : 0.70))
            - min(holdings ? 4 : 3,sqrt(max(0,variance))*0.5)
            - (holdings ? max(0,1/total-0.4)*5 : 0)
        return WeatherScore(temperature:Int(max(holdings ? -8 : -6,min(holdings ? 42 : 39,raw.rounded()))),count:valid.count,average:avg)
    }
}
enum HoldingsWeatherSamples {
    static func calculate(positions:[Position],regular:[String:Quote],extended:[String:ExtendedMark],
                          weekend:[String:WeekendQuote],archive:[String:[String:ExtendedMark]],
                          fx:FX?,advanced:Bool,now:Date) -> [(Double,Double)] {
        let phase=ExchangeCalendar.phase(now)
        let markClock=ExtendedMark.Clock(now:now)
        let weekendContext=advanced ? WeekendMarket.context(now:now) : nil
        return positions.compactMap { p in
            let cal=ExchangeCalendar.calendar(p.currency)
            let today=cal.startOfDay(for:now)
            guard ExchangeCalendar.supported(today,p.currency) else { return nil }
            let mark=advanced ? extended[p.symbol].flatMap { m -> ExtendedMark? in
                guard [.pre,.post,.night].contains(phase), !m.snapshot, m.isCurrent(clock:markClock) else { return nil }
                return m
            } : nil
            guard let q=mark?.quote ?? regular[p.symbol],
                  q.sourceTime.timeIntervalSince1970>0, q.sourceTime<=now.addingTimeInterval(120), q.price>0 else { return nil }
            if advanced && p.currency == .usd && [.pre,.post,.night].contains(phase) && mark==nil { return nil }
            if mark==nil {
                let expected:Date?
                if ExchangeCalendar.tradingDay(today,p.currency) &&
                    now>=ExchangeCalendar.at(today,minute:570,currency:p.currency) {
                    expected=today
                } else { expected=ExchangeCalendar.latestClosed(now,p.currency) }
                guard let expected, cal.isDate(q.sourceTime,inSameDayAs:expected) else { return nil }
            }
            let weekendQuote:Quote? = p.currency == .usd ? weekendContext.flatMap { context in regular[p.symbol].flatMap {
                WeekendMarket.valuationQuote(regular:$0,live:weekend[p.symbol],archive:archive[p.symbol] ?? [:],now:now,context:context)
            }
            } : nil
            let price=weekendQuote?.price ?? q.price
            let base=weekendQuote?.previousClose ?? q.previousClose
            guard let base, base>0 else { return nil }
            let weight=p.shares*q.price
            let usd=p.currency == .usd ? weight : fx?.safeConvert(weight,from:p.currency,to:.usd)
            guard let usd, usd>0 else { return nil }
            return (NSDecimalNumber(decimal:(price-base)/base*100).doubleValue,NSDecimalNumber(decimal:usd).doubleValue)
        }
    }
}
/// The same valid samples used to score the weather, summarized for its presentation.
struct WeatherDistribution {
    let count:Int
    let positive:Int
    let worst:Double
    let dispersion:Double
    let largestWeight:Double
    var negative:Int { count-positive }

    init?(_ samples:[(Double,Double)]) {
        let valid=samples.filter {$0.0.isFinite && $0.1.isFinite && $0.1>0}
        guard let maxWeight=valid.map(\.1).max() else { return nil }
        let total=valid.reduce(0.0) {$0+$1.1/maxWeight}
        let average=valid.reduce(0.0) {$0+$1.0*($1.1/maxWeight)}/total
        count=valid.count
        positive=valid.filter {$0.0>=0}.count
        worst=valid.map(\.0).min() ?? 0
        dispersion=sqrt(valid.reduce(0.0) {$0+pow($1.0-average,2)*($1.1/maxWeight)}/total)
        largestWeight=1/total
    }
}
struct HoldingsWeather: View {
    @EnvironmentObject var store: PortfolioStore
    var wide=false
    var fillHeight=false
    var now:Date?=nil
    @State private var detail = false
    var body: some View {
        let positions = store.state.holdings
        let samples=HoldingsWeatherSamples.calculate(positions:positions,regular:store.data.quotes,
            extended:store.preview ? [:] : store.extendedQuotes,weekend:store.weekendQuotes,
            archive:store.data.extendedArchive ?? [:],fx:store.data.fx,advanced:store.advanced,now:now ?? Date())
        let score = WeatherScore.calculate(samples,holdings:true)
        let distribution = WeatherDistribution(samples)
        VStack(alignment:.leading,spacing:8.5) {
            HStack {
                Text("持仓天气").font(.system(size:13.5,weight:.bold)).foregroundStyle(Ink.muted); Spacer()
                Button("查看规则 ›") { detail = true }.font(.caption).buttonStyle(.plain).foregroundStyle(Ink.muted)
            }
            HStack(spacing:12) {
                if score != nil || wide { WeatherGlyph(temperature:score?.temperature).frame(width:50.6,height:50.6) }
                Text(score.map {"\($0.temperature)°"} ?? (wide ? "--°" : "—"))
                    .font(.system(size:28.1,weight:.bold)).foregroundStyle(score == nil ? Ink.muted : Ink.text)
                VStack(alignment:.leading,spacing:2.8) {
                    Text(score?.title ?? "暂无数据").font(.system(size:15,weight:.bold))
                    Text(score.map {"\($0.count)/\(positions.count) 个有效样本"} ??
                         (wide ? "0/\(positions.count) 个有效样本" : "暂无有效行情"))
                        .font(.system(size:10.3)).foregroundStyle(Ink.muted)
                }
                Spacer()
                if let score {
                    Text(String(format:"%+.2f%%",score.average)).font(.system(size:13,weight:.bold))
                        .foregroundStyle(score.average > 0 ? Ink.up : score.average < 0 ? Ink.down : Ink.text)
                }
            }
            if wide || distribution != nil {
                if wide { Spacer(minLength:0) }
                if let distribution {
                    WeatherBreadthBar(distribution:distribution)
                } else {
                    VStack(spacing:5) {
                        HStack {
                            Text("上涨或持平  —")
                            Spacer()
                            Text("下跌  —")
                        }.font(.system(size:10.5,weight:.semibold)).foregroundStyle(Ink.muted)
                        Capsule().fill(Ink.stroke).frame(height:5)
                    }
                }
                HStack(alignment:.top,spacing:8) {
                    weatherMetric("最弱样本",distribution.map {String(format:"%+.2f%%",$0.worst)} ?? "—",
                                  color:distribution.map {$0.worst == 0 ? Ink.muted : ($0.worst > 0 ? Ink.up : Ink.down)} ?? Ink.muted)
                    weatherMetric("走势分化",distribution.map {String(format:"%.2f",$0.dispersion)} ?? "—",color:Ink.text)
                    weatherMetric("最大单一仓位",distribution.map {String(format:"%.1f%%",$0.largestWeight*100)} ?? "—",color:Ink.text)
                }
            }
        }.padding(.horizontal,15).padding(.top,14.125).padding(.bottom,19.125)
            .frame(maxWidth:.infinity,minHeight:wide ? 150 : nil,maxHeight:fillHeight ? .infinity : nil,
                   alignment:.topLeading).surface()
            .windowSheet(isPresented:$detail,width:460,height:580) { WeatherDetail(title:"持仓天气",samples:samples,holdings:true) }
            .contentShape(Rectangle()).onTapGesture { detail=true }
    }
    private func weatherMetric(_ title:String,_ value:String,color:Color) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(title).font(.system(size:10.5)).foregroundStyle(Ink.muted).lineLimit(1)
            Text(value).font(.system(size:14,weight:.bold)).foregroundStyle(color).lineLimit(1)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct WeatherBreadthBar:View {
    let distribution:WeatherDistribution
    var body:some View {
        VStack(spacing:5) {
            HStack {
                Text("上涨或持平  \(distribution.positive)").foregroundStyle(Ink.up)
                Spacer()
                Text("下跌  \(distribution.negative)")
                    .foregroundStyle(distribution.negative > 0 ? Ink.down : Ink.muted)
            }.font(.system(size:10.5,weight:.semibold))
            GeometryReader { geometry in
                let gap:CGFloat = distribution.positive > 0 && distribution.negative > 0 ? 3 : 0
                let available=max(0,geometry.size.width-gap)
                HStack(spacing:gap) {
                    if distribution.positive > 0 {
                        Capsule().fill(Ink.up).frame(width:available*CGFloat(distribution.positive)/CGFloat(distribution.count))
                    }
                    if distribution.negative > 0 {
                        Capsule().fill(Ink.down).frame(width:available*CGFloat(distribution.negative)/CGFloat(distribution.count))
                    }
                }
            }.frame(height:5)
        }
    }
}

/// Limits compact-list requests without delaying portfolio or detail charts.
actor MinuteRequestLimiter {
    private let limit:Int
    private var active=0
    private var waiting:[CheckedContinuation<Void,Never>]=[]
    init(limit:Int) { self.limit=max(1,limit) }
    private func acquire() async {
        if active<limit { active+=1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func release() {
        if !waiting.isEmpty { waiting.removeFirst().resume() }
        else { active-=1 }
    }
    func run<T:Sendable>(_ operation:@Sendable () async -> T) async -> T {
        await acquire()
        defer { release() }
        return await operation()
    }
}

/// Compact rows share in-flight requests with each other and the history cache.
actor MinuteCache {
    static let shared=MinuteCache()
    private let limiter=MinuteRequestLimiter(limit:6)
    private var running:[String:Task<[TrendBar],Never>]=[:]
    func bars(_ symbol:String) async -> [TrendBar] {
        if let task=running[symbol] { return await task.value }
        let limiter=self.limiter
        let task=Task {
            await limiter.run { await PortfolioHistory.minutes(symbol,five:false) }
        }
        running[symbol]=task
        let result=await task.value
        running[symbol]=nil
        return result
    }
}

/// Shared column allocation for compact quote lists and their headers.
struct CompactTrendColumns: Layout {
    static let nameLimit:CGFloat=200
    static func widths(_ width:CGFloat) -> (name:CGFloat,trend:CGFloat,quote:CGFloat) {
        let width=max(0,width), gap=min(8,width/4)
        let available=max(0,width-2*gap)
        // Android uses weights 1.38, 0.92 and 0.95. Cap the name
        // column so long names truncate and the trend can use the remainder.
        let quote=available*0.95/3.25
        let name=min(nameLimit,available*1.38/3.25)
        return (name,max(0,available-name-quote),quote)
    }
    private func gap(_ width:CGFloat) -> CGFloat { min(8,max(0,width)/4) }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width=proposal.width.flatMap {$0.isFinite ? max(0,$0) : nil} ?? 320
        let w=Self.widths(width)
        let widths=[w.name,w.trend,w.quote]
        let height=subviews.enumerated().map { index,view in
            view.sizeThatFits(ProposedViewSize(width:widths[min(index,2)],height:nil)).height
        }.max() ?? 0
        return CGSize(width:width,height:height)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let w=Self.widths(bounds.width), widths=[w.name,w.trend,w.quote]
        var x=bounds.minX
        for (index,view) in subviews.enumerated() where index<3 {
            view.place(at:CGPoint(x:x,y:bounds.midY),anchor:.leading,
                       proposal:ProposedViewSize(width:widths[index],height:bounds.height))
            x+=widths[index]+gap(bounds.width)
        }
    }
}

struct MiniTrend: View {
    let symbol: String
    let preview: Bool
    var reference:Double? = nil
    var revision:Date? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var projection=CompactIntradayProjection(bars:[],currency:.usd)
    private var baseline:Double? {
        projection.previousClose(reference,quoteDate:revision,currency:currencyForSymbol(symbol))
    }
    private var color:Color {
        let first=baseline ?? projection.points.first?.price ?? 0
        let last=projection.points.last?.price ?? first
        return Ink.movement(Decimal(last-first))
    }
    private func draw(in context:inout GraphicsContext, size:CGSize) {
        let points=projection.points
        guard size.width>4*CompactSparklineGeometry.scale, size.height>4*CompactSparklineGeometry.scale else { return }
        guard points.count>1 else {
            var guide=Path()
            guide.move(to:CGPoint(x:CompactSparklineGeometry.left,y:size.height/2))
            guide.addLine(to:CGPoint(x:size.width-CompactSparklineGeometry.left,y:size.height/2))
            context.stroke(guide,with:.color(Ink.stroke),style:StrokeStyle(lineWidth:CompactSparklineGeometry.scale,dash:[2.5*CompactSparklineGeometry.scale,2.5*CompactSparklineGeometry.scale]))
            return
        }
        let lo=projection.minimum ?? 0, hi=projection.maximum ?? 0
        let baseline=self.baseline
        let lower=min(lo,baseline ?? lo)
        let upper=max(hi,baseline ?? hi)
        func y(_ value:Double) -> CGFloat {
            CompactSparklineGeometry.y(value,lower:lower,upper:upper,height:size.height)
        }
        if let baseline {
            var guide=Path()
            guide.move(to:CGPoint(x:CompactSparklineGeometry.left,y:y(baseline)))
            guide.addLine(to:CGPoint(x:size.width-CompactSparklineGeometry.right,y:y(baseline)))
            let color=Ink.adaptive(0xa0a6b0,0x949ca8,darkAlpha:0.333,lightAlpha:0.467)
            context.stroke(guide,with:.color(color),style:StrokeStyle(lineWidth:0.85*CompactSparklineGeometry.scale,dash:[2.5*CompactSparklineGeometry.scale,2.5*CompactSparklineGeometry.scale]))
        }
        let tint=color
        let gradient=Gradient(colors:[tint.opacity(scheme == .dark ? 66.0/255 : 44.0/255),tint.opacity(0)])
        var line=Path(), first=CGPoint.zero, last=CGPoint.zero
        func finish() {
            var area=line
            let bottom=size.height-CompactSparklineGeometry.vertical/2
            area.addLine(to:CGPoint(x:last.x,y:bottom))
            area.addLine(to:CGPoint(x:first.x,y:bottom)); area.closeSubpath()
            context.fill(area,with:.linearGradient(gradient,startPoint:CGPoint(x:0,y:CompactSparklineGeometry.vertical),endPoint:CGPoint(x:0,y:bottom)))
            context.stroke(line,with:.color(tint),style:StrokeStyle(lineWidth:1.35*CompactSparklineGeometry.scale,lineCap:.round,lineJoin:.round))
        }
        for (i,p) in points.enumerated() {
            let point=CGPoint(x:CompactSparklineGeometry.x(p.fraction,width:size.width),y:y(p.price))
            if p.startsSegment {
                if i>0 { finish() }
                line=Path(); line.move(to:point); first=point
            } else { line.addLine(to:point) }
            last=point
        }
        finish()
        let dot=CompactSparklineGeometry.dot
        context.fill(Path(ellipseIn:CGRect(x:last.x-dot,y:last.y-dot,width:dot*2,height:dot*2)),with:.color(tint))
    }
    var body: some View {
        Canvas { context,size in
            var context=context
            draw(in:&context,size:size)
        }.frame(height:32)
            .task(id:symbol+"|"+String(preview)+"|"+String(revision?.timeIntervalSince1970 ?? 0)) {
                if preview {
                    // A quote alone cannot supply an intraday series.
                    projection=CompactIntradayProjection(bars:[],currency:currencyForSymbol(symbol))
                    return
                }
                let result=await MinuteCache.shared.bars(symbol)
                if !Task.isCancelled { projection=CompactIntradayProjection(bars:result,currency:currencyForSymbol(symbol)) }
            }
    }
}

struct HoldingRow: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shareAmounts") private var showAmounts=false
    let metrics: HoldingMetrics
    var compact: Bool
    var showChange=true
    var narrow=false
    var open: (() -> Void)? = nil

    private var position:Position { metrics.position }
    private var quote:Quote? { store.rowDisplayQuote(position.symbol,regularOnly:store.isRowRegular(position.symbol)) }
    private func converted(_ amount:Decimal) -> Decimal? {
        if position.currency == store.currency { return amount }
        return store.data.fx?.safeConvert(amount,from:position.currency,to:store.currency)
    }
    private var pnl:Decimal? { quote.map {$0.price*position.shares-position.cost} }
    private var market:Decimal? { quote.flatMap {converted($0.price*position.shares)} }
    private var weight:Decimal? {
        guard let old=metrics.market, old>0, let base=metrics.weight, let market else { return nil }
        return base*max(0,market)/old
    }
    private var delta:Decimal? { quote.flatMap { q in q.previousClose.flatMap {$0>0 ? q.price-$0 : nil} } }
    private var previous:Decimal? { quote?.previousClose.flatMap {$0>0 ? $0 : nil} }

    private func identity(_ size:CGFloat) -> some View {
        HStack(spacing:10) {
            StockBadge(symbol:position.symbol,size:size)
            VStack(alignment:.leading,spacing:2) {
                Text(metrics.name).font(.system(size:compact ? 14 : 15,weight:.bold)).lineLimit(1).truncationMode(.tail)
                HStack(spacing:3.5) {
                    Text(position.symbol).font(.system(size:11)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.tail)
                    if compact, let kind=store.compactSession(position.symbol,regularOnly:store.isRowRegular(position.symbol)) {
                        SessionBadge(kind:kind,bare:true)
                    }
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
    private var priceChange:some View {
        VStack(alignment:.trailing,spacing:compact ? 10 : 5) {
            if !compact { Text("最新价").font(.system(size:11)).foregroundStyle(Ink.muted) }
            Text(quote.map {quoteMoney($0.price,position.currency)} ?? "—")
                .font(compact ? .custom("HelveticaNeue-Bold",size:13.1) : .system(size:22,weight:.bold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(compact || delta==nil ? Ink.text : Ink.movement(delta ?? 0))
            if compact && !showChange, let value=pnl.flatMap(converted) {
                Text(money(value,store.currency,signed:true)).font(.custom("HelveticaNeue-Bold",size:11.25))
                    .foregroundStyle(Ink.movement(value)).lineLimit(1).minimumScaleFactor(0.65)
            } else if let delta, let previous {
                if !compact { Text("涨跌幅").font(.system(size:11)).foregroundStyle(Ink.muted) }
                Text((delta>0 ? "+" : "")+percent(delta,previous))
                    .font(.system(size:compact ? 10 : 18,weight:.semibold))
                    .foregroundStyle(Ink.movement(delta)).padding(.horizontal,compact ? 5 : 10).padding(.vertical,3)
                    .background(compact ? Ink.changeBadge(delta) : Ink.pill,in:RoundedRectangle(cornerRadius:compact ? 6 : 9))
            } else {
                Text("—").font(.caption).foregroundStyle(Ink.muted)
            }
        }.frame(minWidth:60,alignment:.trailing)
    }
    private var sessionControl:some View {
        QuoteSessionControl(symbol:position.symbol,regular:store.isRowRegular(position.symbol)) {
            store.toggleRowRegular(position.symbol)
        }
    }
    @ViewBuilder private var shareControl:some View {
        if let quote, let pnl, position.cost>0 {
            let rate=(pnl>0 ? "+" : "")+percent(pnl,position.cost)
            CopyImageButton {
                ReturnArtwork(title:metrics.name,rate:rate,symbol:position.symbol,
                    amount:showAmounts ? converted(pnl).map {money($0,store.currency,signed:true)} : nil,
                    cost:quoteMoney(position.average,position.currency),
                    price:quoteMoney(quote.price,position.currency),
                    rateTitle:store.state.heldDays(position).map {"已持仓 \($0) 天"} ?? "",
                    amountLabel:"未实现盈亏",dark:scheme == .dark,
                    sample:store.preview,footerLabel:"MyHoldings Watchlist",
                    sessionLabel:store.compactSession(position.symbol,regularOnly:store.isRowRegular(position.symbol))?.rawValue)
            }
        }
    }
    private var rowContent: some View {
        Group {
            if compact {
                CompactTrendColumns {
                    identity(30)
                    MiniTrend(symbol:position.symbol,preview:store.preview,
                        reference:previous.map { NSDecimalNumber(decimal:$0).doubleValue },revision:quote?.sourceTime)
                    priceChange.frame(maxWidth:.infinity,alignment:.trailing)
                }
            } else {
                VStack(alignment:.leading,spacing:9) {
                    HStack(spacing:6) { identity(38); sessionControl; shareControl }
                    HStack(alignment:.bottom,spacing:8) {
                        VStack(alignment:.leading,spacing:5) {
                            Text("最新价").font(.system(size:11)).foregroundStyle(Ink.muted)
                            Text(quote.map {quoteMoney($0.price,position.currency)} ?? "—")
                                .font(.system(size:22,weight:.bold))
                                .foregroundStyle(delta.map(Ink.movement) ?? Ink.text)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        VStack(alignment:.trailing,spacing:5) {
                            Text("涨跌幅").font(.system(size:11)).foregroundStyle(Ink.muted)
                            Text(delta.flatMap { d in previous.map {(d>0 ? "+" : "")+percent(d,$0)} } ?? "—")
                                .font(.system(size:18,weight:.bold))
                                .foregroundStyle(delta.map(Ink.movement) ?? Ink.muted)
                                .padding(.horizontal,10).padding(.vertical,3)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:9))
                        }
                    }.padding(.top,7)
                    if let label=store.nightRowLabel(position.symbol,regularOnly:store.isRowRegular(position.symbol)) {
                        Text(label).font(.system(size:11)).foregroundStyle(Ink.muted)
                    }
                    HoldingChart(symbol:position.symbol,currency:position.currency,
                                 average:position.cost>0 ? position.average : nil)
                    HoldingMetricPair("持仓市值",market.map {money($0,store.currency)} ?? "—",
                        "浮动盈亏",pnl.flatMap(converted).map {money($0,store.currency,signed:true)} ?? "—",
                        rightColor:pnl.map(Ink.movement) ?? Ink.muted)
                    HoldingMetricPair("仓位占比",weight.map {percent($0,1)} ?? "—",
                        "盈亏比例",pnl.flatMap {position.cost>0 ? percent($0,position.cost) : nil} ?? "—",
                        rightColor:pnl.map(Ink.movement) ?? Ink.muted)
                    HoldingMetricPair("成本",money(position.average,position.currency),
                        "持股",decimalText(position.shares)+" 股")
                }
            }
        }.padding(.vertical,compact ? 8 : 0).frame(minHeight:compact ? 64 : nil).contentShape(Rectangle())
    }
    var body:some View {
        if compact { rowContent }
        else { rowContent.onTapGesture { open?() } }
    }
}

private struct HoldingMetricPair: View {
    let left: String
    let leftValue: String
    let right: String
    let rightValue: String
    var rightColor: Color
    init(_ left:String,_ leftValue:String,_ right:String,_ rightValue:String,rightColor:Color = Ink.text) {
        self.left=left; self.leftValue=leftValue; self.right=right; self.rightValue=rightValue
        self.rightColor=rightColor
    }
    var body: some View {
        HStack(spacing:8) {
            field(left,leftValue,color:Ink.text).frame(maxWidth:.infinity,alignment:.leading)
            field(right,rightValue,color:rightColor).frame(maxWidth:.infinity,alignment:.trailing)
        }
    }
    private func field(_ title:String,_ value:String,color:Color) -> some View {
        HStack(spacing:4) {
            Text(title).foregroundStyle(Ink.muted)
            Text(value).foregroundStyle(color).fontWeight(.semibold)
        }.font(.system(size:12)).lineLimit(1).minimumScaleFactor(0.65)
    }
}

/// The two quote choices used in expanded watchlist and holding cards.
struct QuoteSessionControl:View {
    @EnvironmentObject var store:PortfolioStore
    let symbol:String
    let regular:Bool
    var toggle:()->Void
    var body:some View {
        if currencyForSymbol(symbol) == .usd {
            if let kind=store.compactSession(symbol,regularOnly:false) {
                Button(action:toggle) {
                    HStack(spacing:0) {
                        SessionBadge(kind:kind,bare:true,tinted:!regular,iconSize:15).frame(width:31,height:24)
                            .background(!regular ? Ink.card : .clear,in:Capsule())
                            .overlay(Capsule().strokeBorder(!regular ? Ink.stroke : .clear,lineWidth:0.8))
                        SessionBadge(kind:.regular,bare:true,tinted:regular,iconSize:15).frame(width:31,height:24)
                            .background(regular ? Ink.card : .clear,in:Capsule())
                            .overlay(Capsule().strokeBorder(regular ? Ink.stroke : .clear,lineWidth:0.8))
                    }.padding(3).background(Ink.pill,in:Capsule())
                }.buttonStyle(.plain).help(regular ? "使用智能时段" : "只看盘中")
                    .accessibilityLabel("切换报价时段")
            } else {
                SessionBadge(kind:.regular,bare:true).frame(width:34,height:30)
                    .background(Ink.pill,in:Capsule()).help("盘中价")
            }
        }
    }
}

struct HoldingChart: View {
    @EnvironmentObject var store: PortfolioStore
    let symbol:String
    let currency:Currency
    let average:Decimal?
    @State private var bars:[TrendBar] = []
    @State private var loading = true
    @State private var selected:TrendBar?
    private static let dateFormats:[Currency:DateFormatter] = {
        var formats:[Currency:DateFormatter]=[:]
        for currency in [Currency.usd,.hkd,.cny] {
            let f=DateFormatter()
            f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=ExchangeCalendar.calendar(currency).timeZone
            f.dateFormat="MM-dd HH:mm"
            formats[currency]=f
        }
        return formats
    }()
    private var caption:String {
        guard let bar=selected ?? bars.last else { return "" }
        return (currency == .usd ? "美东 " : currency == .hkd ? "香港 " : "上海 ") +
            (Self.dateFormats[currency]?.string(from:bar.date) ?? "")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Text("盘中分时")
                Spacer(minLength:0)
                Text(caption).lineLimit(1)
            }.font(.system(size:11)).foregroundStyle(Ink.muted)
            if !bars.isEmpty {
                FinancialChart(bars:bars,range:FinancialRange("分时"),markets:[currency],
                    cost:average.map { NSDecimalNumber(decimal:$0).doubleValue },baseline:baseline,
                    stock:true,selected:$selected).frame(height:56)
            } else {
                Text(loading ? "加载走势…" : "暂无走势")
                    .font(.caption).foregroundStyle(Ink.muted)
                    .frame(maxWidth:.infinity,minHeight:56)
            }
        }
        .task(id:symbol+"|"+String(store.autoRefresh)+"|"+String(store.preview)) {
            bars=[]; loading=true
            guard !store.preview else { loading=false; return }
            while !Task.isCancelled {
                let result=await PortfolioHistory.minutes(symbol,five:false)
                guard !Task.isCancelled else { return }
                if !result.isEmpty { bars=result }
                loading=false
                if !store.autoRefresh { return }
                do { try await Task.sleep(for:.seconds(46)) } catch { return }
            }
        }
    }
    private var baseline:Double? {
        guard let quote=store.data.quotes[symbol], let last=bars.last,
              ExchangeCalendar.calendar(currency).isDate(quote.sourceTime,inSameDayAs:last.date),
              let previous=quote.previousClose, previous > 0 else { return nil }
        return NSDecimalNumber(decimal:previous).doubleValue
    }
}
