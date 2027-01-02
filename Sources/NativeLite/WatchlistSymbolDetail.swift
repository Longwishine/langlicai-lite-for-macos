import SwiftUI

/// A selected extended quote remains authoritative even when a regular
/// fundamentals response carries a later timestamp.
enum DetailQuotePresentation {
    static func select(regular:[Quote?],selected:Quote?) -> Quote? {
        selected ?? regular.compactMap {$0}.max {$0.sourceTime<$1.sourceTime}
    }
    static func stamp(quote:Quote,mark:ExtendedMark?,weekend:Bool,now:Date=Date()) -> String {
        let phase:String
        if weekend {
            let kind=SessionBadgeKind.weekendQuote(quote,now:now)
            phase=kind == .post ? "盘后收盘" : kind.rawValue+" PERP"
        }
        else if let mark { phase=mark.source.contains("继承估值") ? mark.source :
            [.pre:"盘前",.post:"盘后",.night:"夜盘",.regular:"盘中",.closed:"休市"][mark.phase] ?? "盘中" }
        else { phase="盘中" }
        if let mark, mark.snapshot {
            let source=mark.source.hasSuffix("快照") ? mark.source : mark.source+"快照"
            return [phase,source].joined(separator:" · ")
        }
        guard quote.sourceTime > .distantPast.addingTimeInterval(86400) else {
            return [phase,mark?.source ?? quote.displaySource].joined(separator:" · ")
        }
        let stamp=FinancialDateLabels.shared.string(quote.sourceTime,zone:TimeZone(identifier:"Asia/Shanghai") ?? .current,pattern:"MM-dd HH:mm")
        return [phase,quote.displaySource,stamp].joined(separator:" · ")
    }
}

/// The watchlist quote inspector follows the Android stock sheet ordering.
struct WatchlistSymbolDetail:View {
    @EnvironmentObject private var store:PortfolioStore
    @Environment(\.colorScheme) private var scheme
    let symbol:String
    let close:()->Void
    let panelHeight:CGFloat

    @State private var fundamentals:HeatmapFundamentals?
    @State private var interval="分时"
    @State private var bars:[TrendBar]=[]
    @State private var chartLoading=false
    @State private var chartFailed=false
    @State private var retry=0
    @State private var depth=5
    @State private var movement:HeatmapMovement.Reading?
    @State private var translated:[String]=[]
    @State private var movementStatus="正在查询 Finviz…"
    @State private var report=false
    @State private var reportRetry=0
    @State private var shareChoice=false
    @State private var feedback:String?

