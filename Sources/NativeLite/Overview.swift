import SwiftUI
import Charts

/// Keeps the account summary readable while giving the time series the rest
/// of the available width on desktop windows.
struct OverviewColumns: Layout {
    static func widths(_ width: CGFloat) -> (summary: CGFloat, trend: CGFloat) {
        let available=max(0,width-14)
        let summary=min(420,max(300,available*0.36))
        let left=min(available,summary)
        return (left,available-left)
    }
    static func rowHeight(summary: CGFloat, trend: CGFloat, available: CGFloat?=nil) -> CGFloat {
        let height=available.flatMap { $0.isFinite ? max(0,$0) : nil } ?? 0
        return max(max(summary,trend),height)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width=proposal.width ?? 960
        let columns=Self.widths(width)
        let left=subviews[0].sizeThatFits(ProposedViewSize(width:columns.summary,height:nil))
        let right=subviews[1].sizeThatFits(ProposedViewSize(width:columns.trend,height:nil))
        return CGSize(width:width,height:Self.rowHeight(summary:left.height,trend:right.height,available:proposal.height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns=Self.widths(bounds.width)
        // Use the resolved bounds after the unconstrained measurement.
        subviews[0].place(at:CGPoint(x:bounds.minX,y:bounds.minY),anchor:.topLeading,
                          proposal:ProposedViewSize(width:columns.summary,height:bounds.height))
        subviews[1].place(at:CGPoint(x:bounds.minX+columns.summary+14,y:bounds.minY),anchor:.topLeading,
                          proposal:ProposedViewSize(width:columns.trend,height:bounds.height))
    }
}

/// Two desktop cards share the taller card's height.
struct EqualHeightColumns:Layout {
    var spacing:CGFloat=14
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width=proposal.width ?? 960
        let column=max(0,(width-spacing)/2)
        let height=subviews.map {$0.sizeThatFits(ProposedViewSize(width:column,height:nil)).height}.max() ?? 0
        return CGSize(width:width,height:height)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let column=max(0,(bounds.width-spacing)/2)
        for (index,subview) in subviews.enumerated() {
            subview.place(at:CGPoint(x:bounds.minX+CGFloat(index)*(column+spacing),y:bounds.minY),
                          anchor:.topLeading,proposal:ProposedViewSize(width:column,height:bounds.height))
        }
    }
}

struct OverviewCurrencyPicker: View {
    @Binding var selection:Currency
    var body:some View {
        HStack(spacing:0) {
            ForEach(Currency.allCases) { currency in
                Button {
                    withAnimation(.easeInOut(duration:0.18)) { selection=currency }
                } label: {
                    let active=selection==currency
                    let shape=RoundedRectangle(cornerRadius:8.5)
                    Text(currency.rawValue).font(.system(size:11,weight:.bold))
                        .foregroundStyle(active ? Ink.text : Ink.muted)
                        .frame(width:41.25,height:25)
                        .background {
                            if active {
                                shape.fill(LinearGradient(colors:[Ink.adaptive(0x686a6d,0xffffff),Ink.adaptive(0x505153,0xe0e4e9)],
                                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                                    .overlay(shape.strokeBorder(Ink.adaptive(0x77797d,0xd3d8df),lineWidth:0.75))
                            }
                        }
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selection==currency ? .isSelected : [])
            }
        }.padding(2)
            .background {
                let shape=RoundedRectangle(cornerRadius:11)
                shape.fill(LinearGradient(colors:[Ink.adaptive(0x33373d,0xf1f3f6),Ink.adaptive(0x292d32,0xe6e9ee)],
                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay(shape.strokeBorder(Ink.adaptive(0x42454a,0xdce0e6),lineWidth:0.75))
            }
    }
}

struct OverviewPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    var open: (String)->Void
    var write: ()->Void
    var wide=false
    var split=false
    var watchlistWide=false
    var openWatchlist:((String)->Void)?=nil
    @State private var watchFilter = "全部"
    @State private var searchingWatchlist = false
    @State private var notice: String?
    @State private var noticeTitle="收益"
    @AppStorage("shareAmounts") private var shareAmounts=false
    private var heldSymbols: Set<String> { Set(store.state.holdings.map(\.symbol)) }
    private var filteredWatchlist: [String] {
        store.data.watchlist.filter {
            watchFilter == "全部" || (watchFilter == "持仓" ? heldSymbols.contains($0) : !heldSymbols.contains($0))
        }
    }
    private var tokenStage: some View {
        TokenStage(market:store.poolMarket,select:open)
            .contextMenu {
                ForEach(["美股","港股","沪深"],id:\.self) { m in Button(m) { store.poolMarket = m } }
            }
    }
    var body: some View {
        tokenStage.padding(.bottom,-6)
        if split {
            OverviewColumns {
                assetCard(fillHeight:true)
                    .frame(maxWidth:.infinity,alignment:.topLeading)
                PortfolioTrend(wide:true,fillHeight:true)
                    .frame(maxWidth:.infinity,alignment:.topLeading)
            }
        } else {
            assetCard()
            PortfolioTrend(wide:wide,expanded:wide)
        }
        WatchlistCard(open:openWatchlist ?? open,wide:watchlistWide)
        if store.state.holdings.isEmpty && !store.preview {
            Button("录入第一笔交易",action:write).frame(maxWidth:.infinity).padding(12).surface()
        }
    }
    private func assetCard(fillHeight:Bool=false) -> some View {
        let v=store.valuation
        return VStack(alignment:.leading,spacing:0) {
            HStack {
                Text("股市账户总资产").font(.system(size:12.2,weight:.bold)).foregroundStyle(Ink.muted)
                Spacer(minLength:4)
                OverviewCurrencyPicker(selection:$store.currency)
            }
            HStack(spacing:8) {
                Text(v.total.map { money($0,store.currency) } ?? "—")
                    .font(.custom("HelveticaNeue-Bold",size:30)).foregroundStyle(Ink.text)
                    .lineLimit(1).minimumScaleFactor(0.55).layoutPriority(1)
                Spacer(minLength:0)
                if let kind=SessionBadgeKind.overview(entries:store.data.entries,advanced:store.advanced,now:Date()) {
                    SessionBadge(kind:kind)
                }
            }.padding(.top,14)
            Text(status(v)).font(.system(size:12)).foregroundStyle(Ink.muted)
                .padding(.top,4).padding(.bottom,17.5)
            HStack(spacing:6) {
                dayTile(v,fillHeight:fillHeight); profitTile(v,fillHeight:fillHeight)
            }.fixedSize(horizontal:false,vertical:!fillHeight)
            HStack(spacing:6) {
                marketTile(v,fillHeight:fillHeight); cashTile(v,fillHeight:fillHeight)
            }.fixedSize(horizontal:false,vertical:!fillHeight).padding(.top,6)
        }
        .padding(.horizontal,18.5).padding(.vertical,19)
        .frame(maxWidth:.infinity,maxHeight:fillHeight ? .infinity : nil,alignment:.topLeading)
        .surface(hero:true,radius:22)
        .windowSheet(isPresented:Binding(get:{notice != nil},set:{if !$0 { notice=nil; noticeTitle="收益" }}),width:400,height:240) {
            WindowNoticeContent(title:noticeTitle,message:notice ?? "",actions:[("好",{ notice=nil })])
        }
    }
    private func dayTile(_ v:Valuation,fillHeight:Bool=false) -> some View {
        let day=v.dayComplete && v.hasData ? v.day : nil
        let title=store.advanced && WeekendMarket.windowStart(entries:store.data.entries,now:Date()) != nil
            ? (WeekendMarket.isRealWeekend(Date()) ? "周末变动" : "休市变动") : "今日收益"
        return MetricTile(title:title,value:day.map { money($0,store.currency,signed:true) } ?? "—",
            detail:day.map { percent($0,v.opening)+(v.dayUnavailable>0 ? " · 部分行情缺失" : "") } ?? "",
            color:day.map(Ink.movement) ?? Ink.muted,primary:true,uniform:wide && !split,fillHeight:fillHeight,
            share:day.map { d in { share(title,money(d,store.currency,signed:true),percent(d,v.opening),
                subtitle:v.dayUnavailable>0 ? "部分行情缺失" : "按交易时段与流水计算") } },
            action:{ noticeTitle="收益"; notice = v.dayUnavailable>0 ? "\(v.dayUnavailable) 只证券缺少可用行情，显示已取得的部分收益" : "按交易时段与上次收盘价计算，行情可能延迟。" })
    }
    private func profitTile(_ v:Valuation,fillHeight:Bool=false) -> some View {
        let profit=v.profit, basis=v.cash+v.cost
        return MetricTile(title:"浮动盈亏",value:profit.map { money($0,store.currency,signed:true) } ?? "—",
            detail:profit.map { percent($0,basis) } ?? "",color:profit.map(Ink.movement) ?? Ink.muted,emphasis:true,uniform:wide && !split,fillHeight:fillHeight,
            share:profit.map { p in { share("浮动盈亏",money(p,store.currency,signed:true),percent(p,basis),subtitle:"持仓未实现盈亏") } })
    }
    private func marketTile(_ v:Valuation,fillHeight:Bool=false) -> some View {
        let total=max(0,v.market)+max(0,v.cash)
        return MetricTile(title:"持仓市值",value:v.total != nil ? money(v.market,store.currency) : "—",
            detail:v.total != nil ? "占比 " + percent(v.market,total) : "",uniform:wide && !split,fillHeight:fillHeight)
    }
    private func cashTile(_ v:Valuation,fillHeight:Bool=false) -> some View {
        let total=max(0,v.market)+max(0,v.cash)
        return MetricTile(title:v.cash < 0 ? "融资余额" : "可用现金",
            value:v.complete && v.hasData ? money(v.cash,store.currency) : "—",
            detail:v.cash < 0 ? "融资买入中" : v.total != nil ? "占比 " + percent(max(0,v.cash),total) : "",
            color:v.cash < 0 ? Ink.down : Ink.text,uniform:wide && !split,fillHeight:fillHeight,action:{
                noticeTitle="分币种余额"
                notice=store.state.cash.isEmpty ? "暂无现金流水" : Currency.allCases.map { c in
                    c.rawValue+"  "+money(store.state.cash[c] ?? 0,c)
                }.joined(separator:"\n")
            })
    }
    func status(_ v: Valuation) -> String {
        if !v.hasData { return "暂无账本" }
        if !v.complete { return "等待持仓报价或汇率" }
        if store.preview { return "示例预览 · 非实时行情" }
        let phase = ExchangeCalendar.phase(Date())
        if store.advanced, let mark = store.valuationMarks.values.first {
            if mark.source.contains("继承估值") { return "沿用 " + mark.source + " · 报价可能延迟" }
            if mark.snapshot { return "含东方财富快照" }
            return (phase == .night ? "含夜盘" : phase == .pre ? "含盘前" : "含盘后") + " · " + mark.source + " · 可能延迟"
        }
        if store.advanced && [.pre,.post,.night].contains(phase) && store.state.holdings.contains(where:{$0.currency == .usd}) {
            return "沿用常规报价 · 延长时段待更新"
        }
        return "现货估值 · 报价可能延迟"
    }
    @MainActor func share(_ title: String, _ value: String, _ rateText: String, subtitle: String? = nil) {
        if copyArtwork(ReturnArtwork(title:title,rate:rateText,amount:shareAmounts ? value : nil,account:true,
                                     dark:scheme == .dark,sample:store.preview,
                                     sessionLabel:SessionBadgeKind.overview(entries:store.data.entries,advanced:store.advanced,now:Date())?.rawValue,
                                     accountSubtitle:subtitle)) {
            notice = nil
        } else { store.error = "复制分享图失败" }
    }
}
struct QuoteRow: View {
    let symbol: String
    let name: String
    let quote: Quote?
    var body: some View {
        HStack(spacing:12) {
            StockBadge(symbol:symbol)
            VStack(alignment:.leading,spacing:3) {
                Text(name).font(.system(size:15,weight:.semibold))
                Text(symbol).font(.system(size:11)).foregroundStyle(Ink.muted)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:3) {
                Text(quote.map { money($0.price,currencyForSymbol(symbol)) } ?? "—").font(.system(size:15,weight:.bold))
                if let q = quote, let p = q.previousClose {
                    Text(percent(q.price-p,p)).font(.system(size:11,weight:.medium)).foregroundStyle(Ink.movement(q.price-p))
                }
            }
        }.foregroundStyle(Ink.text).padding(.vertical,5).contentShape(Rectangle())
    }
}
enum HoldingDisplayOrder {
    static func resolve(_ ranked:[HoldingMetrics],previous:[String],atTop:Bool) -> [HoldingMetrics] {
        guard !atTop, !previous.isEmpty else { return ranked }
        let byID=Dictionary(uniqueKeysWithValues:ranked.map {($0.id,$0)})
        let known=Set(previous)
        return previous.compactMap {byID[$0]} + ranked.filter {!known.contains($0.id)}
    }
}

struct HoldingsPage: View {
    @EnvironmentObject var store: PortfolioStore
    var open: (String)->Void
    var share: ([Position])->Void
    var allocation: ([AllocationSlice])->Void
    var wide=false
    var atTop=true
    @State private var holdingOrder:[String]=[]
    @AppStorage("holdingsCompact") private var compact = true
    @AppStorage("holdingsCompactShowChange") private var showChange = false
    var body: some View {
        let snapshot = HoldingsSnapshot(state: store.state, quotes: HoldingQuoteSelection.quotes(store.state.holdings,store:store),
                                        fx: store.data.fx, currency: store.currency)
        let ranked = HoldingDisplayOrder.resolve(snapshot.rows,previous:holdingOrder,atTop:atTop)
        Group {
        HStack {
            Text("明细").font(NativeTypography.heading(23)).frame(height:30,alignment:.leading)
                .offset(y:1.5)
            Spacer()
        }.padding(.bottom,6)
        if wide && !store.state.holdings.isEmpty {
            EqualHeightColumns {
                AllocationCard(open:allocation,fillHeight:true)
                HoldingsWeather(wide:true,fillHeight:true)
            }
        } else {
            AllocationCard(open:allocation)
            if !store.state.holdings.isEmpty { HoldingsWeather().padding(.bottom,-2) }
        }
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:6) {
                Image(systemName:"briefcase").font(.system(size:13,weight:.bold))
                    .foregroundStyle(Ink.background).frame(width:22,height:22)
                    .background(Ink.text,in:RoundedRectangle(cornerRadius:7))
                watchlistTitle("MyHoldings Watchlist").font(.system(size:15,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
                if !ranked.isEmpty {
                    ViewModeToggle(compact:$compact)
                }
                if !ranked.isEmpty {
                    Button { share(ranked.map(\.position)) } label:{
                        ShareGlyph().frame(width:29,height:27).background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).help("分享持仓组合").accessibilityLabel("分享持仓组合")
                }
            }
            if ranked.isEmpty {
                Text("暂无持仓。记录入金和买入后，持仓会显示在这里。").font(.system(size:13.5))
                    .foregroundStyle(Ink.muted).frame(maxWidth:.infinity).padding(22)
                    .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
            }
            if compact && !ranked.isEmpty {
                LazyVStack(spacing:0) {
                    if wide {
                        HStack(spacing:0) { tableHeader; Divider().frame(height:34); tableHeader }
                    } else { tableHeader }
                    Divider()
                    if wide {
                        ForEach(Array(stride(from:0,to:ranked.count,by:2)),id:\.self) { i in
                            HStack(spacing:0) {
                                holdingButton(ranked[i])
                                if i+1<ranked.count {
                                    Divider().frame(height:42)
                                    holdingButton(ranked[i+1])
                                } else { Color.clear.frame(maxWidth:.infinity) }
                            }
                            if i+2<ranked.count { Divider() }
                        }
                    } else {
                        ForEach(ranked) { p in
                            holdingButton(p)
                            if p.id != ranked.last?.id { Divider().padding(.leading,12) }
                        }
                    }
                }.background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            } else if !compact && wide {
                LazyVStack(spacing:10) {
                    ForEach(Array(stride(from:0,to:ranked.count,by:2)),id:\.self) { i in
                        EqualHeightColumns(spacing:10) {
                            holdingCard(ranked[i])
                            if i+1<ranked.count { holdingCard(ranked[i+1]) }
                            else { Color.clear }
                        }
                    }
                }
            } else if !compact {
                LazyVStack(spacing:10) {
                    ForEach(ranked) { p in
                        HoldingRow(metrics:p,compact:false,open:{ open(p.position.symbol) })
                            .padding(.horizontal,15).padding(.vertical,14)
                            .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:16))
                            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
                            .contextMenu { holdingActions(p.position) }
                    }
                }
            }
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).surface()
        }
        .onChange(of:snapshot.rows.map(\.id),initial:true) { _,ids in
            if atTop || holdingOrder.isEmpty { holdingOrder=ids }
        }
        .onChange(of:atTop) { _,top in
            if top || holdingOrder.isEmpty { holdingOrder=snapshot.rows.map(\.id) }
        }
    }
    private func holdingCard(_ row:HoldingMetrics) -> some View {
        HoldingRow(metrics:row,compact:false,open:{ open(row.position.symbol) })
            .padding(13).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
            .contextMenu { holdingActions(row.position) }
    }
    var tableHeader:some View {
        CompactTrendColumns {
            Text("持仓名称").frame(maxWidth:.infinity,alignment:.leading)
            Text("分时走势").frame(maxWidth:.infinity)
            Button { showChange.toggle() } label: {
                Text(showChange ? "现价/涨跌" : "现价/盈亏").frame(maxWidth:.infinity,alignment:.trailing)
            }.buttonStyle(.plain).help("切换涨跌或持仓盈亏")
        }.font(.system(size:10)).foregroundStyle(Ink.muted).padding(.horizontal,12).padding(.vertical,9)
            .frame(maxWidth:.infinity)
    }
    func holdingButton(_ row:HoldingMetrics) -> some View {
        Button { open(row.position.symbol) } label: {
            HoldingRow(metrics:row,compact:true,showChange:showChange,narrow:wide)
                .padding(.horizontal,12).frame(maxWidth:.infinity)
        }.buttonStyle(.plain).contextMenu { holdingActions(row.position) }
    }
    @ViewBuilder func holdingActions(_ p:Position) -> some View {
        if store.advanced && p.currency == .usd {
            Button(store.isRowRegular(p.symbol) ? "使用智能时段" : "只看盘中") {
                store.toggleRowRegular(p.symbol)
            }
        }
    }
}
