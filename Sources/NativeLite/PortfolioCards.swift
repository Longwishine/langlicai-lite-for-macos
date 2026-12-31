import SwiftUI
import Charts

struct AllocationSlice: Identifiable {
    var id: String
    var name: String
    var value: Decimal
}
struct AllocationCard: View {
    @EnvironmentObject var store: PortfolioStore
    let open:([AllocationSlice])->Void
    private let colors:[Color] = [(140,184,246),(173,149,231),(90,188,178),(241,187,120),(216,147,178),(142,151,162)]
        .map { Color(red:Double($0.0)/255,green:Double($0.1)/255,blue:Double($0.2)/255) }
    var slices: [AllocationSlice] {
        let d = store.data, target = store.currency
        func converted(_ n: Decimal,_ c: Currency) -> Decimal? { c == target ? n : d.fx?.convert(n,from:c,to:target) }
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
        }.padding(.horizontal,16).padding(.top,19).padding(.bottom,15).frame(maxWidth:.infinity,alignment:.leading).surface()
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
        return positions.compactMap { p in
            let cal=ExchangeCalendar.calendar(p.currency)
            let today=cal.startOfDay(for:now)
            if p.currency != .usd && !(2026...2027).contains(cal.component(.year,from:today)) { return nil }
            let mark=advanced ? extended[p.symbol].flatMap { m -> ExtendedMark? in
                guard [.pre,.post,.night].contains(phase), !m.snapshot, m.phase==phase,
                      m.quote.sourceTime>=m.start, m.quote.sourceTime<=now,
                      m.quote.price>0 else { return nil }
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
            let weekendQuote:Quote? = advanced && p.currency == .usd ? regular[p.symbol].flatMap {
                WeekendMarket.valuationQuote(regular:$0,live:weekend[p.symbol],archive:archive[p.symbol] ?? [:],now:now)
            } : nil
            let price=weekendQuote?.price ?? q.price
            let base=weekendQuote?.previousClose ?? q.previousClose
            guard let base, base>0 else { return nil }
            let weight=p.shares*q.price
            let usd=p.currency == .usd ? weight : fx?.convert(weight,from:p.currency,to:.usd)
            guard let usd, usd>0 else { return nil }
            return (NSDecimalNumber(decimal:(price-base)/base*100).doubleValue,NSDecimalNumber(decimal:usd).doubleValue)
        }
    }
}
struct HoldingsWeather: View {
    @EnvironmentObject var store: PortfolioStore
    @State private var detail = false
    var body: some View {
        let positions = store.state.holdings
        let samples=HoldingsWeatherSamples.calculate(positions:positions,regular:store.data.quotes,
            extended:store.preview ? [:] : store.extendedQuotes,weekend:store.weekendQuotes,
            archive:store.data.extendedArchive ?? [:],fx:store.data.fx,advanced:store.advanced,now:Date())
        let score = WeatherScore.calculate(samples,holdings:true)
        VStack(alignment:.leading,spacing:8.5) {
            HStack {
                Text("持仓天气").font(.system(size:13.5,weight:.bold)).foregroundStyle(Ink.muted); Spacer()
                Button("查看规则 ›") { detail = true }.font(.caption).buttonStyle(.plain).foregroundStyle(Ink.muted)
            }
            HStack(spacing:12) {
                if let score { WeatherGlyph(temperature:score.temperature).frame(width:50.6,height:50.6) }
                Text(score.map {"\($0.temperature)°"} ?? "—").font(.system(size:28.1,weight:.bold))
                VStack(alignment:.leading,spacing:2.8) {
                    Text(score?.title ?? "暂无数据").font(.system(size:15,weight:.bold))
                    Text(score.map {"\($0.count)/\(positions.count) 个有效样本"} ?? "暂无有效行情")
                        .font(.system(size:10.3)).foregroundStyle(Ink.muted)
                }
                Spacer()
                if let score {
                    Text(String(format:"%+.2f%%",score.average)).font(.system(size:13,weight:.bold))
                        .foregroundStyle(score.average >= 0 ? Ink.up : Ink.down)
                }
            }
        }.padding(.horizontal,15).padding(.top,14.125).padding(.bottom,19.125)
            .frame(maxWidth:.infinity,alignment:.leading).surface()
            .windowSheet(isPresented:$detail,width:460,height:580) { WeatherDetail(title:"持仓天气",samples:samples,holdings:true) }
            .contentShape(Rectangle()).onTapGesture { detail=true }
    }
}