    private var currency:Currency { currencyForSymbol(symbol) }
    private var position:Position? { store.state.holdings.first {$0.symbol==symbol} }
    private var mark:ExtendedMark? { store.isRowRegular(symbol) ? nil : store.valuationMark(symbol,now:Date()) }
    private var weekendQuote:Quote? {
        guard !store.isRowRegular(symbol) else { return nil }
        let now=Date()
        if WeekendMarket.context(now:now) != nil,
           let q=store.rowDisplayQuote(symbol,now:now), q.vendor?.hasSuffix("标记价")==true { return q }
        return store.weekendValuationQuote(symbol,now:now)
    }
    private var quote:Quote? {
        let selected=(mark != nil || weekendQuote != nil) ? store.rowDisplayQuote(symbol,regularOnly:store.isRowRegular(symbol)) : nil
        return DetailQuotePresentation.select(regular:[store.data.quotes[symbol],fundamentals?.quote],selected:selected)
    }
    private var name:String {
        let saved=store.data.watchRecords?[symbol]?.name
        return [saved,position?.name,quote?.name,SecuritySearch.aliases[symbol]?.first]
            .compactMap {$0}.first(where:{ !$0.isEmpty && $0 != symbol }) ?? symbol
    }
    private var delta:Decimal? {
        guard let q=quote,let base=q.previousClose,base>0 else { return nil }
        return q.price-base
    }
    private var percentText:String {
        guard let d=delta,let base=quote?.previousClose else { return "—" }
        return (d>0 ? "+" : "")+percent(d,base)
    }
    private var tint:Color { delta.map(Ink.movement) ?? Ink.muted }
    private func price(_ value:Decimal?) -> String {
        value.map {StockPriceFormat.number(NSDecimalNumber(decimal:$0).doubleValue)} ?? "—"
    }
    private func count(_ value:Double?) -> String {
        guard let n=value,n.isFinite else { return "—" }
        if n>=1e12 { return String(format:"%.2f万亿",n/1e12) }
        if n>=1e8 { return String(format:"%.2f亿",n/1e8) }
        if n>=1e4 { return String(format:"%.2f万",n/1e4) }
        return String(format:"%.2f",n)
    }
    private var stamp:String {
        guard let q=quote else { return "暂无报价" }
        return DetailQuotePresentation.stamp(quote:q,mark:mark,weekend:weekendQuote != nil)
    }
    private func metric(_ label:String,_ value:String,color:Color=Ink.text) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(label).font(.system(size:11.25)).foregroundStyle(Ink.muted)
            Text(value).font(.system(size:13.125,weight:.semibold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var chartBaseline:Double? {
        guard interval=="分时",let q=store.data.quotes[symbol],let last=bars.last,
              ExchangeCalendar.calendar(currency).isDate(q.sourceTime,inSameDayAs:last.date),
              let base=q.previousClose,base>0 else { return nil }
        return NSDecimalNumber(decimal:base).doubleValue
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.top,12).padding(.bottom,2)
            HStack {
                Text(name+" · "+symbol).font(.system(size:18.75,weight:.bold)).lineLimit(2)
                Spacer(minLength:0)
            }.padding(.horizontal,18.75).padding(.top,14.1).padding(.bottom,11.25)
            ScrollView {
                VStack(alignment:.leading,spacing:12.2) {
                    HStack(spacing:10) {
                        StockBadge(symbol:symbol,size:39.4)
                        Text(price(quote?.price)).font(.system(size:21.6,weight:.bold))
                            .foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.65)
                        Spacer()
                        Button { store.toggleWatch(symbol) } label: {
                            Label(store.data.watchlist.contains(symbol) ? "已自选" : "加自选",
                                  systemImage:store.data.watchlist.contains(symbol) ? "star.fill" : "star")
                                .font(.system(size:13,weight:.semibold)).frame(width:88,height:40)
                                .foregroundStyle(store.data.watchlist.contains(symbol) ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                                .background(store.data.watchlist.contains(symbol) ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.pill,in:RoundedRectangle(cornerRadius:13))
                        }.buttonStyle(.plain)
                    }
                    Text(stamp).font(.system(size:11)).foregroundStyle(Ink.muted)
                    HStack(spacing:8) {
                        metric("行情涨跌",percentText,color:tint)
                        metric("涨跌额",delta.map { ($0>0 ? "+" : "")+price($0) } ?? "—",color:tint)
                        metric("市值",count(quote?.capitalization))
                    }
                    if currency == .usd {
                        Button { report=true } label: {
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text("异动解读").fontWeight(.semibold)
                                    Spacer()
                                    Text("Finviz").foregroundStyle(Ink.muted)
                                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(Ink.muted)
                                }
                                Text(translated.first ?? movement?.lines.first ?? movementStatus)
                                    .font(.system(size:13)).foregroundStyle(Ink.text).lineLimit(3)
                            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                        }.buttonStyle(.plain)
                    }
                    HStack(spacing:8) {
                        metric("今开",price(fundamentals?.open))
                        metric("最高",price(fundamentals?.high))
                        metric("最低",price(fundamentals?.low))
                    }
                    HStack(spacing:8) {
                        metric("昨收",price(quote?.previousClose))
                        metric("成交额",count(quote?.turnover))
                        metric("成交量",count(fundamentals?.volume))
                    }
                    StockRangePicker(selection:$interval,currency:currency)
                    if !bars.isEmpty {
                        StockPriceChart(bars:bars,interval:interval,
                            cost:position.map {NSDecimalNumber(decimal:$0.average).doubleValue},
                            baseline:chartBaseline,currency:currency).id(interval)
                        if chartFailed { Text("更新失败 · 保留上次走势").font(.caption).foregroundStyle(Ink.muted) }
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius:12).fill(Ink.pill)
                            if chartLoading { ProgressView().controlSize(.small) }
                            else {
                                Button("暂无走势 · 点击重试") { retry+=1 }
                                    .buttonStyle(.plain).foregroundStyle(Ink.muted)
                            }
                        }.frame(height:150)
                    }
                    HStack {
                        Text("买卖盘口").font(.system(size:16,weight:.bold))
                        Spacer()
                        SegmentBar(options:[1,3,5],selection:$depth,label:{"\($0)档"},compact:true)
                    }
                    if let f=fundamentals,!f.asks.isEmpty || !f.bids.isEmpty {
                        ForEach(Array(f.asks.prefix(depth).enumerated().reversed()),id:\.offset) { i,l in level("卖",i,l) }
                        Divider()
                        ForEach(Array(f.bids.prefix(depth).enumerated()),id:\.offset) { i,l in level("买",i,l) }
                    } else { Text("暂无盘口数据").font(.caption).foregroundStyle(Ink.muted) }
                    if let code=MarketService.code(symbol),let url=URL(string:"https://gu.qq.com/"+code) {
                        Link("腾讯行情 ↗",destination:url).font(.caption)
                    }
                }.padding(.horizontal,18.75).padding(.vertical,7.5).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:panelHeight)
            if let feedback { Text(feedback).font(.caption).foregroundStyle(Ink.muted).padding(.horizontal,20) }
            HStack(spacing:10) {
                AndroidCloseButton(action:close)
                    .font(.system(size:15,weight:.bold)).frame(maxWidth:.infinity,minHeight:47)
                    .controlSurface(radius:15,pill:true)
                Button("分享自选") { shareChoice=true }
                    .font(.system(size:15,weight:.bold)).frame(maxWidth:.infinity,minHeight:47)
                    .foregroundStyle(Ink.adaptive(0x14161a,0xffffff))
                    .background(Ink.adaptive(0xe8ecf2,0x1a1e24),in:RoundedRectangle(cornerRadius:15))
                    .disabled(quote?.previousClose == nil && store.watchReference(symbol) == nil)
            }.buttonStyle(.plain).padding(.horizontal,18.75).padding(.top,9.4).padding(.bottom,16.9)
        }
        .foregroundStyle(Ink.text)
        .windowSheet(isPresented:$shareChoice,width:380,height:260) {
            WindowChoiceContent(title:"选择分享口径",actions:[
                (position == nil ? "加入至今表现" : "开仓至今表现",{ shareChoice=false; share(since:true) }),
                ("最新行情涨跌",{ shareChoice=false; share(since:false) }),
                ("取消",{ shareChoice=false })
            ])
        }
        .windowSheet(isPresented:$report,width:440,height:320) { reportSheet }
        .task(id:symbol) {
            guard !store.preview else { movementStatus="示例预览"; return }
            while !Task.isCancelled {
                let f=await HeatmapFundamentals.fetch(symbol)
                if !Task.isCancelled,let f { fundamentals=f }
                if !store.autoRefresh { return }
                do { try await Task.sleep(for:.seconds(30)) } catch { return }
            }
        }
        .task(id:"\(symbol)|\(interval)|\(retry)|\(store.autoRefresh)") { await loadChart() }
        .task(id:"\(symbol)|\(reportRetry)") { await loadMovement() }
    }
    private func level(_ side:String,_ i:Int,_ l:HeatmapBookLevel) -> some View {
        HStack {
            Text("\(side) \(i+1)").foregroundStyle(Ink.muted).frame(width:45,alignment:.leading)
            Text(price(l.price)).foregroundStyle(quote?.previousClose.map {Ink.movement(l.price-$0)} ?? Ink.text)
            Spacer()
            Text(count(l.volume)).foregroundStyle(Ink.muted)
        }.font(.system(size:13,weight:.medium))
    }
    private func loadChart() async {
        if store.preview {
            if let q=quote {
                let p=NSDecimalNumber(decimal:q.price).doubleValue
                bars=PortfolioHistory.preview(totalUSD:p,range:interval=="分时" ? "全天" : interval=="五日" ? "5日" : interval,
                    change:delta.map {NSDecimalNumber(decimal:$0).doubleValue})
            }
            return
        }
        chartLoading=true; bars=[]; chartFailed=false
        while !Task.isCancelled {
            var result:[TrendBar]
            if let period=FinancialRange(interval).historyKey {
                result=await PortfolioHistory.candles(symbol,period:period)
            } else {
                result=await PortfolioHistory.minutes(symbol,five:interval=="五日")
                if let last=result.last {
                    if interval=="5分钟" { result=result.filter {$0.date>=last.date.addingTimeInterval(-300)} }
                    if interval=="1小时" { result=result.filter {$0.date>=last.date.addingTimeInterval(-3600)} }
                }
            }
            guard !Task.isCancelled else { return }
            let usable=FinancialRange(interval).candle ? !result.isEmpty : result.count>=2
            chartFailed = !usable
            if usable { bars=result }
            chartLoading=false
            if !store.autoRefresh { return }
            do { try await Task.sleep(for:.seconds(46)) } catch { return }
        }
    }
    private func loadMovement() async {
        guard !store.preview,currency == .usd else { return }
        movementStatus="正在查询 Finviz…"; translated=[]
        do {
            let reading=try await HeatmapMovement.fetch(symbol)
            guard !Task.isCancelled else { return }
            movement=reading
            movementStatus=reading == nil ? "Finviz 暂无相关解读" : ""
            if let reading {
                var lines:[String]=[]
                for line in reading.lines {
                    if let value=try? await FinanceTranslation.translate(line) { lines.append(value) }
                }
                if !Task.isCancelled { translated=lines }
            }
        } catch {
            if !Task.isCancelled { movementStatus="Finviz 暂时无法连接" }
        }
    }
    private var reportSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("异动解读 · "+symbol).font(.title2.bold())
                Spacer()
                AndroidCloseButton { report=false }
            }
            if let movement {
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        ForEach(translated.isEmpty ? movement.lines : translated,id:\.self) { Text($0) }
                        if !translated.isEmpty {
                            Divider()
                            ForEach(movement.lines,id:\.self) { Text($0).font(.caption).foregroundStyle(Ink.muted) }
                        }
                        if let date=movement.date { Text(date).font(.caption).foregroundStyle(Ink.muted) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            } else { Text(movementStatus).foregroundStyle(Ink.muted); Spacer() }
            HStack {
                if let url=URL(string:"https://finviz.com/stock?t="+symbol.replacingOccurrences(of:".",with:"-")) {
                    Link("Finviz 原页",destination:url)
                }
                Spacer()
                Button("刷新") { reportRetry+=1 }
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func share(since:Bool) {
        guard let q=quote else { return }
        let base=since ? store.watchReference(symbol) : q.previousClose
        guard let base,base>0 else { feedback="暂无可分享的基准价"; return }
        let d=q.price-base
        let rate=(d>0 ? "+" : "")+percent(d,base)
        let session=store.compactSession(symbol,regularOnly:store.isRowRegular(symbol))?.rawValue
        let secondary=WatchlistShareComparison.secondary(sinceAdded:since,price:q.price,
            reference:store.watchReference(symbol),previousClose:q.previousClose,held:position != nil,session:session)
        let art=ReturnArtwork(title:name,rate:rate,symbol:symbol,amount:secondary?.value,cost:quoteMoney(base,currency),
            price:quoteMoney(q.price,currency),
            rateTitle:since ? (position == nil ? "加入至今表现" : "开仓至今表现") : "最新行情涨跌",
            amountLabel:secondary?.label ?? "变动金额",
            dark:scheme == .dark,sample:store.preview,footerLabel:"MyPicks Watchlist",
            costLabel:since ? (position == nil ? "加入时价" : "开仓价") : "昨收",
            sessionLabel:session)
        feedback=copyArtwork(art) ? "已复制 · ⌘V" : "复制失败"
    }
}