actor MinuteCache {
    static let shared = MinuteCache()
    private var values: [String:([Double],Date)] = [:]
    private var tasks: [String:Task<[Double],Never>] = [:]
    func prices(_ symbol: String) async -> [Double] {
        if let (v,date) = values[symbol], Date().timeIntervalSince(date) < 120 { return v }
        if let task = tasks[symbol] { return await task.value }
        let task = Task<[Double],Never> {
            guard let code = MarketService.code(symbol) else { return [] }
            let path = currencyForSymbol(symbol) == .usd ? "dayus" : "day"
            guard let data = try? await MarketService.request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/\(path)/query?code=\(code)"),
                  let root = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let all = root["data"] as? [String:Any], let stock = all[code] as? [String:Any],
                  let days = stock["data"] as? [[String:Any]] else { return [] }
            let day = days.sorted { ($0["date"] as? String ?? "") < ($1["date"] as? String ?? "") }.last
            return (day?["data"] as? [String] ?? []).compactMap { row in
                let fields = row.split(whereSeparator:{$0.isWhitespace})
                guard fields.count >= 2, let p = Double(fields[1]), p > 0, p.isFinite else { return nil }
                return p
            }
        }
        tasks[symbol] = task
        let result = await task.value
        tasks[symbol] = nil
        if !result.isEmpty { values[symbol] = (result,Date()) }
        return result
    }
}
struct MiniTrend: View {
    let symbol: String
    let preview: Bool
    var sampleChange:Double? = nil
    var reference:Double? = nil
    var filled=false
    var movement:Decimal? = nil
    var revision:Date? = nil
    @State private var prices: [Double] = []
    private var color:Color {
        if let movement { return Ink.movement(movement) }
        return (prices.last ?? 0) >= (prices.first ?? 0) ? Ink.up : Ink.down
    }
    private func draw(in context:inout GraphicsContext, size:CGSize) {
        let lo=prices.min() ?? 0
        let hi=prices.max() ?? 0
        let span=hi-lo
        var ref=reference
        if preview, let r=ref, let change=sampleChange {
            ref=100*r/max(0.0001,100+change)
        }
        let baseline=ref.flatMap { value -> Double? in
            span>0 && value >= lo-span*0.3 && value <= hi+span*0.3 ? value : nil
        }
        let lower=min(lo,baseline ?? lo)
        let upper=max(hi,baseline ?? hi)
        func y(_ value:Double) -> CGFloat {
            guard upper>lower else { return size.height/2 }
            return (1-CGFloat((value-lower)/(upper-lower)))*max(0,size.height-4)+2
        }
        var guide=Path()
        let level=baseline.map(y) ?? size.height/2
        guide.move(to:CGPoint(x:0,y:level))
        guide.addLine(to:CGPoint(x:size.width,y:level))
        context.stroke(guide,with:.color(Ink.muted.opacity(0.4)),style:StrokeStyle(lineWidth:0.7,dash:[3,3]))
        guard prices.count>1 else { return }
        var line=Path()
        var last=CGPoint.zero
        for (i,v) in prices.enumerated() {
            last=CGPoint(x:CGFloat(i)/CGFloat(prices.count-1)*size.width,y:y(v))
            if i == 0 { line.move(to:last) } else { line.addLine(to:last) }
        }
        let tint=color
        if filled {
            var area=line
            area.addLine(to:CGPoint(x:size.width,y:size.height))
            area.addLine(to:CGPoint(x:0,y:size.height)); area.closeSubpath()
            let gradient=Gradient(colors:[tint.opacity(0.23),tint.opacity(0.01)])
            context.fill(area,with:.linearGradient(gradient,startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
        }
        context.stroke(line,with:.color(tint),lineWidth:1.5)
        if filled {
            let dot=Path(ellipseIn:CGRect(x:last.x-2,y:last.y-2,width:4,height:4))
            context.fill(dot,with:.color(tint))
        }
    }
    var body: some View {
        Canvas { context,size in
            var context=context
            draw(in:&context,size:size)
        }.frame(height:32)
            .task(id:symbol+"|"+String(preview)+"|"+String(revision?.timeIntervalSince1970 ?? 0)) {
                if preview {
                    // A quote alone cannot supply an intraday series.
                    prices=[]
                    return
                }
                let result=await MinuteCache.shared.prices(symbol)
                if !Task.isCancelled { prices=result }
            }
    }
}

struct HoldingRow: View {
    @EnvironmentObject var store: PortfolioStore
    let position: Position
    var compact: Bool
    var showChange=true
    var narrow=false
    var body: some View {
        let p = position
        let regular=store.isRowRegular(p.symbol)
        let q = store.displayQuote(p.symbol,regularOnly:regular)
        let change=q.flatMap { quote in quote.previousClose.flatMap {$0>0 ? (quote.price-$0)/$0 : nil} }
        let sample=change.map {NSDecimalNumber(decimal:$0*100).doubleValue}
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                HStack(spacing:8) {
                    StockBadge(symbol:p.symbol,size:30)
                    VStack(alignment:.leading,spacing:2) {
                        Text(p.name).font(.system(size:14,weight:.bold)).lineLimit(1)
                        HStack(spacing:3.5) {
                            Text(p.symbol).font(.system(size:11)).foregroundStyle(Ink.muted)
                            if let kind=store.compactSession(p.symbol,regularOnly:regular) {
                                SessionBadge(kind:kind,bare:true)
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
                if compact {
                    MiniTrend(symbol:p.symbol,preview:store.preview,sampleChange:sample).frame(width:narrow ? 48 : 60)
                }
                VStack(alignment:.trailing,spacing:compact ? 13 : 4) {
                    Text(q.map { quoteMoney($0.price,p.currency) } ?? "—")
                        .font(compact ? .custom("HelveticaNeue-Bold",size:13.1) : .system(size:14,weight:.bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if compact && !showChange, let q, p.cost>0 {
                        let pnl=p.shares*q.price-p.cost
                        let converted=p.currency==store.currency ? pnl : store.data.fx?.convert(pnl,from:p.currency,to:store.currency)
                        if let converted {
                            Text(money(converted,store.currency,signed:true)).font(.custom("HelveticaNeue-Bold",size:11.25))
                                .foregroundStyle(Ink.movement(converted)).lineLimit(1).minimumScaleFactor(0.65)
                        } else if let previous=q.previousClose, previous>0 {
                            Text(percent(q.price-previous,previous)).font(.system(size:10,weight:.medium))
                                .foregroundStyle(Ink.movement(q.price-previous)).padding(.horizontal,5).padding(.vertical,2)
                                .background(Ink.pill,in:Capsule())
                        } else { Text("—").font(.caption).foregroundStyle(Ink.muted) }
                    } else if let q, let prev = q.previousClose {
                        Text(percent(q.price-prev,prev)).font(.system(size:10,weight:.medium))
                            .foregroundStyle(Ink.movement(q.price-prev)).padding(.horizontal,5).padding(.vertical,2)
                            .background(Ink.pill,in:Capsule())
                    }
                }.frame(minWidth:60,alignment:.trailing).offset(y:compact ? 6.5 : 0)
            }
            if !compact {
                HStack {
                    Text("\(decimalText(p.shares)) 股 · 成本 \(money(p.average,p.currency))")
                    Spacer()
                    if let q { Text(money(p.shares*q.price-p.cost,p.currency,signed:true)).foregroundStyle(Ink.movement(q.price-p.average)) }
                }.font(.system(size:11)).foregroundStyle(Ink.muted)
                MiniTrend(symbol:p.symbol,preview:store.preview,sampleChange:sample).frame(height:40)
            }
        }.padding(.vertical,8).frame(minHeight:compact ? 64 : nil).contentShape(Rectangle())
    }
}
