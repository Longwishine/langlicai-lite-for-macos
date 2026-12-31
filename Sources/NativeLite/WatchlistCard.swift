import SwiftUI
import UniformTypeIdentifiers

enum WatchlistOrdering {
    // Preserve the positions of symbols hidden by the active filter.
    static func apply(_ all:[String], visible:[String]) -> [String] {
        let set=Set(visible)
        guard visible.count >= 2, set.count == visible.count, set.isSubset(of:Set(all)) else { return all }
        let slots=all.indices.filter { set.contains(all[$0]) }
        guard slots.count == visible.count else { return all }
        var result=all
        for (slot,symbol) in zip(slots,visible) { result[slot]=symbol }
        return result
    }
    static func moved(_ visible:[String], from:String, to:String) -> [String] {
        guard let a=visible.firstIndex(of:from), let b=visible.firstIndex(of:to), a != b else { return visible }
        var result=visible
        result.remove(at:a); result.insert(from,at:b)
        return result
    }
}

private let watchType=UTType(exportedAs:"com.langlicai.lite.watch-symbol")

struct WatchlistCard: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    var open:(String)->Void
    var wide:Bool
    @AppStorage("watchlistCompact") private var compact=true
    @AppStorage("shareAmounts") private var shareAmounts=false
    @State private var filter=0
    @State private var searching=false
    @State private var sharing=false
    @State private var dragging:String?
    @State private var shareMode=false
    @State private var shareFeedback:String?
    private var held:Set<String> { Set(store.state.holdings.map(\.symbol)) }
    private var all:[String] { store.data.watchlist }
    private var visible:[String] {
        all.filter { filter == 0 || (filter == 1 ? held.contains($0) : !held.contains($0)) }
    }
    private var filters:some View {
        HStack(spacing:2) {
            let count=all.filter { held.contains($0) }.count
            let labels=["全部 \(all.count)","持仓 \(count)","未持仓 \(all.count-count)"]
            ForEach(0..<3) { i in
                Button { filter=i } label: {
                    Text(labels[i]).font(.system(size:11,weight:filter == i ? .semibold : .regular))
                        .foregroundStyle(filter == i ? Ink.text : Ink.muted)
                        .frame(maxWidth:wide ? nil : .infinity).padding(.horizontal,8).padding(.vertical,6)
                        .background(filter == i ? Ink.primaryTile : .clear,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain)
            }
        }.padding(3).background(Ink.pill,in:RoundedRectangle(cornerRadius:11))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:7) {
                ZStack(alignment:.topTrailing) {
                    RoundedRectangle(cornerRadius:7).fill(Ink.text)
                    Image(systemName:"sparkle").font(.system(size:16,weight:.black))
                        .foregroundStyle(Ink.background).frame(maxWidth:.infinity,maxHeight:.infinity)
                    Circle().fill(Ink.background).frame(width:3,height:3).padding(4)
                }.frame(width:22,height:22).accessibilityHidden(true)
                (Text("MyP") + Text("i").foregroundColor(Ink.down) + Text("cks Watchl") + Text("i").foregroundColor(Ink.up) + Text("st"))
                    .font(.system(size:15,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
                if wide && !all.isEmpty { filters }
                if !all.isEmpty {
                    ViewModeToggle(compact:$compact)
                }
                Button { searching=true } label: {
                    Image(systemName:"magnifyingglass").frame(width:29,height:27)
                        .background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).help("搜索加入")
                if !all.isEmpty {
                    Button { sharing=true } label: {
                        ShareGlyph().frame(width:29,height:27)
                            .background(Ink.pill,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).help("分享自选").accessibilityLabel("分享自选")
                }
            }
            if !wide && !all.isEmpty { filters }
            if all.isEmpty {
                empty("还没有自选标的") { searching=true }
            } else if visible.isEmpty {
                empty(filter == 1 ? "暂无已持仓的自选标的" : "暂无未持仓的自选标的") {
                    if filter == 1 { filter=0 } else { searching=true }
                }
            } else if compact {
                VStack(spacing:0) {
                    if wide && visible.count >= 2 {
                        HStack(spacing:0) { tableHeader; tableHeader }
                        Divider()
                        ForEach(Array(stride(from:0,to:visible.count,by:2)),id:\.self) { i in
                            HStack(spacing:0) {
                                item(visible[i])
                                if i+1<visible.count {
                                    Divider().frame(height:42)
                                    item(visible[i+1])
                                } else { Color.clear.frame(maxWidth:.infinity) }
                            }
                            if i+2<visible.count { Divider() }
                        }
                    } else {
                        tableHeader
                        Divider()
                        ForEach(visible,id:\.self) { s in
                            item(s)
                            if s != visible.last { Divider().padding(.leading,12) }
                        }
                    }
                }.background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            } else if wide && visible.count >= 2 {
                LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],spacing:10) {
                    ForEach(visible,id:\.self) { item($0) }
                }
            } else {
                ForEach(visible,id:\.self) { item($0) }
            }
        }.foregroundStyle(Ink.text).padding(16).frame(maxWidth:.infinity,alignment:.leading).surface()
            .sheet(isPresented:$searching) { WatchSearchPage().environmentObject(store) }
            .confirmationDialog("选择分享自选口径",isPresented:$sharing) {
                Button("加入至今表现") { share(true) }
                Button("最新行情涨跌") { share(false) }
                Button("取消",role:.cancel) {}
            }
            .alert(shareFeedback ?? "",isPresented:Binding(get:{shareFeedback != nil},set:{if !$0 { shareFeedback=nil }})) {
                Button("好") { shareFeedback=nil }
            }
            .onDisappear { dragging=nil }
    }
    private func empty(_ text:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(text).font(.system(size:13,weight:.medium)).foregroundStyle(Ink.muted)
                .frame(maxWidth:.infinity,minHeight:66).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
    private var tableHeader:some View {
        HStack(spacing:4) {
            Text("标的名称").frame(maxWidth:.infinity,alignment:.leading)
            Text("分时走势").frame(width:wide ? 48 : 60)
            Text("最新 / 涨跌").frame(width:60,alignment:.trailing)
        }.font(.system(size:10)).foregroundStyle(Ink.muted).padding(.horizontal,12).padding(.vertical,9)
            .frame(maxWidth:.infinity)
    }
    private func name(_ s:String) -> String {
        let n=store.data.watchRecords?[s]?.name
        return n != nil && n != s ? n! : store.state.holdings.first(where:{$0.symbol == s})?.name ?? store.watchQuote(s)?.name ?? s
    }
    private func change(_ s:String) -> Decimal? {
        guard let q=store.watchQuote(s), let base=q.previousClose, base>0 else { return nil }
        return q.price-base
    }
    private func elapsed(_ s:String) -> String {
        var start:Date?
        if held.contains(s) {
            var shares:Decimal=0
            for e in store.data.entries where !e.voided && e.symbol == s && e.kind.isTrade {
                if e.kind == .buy {
                    if shares <= 0 { start=e.date }
                    shares += e.shares
                } else {
                    shares -= e.shares
                    if shares <= 0 { start=nil }
                }
            }
        } else { start=store.data.watchRecords?[s]?.addedAt }
        guard let start, start <= Date() else { return "" }
        let days=Int(Date().timeIntervalSince(start)/86400)
        return "（\(days)d）"
    }
    private func marketTime(_ date:Date, symbol:String) -> String {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        let currency=currencyForSymbol(symbol)
        f.timeZone=TimeZone(identifier:currency == .usd ? "America/New_York" : currency == .hkd ? "Asia/Hong_Kong" : "Asia/Shanghai")
        f.dateFormat="MM-dd HH:mm"
        return (currency == .usd ? "美东 " : "当地 ") + f.string(from:date)
    }
    private func signedPercent(_ value:Decimal, _ base:Decimal) -> String {
        (value > 0 ? "+" : "") + percent(value,base)
    }
    private func since(_ s:String) -> String {
        guard let q=store.watchQuote(s), let base=store.watchReference(s), base>0 else { return "—" }
        return signedPercent(q.price-base,base)
    }
    private func changeText(_ s:String) -> String {
        guard let d=change(s), let base=store.watchQuote(s)?.previousClose else { return "—" }
        return signedPercent(d,base)
    }
    private func item(_ s:String) -> some View {
        let q=store.watchQuote(s)
        let d=change(s)
        let sample=d.flatMap { diff in q?.previousClose.flatMap { $0>0 ? NSDecimalNumber(decimal:diff/$0*100).doubleValue : nil } }
        let identity=HStack(spacing:8) {
            StockBadge(symbol:s,size:30)
            VStack(alignment:.leading,spacing:2) {
                Text(name(s)).font(.system(size:14,weight:.semibold)).lineLimit(1)
                HStack(spacing:4) {
                    Text(s).font(.system(size:10)).foregroundStyle(Ink.muted)
                    if held.contains(s) { Image(systemName:"briefcase.fill").font(.system(size:9)).foregroundStyle(Ink.muted).help("已持仓") }
                    if let kind=store.compactSession(s,regularOnly:store.isRowRegular(s)) {
                        SessionBadge(kind:kind,bare:true)
                            .help(store.valuationMarks[s]?.source ?? kind.rawValue)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,alignment:.leading)
        let latest=VStack(alignment:.trailing,spacing:3) {
            Text(q.map { money($0.price,currencyForSymbol(s)) } ?? "—")
                .font(.system(size:14,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(changeText(s)).font(.system(size:11,weight:.semibold))
                .foregroundStyle(d.map(Ink.movement) ?? Ink.muted)
                .padding(.horizontal,5).padding(.vertical,2)
                .background((d.map(Ink.movement) ?? Ink.muted).opacity(0.12),in:RoundedRectangle(cornerRadius:5))
        }
        return Group {
            if compact {
                HStack(spacing:6) {
                    identity
                    MiniTrend(symbol:s,preview:store.preview,sampleChange:sample,movement:d,revision:q?.sourceTime).frame(width:wide ? 48 : 60)
                    latest.frame(width:60,alignment:.trailing)
                }.padding(.horizontal,12).padding(.vertical,8).frame(maxWidth:.infinity,minHeight:66)
            } else {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        identity
                        if store.advanced && currencyForSymbol(s) == .usd {
                            Button { store.setWatchRegular(s) } label: {
                                Image(systemName:store.isRowRegular(s) ? "sun.max" : "clock.arrow.circlepath")
                                    .font(.system(size:13)).frame(width:30,height:26)
                                    .background(Ink.pill,in:Capsule())
                            }.buttonStyle(.plain).help("切换盘中价和智能时段")
                        }
                    }
                    HStack(alignment:.bottom) {
                        VStack(alignment:.leading,spacing:4) {
                            Text("最新价").font(.system(size:11)).foregroundStyle(Ink.muted)
                            Text(q.map { money($0.price,currencyForSymbol(s)) } ?? "—")
                                .font(.system(size:22,weight:.bold)).foregroundStyle(d.map(Ink.movement) ?? Ink.text)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        Spacer()
                        VStack(alignment:.trailing,spacing:4) {
                            Text("涨跌幅").font(.system(size:11)).foregroundStyle(Ink.muted)
                            Text(changeText(s)).font(.system(size:17,weight:.bold))
                                .foregroundStyle(d.map(Ink.movement) ?? Ink.muted)
                                .padding(.horizontal,8).padding(.vertical,3)
                                .background((d.map(Ink.movement) ?? Ink.muted).opacity(0.12),in:RoundedRectangle(cornerRadius:8))
                        }
                    }
                    VStack(spacing:4) {
                        HStack {
                            Text("盘中分时")
                            Spacer()
                            if let q {
                                Text(store.preview ? "示例" : marketTime(q.sourceTime,symbol:s))
                            }
                        }.font(.system(size:11)).foregroundStyle(Ink.muted)
                        MiniTrend(symbol:s,preview:store.preview,sampleChange:sample,
                            reference:(held.contains(s) ? store.watchReference(s) : q?.previousClose).map { NSDecimalNumber(decimal:$0).doubleValue },
                            filled:true,movement:d,revision:q?.sourceTime).frame(height:52)
                    }
                    HStack {
                        Text((held.contains(s) ? "开仓价 " : "加入时价 ") + (store.watchReference(s).map { money($0,currencyForSymbol(s)) } ?? "—"))
                        Spacer(minLength:4)
                        Text((held.contains(s) ? "开仓至今" : "加入至今") + elapsed(s) + "  " + since(s))
                            .foregroundStyle(q.flatMap { quote in store.watchReference(s).map { Ink.movement(quote.price-$0) } } ?? Ink.muted)
                    }.font(.system(size:11)).foregroundStyle(Ink.muted)
                }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open(s) }
        .contextMenu {
            Button("查看行情详情") { open(s) }
            Button("分享自选标的") { shareSingle(s) }
            if store.advanced && currencyForSymbol(s) == .usd {
                Button(store.isRowRegular(s) ? "使用智能时段" : "只看盘中") { store.setWatchRegular(s) }
            }
            Button("移出 MyPicks Watchlist") { store.toggleWatch(s) }
        }
        .onDrag {
            dragging=s
            let provider=NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier:watchType.identifier,visibility:.ownProcess) { completion in
                Task { @MainActor in completion(Data(s.utf8),nil) }
                return nil
            }
            return provider
        }
        .onDrop(of:[watchType],delegate:WatchDrop(target:s,dragging:$dragging) { from,to in
            store.reorderWatch(visible:WatchlistOrdering.moved(visible,from:from,to:to))
        })
    }
    private func shareSingle(_ s:String) {
        let q=store.watchQuote(s)
        let cost=shareAmounts ? q?.previousClose.map {money($0,currencyForSymbol(s))} : nil
        let price=shareAmounts ? q.map {money($0.price,currencyForSymbol(s))} : nil
        let ok=copyArtwork(ReturnArtwork(title:name(s),rate:changeText(s),symbol:s,cost:cost,price:price,
            rateTitle:"最新行情涨跌",dark:scheme == .dark,sample:store.preview))
        shareFeedback=ok ? "已复制 · ⌘V" : "复制失败"
    }
    private func share(_ sinceAdded:Bool) {
        let held=Set(store.state.holdings.map(\.symbol))
        let rows=visible.map { s in
            WatchArtworkRow(symbol:s,name:name(s),value:sinceAdded ? since(s) : changeText(s),
                price:shareAmounts ? store.watchQuote(s).map { money($0.price,currencyForSymbol(s)) } : nil,
                positive:sinceAdded ? store.watchQuote(s).flatMap { q in store.watchReference(s).map { q.price >= $0 } } : change(s).map { $0 >= 0 },
                held:held.contains(s))
        }
        let art=WatchlistArtwork(rows:rows,sinceAdded:sinceAdded,filter:filter == 0 ? "全部" : filter == 1 ? "仅持仓" : "未持仓",
                                 dark:scheme == .dark,sample:store.preview)
        let scale=min(2,sqrt(16_000_000/(540*art.estimatedHeight)),16000/art.estimatedHeight)
        let ok=copyArtwork(art,scale:scale)
        shareFeedback=ok ? "已复制 · ⌘V" : "复制失败"
    }
}
private struct WatchDrop:DropDelegate {
    let target:String
    @Binding var dragging:String?
    var move:(String,String)->Void
    func dropEntered(info:DropInfo) {
        if let from=dragging, from != target { move(from,target) }
    }
    func performDrop(info:DropInfo) -> Bool {
        guard dragging != nil else { return false }
        dragging=nil
        return true
    }
    func validateDrop(info:DropInfo) -> Bool { dragging != nil }
}

private struct WatchArtworkRow {
    let symbol:String
    let name:String
    let value:String
    let price:String?
    let positive:Bool?
    let held:Bool
    var rate:Double? {
        Double(value.replacingOccurrences(of:"%",with:"").replacingOccurrences(of:"−",with:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines))
    }
}
private struct WatchlistArtwork:View {
    let rows:[WatchArtworkRow]
    let sinceAdded:Bool
    let filter:String
    let dark:Bool
    let sample:Bool
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.58) }
    private var card:Color { fg.opacity(0.065) }
    private var rates:[Double] { rows.compactMap(\.rate).filter {$0.isFinite} }
    private var ranked:[WatchArtworkRow] {
        rows.enumerated().filter {$0.element.rate != nil}.sorted {
            if $0.element.rate != $1.element.rate { return ($0.element.rate ?? 0)>($1.element.rate ?? 0) }
            if $0.element.held != $1.element.held { return $0.element.held }
            return $0.offset<$1.offset
        }.map(\.element)
    }
    var estimatedHeight:CGFloat {
        let count=CGFloat(rows.count)
        return 610+(rows.count<=6 ? count*76 : ceil(count/2)*70)
    }
    private func pct(_ n:Double) -> String { (n>=0 ? "+" : "−")+String(format:"%.2f%%",abs(n)) }
    private var line:some View { Rectangle().fill(fg.opacity(0.15)).frame(height:1) }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"waveform.path").font(.system(size:24,weight:.bold))
                Text("浪理财").font(.system(size:21,weight:.bold))
                Spacer()
                Text(sample ? "示例预览" : stamp).font(.system(size:12)).foregroundStyle(muted)
            }
            line
            HStack {
                Image(systemName:"star.fill")
                watchlistTitle("MyPicks Watchlist").font(.system(size:19,weight:.bold))
                Spacer()
                Text(filter).font(.system(size:12)).padding(5).background(card,in:Capsule())
            }
            Text(rates.isEmpty ? "—" : pct(rates.reduce(0,+)/Double(rates.count)))
                .font(.system(size:58,weight:.bold)).lineLimit(1).minimumScaleFactor(0.5)
            Text((sinceAdded ? "加入至今表现" : "最新行情涨跌")+" · 等权统计")
                .font(.system(size:14)).foregroundStyle(muted)
            HStack {
                Text("\(rates.filter {$0>0}.count) 涨").foregroundStyle(Ink.up)
                Text("\(rates.filter {$0<0}.count) 跌").foregroundStyle(Ink.down)
                Spacer()
                Text("\(rows.count) 只").foregroundStyle(muted)
            }.font(.system(size:14,weight:.bold))
            if !ranked.isEmpty {
                GeometryReader { geo in
                    let top=Array(ranked.prefix(5))
                    let points:[(CGFloat,CGFloat,CGFloat)]=[(0.5,0.43,82),(0.22,0.54,54),(0.79,0.54,54),(0.10,0.32,36),(0.9,0.32,36)]
                    ZStack {
                        Ellipse().stroke(muted.opacity(0.4),style:StrokeStyle(lineWidth:1.5,dash:[5,5]))
                            .frame(width:geo.size.width*0.93,height:62).rotationEffect(.degrees(-4))
                            .position(x:geo.size.width/2,y:100)
                        ForEach(Array(top.enumerated()),id:\.element.symbol) { i,row in
                            let p=points[i]
                            VStack(spacing:4) {
                                StockBadge(symbol:row.symbol,size:p.2)
                                    .overlay(Circle().strokeBorder(Color(red:0.72,green:0.60,blue:0.40),lineWidth:1.5))
                                Text(row.value).font(.system(size:11,weight:.bold))
                                    .foregroundStyle(row.positive == false ? Ink.down : Ink.up)
                            }.position(x:geo.size.width*p.0,y:190*p.1)
                        }
                    }
                }.frame(height:190)
            }
            Text("标的明细").font(.system(size:15,weight:.bold)).foregroundStyle(muted)
            if rows.count<=6 {
                ForEach(rows,id:\.symbol) { row in
                    HStack(spacing:10) {
                        StockBadge(symbol:row.symbol,size:35)
                        VStack(alignment:.leading,spacing:3) {
                            Text(row.name).font(.system(size:16,weight:.bold))
                            Text(row.symbol).font(.system(size:12)).foregroundStyle(muted)
                        }
                        Spacer()
                        VStack(alignment:.trailing,spacing:3) {
                            Text(row.value).font(.system(size:18,weight:.bold)).foregroundStyle(row.positive == false ? Ink.down : Ink.up)
                            if let price=row.price { Text(price).font(.system(size:12)).foregroundStyle(muted) }
                        }
                    }.padding(.vertical,8)
                    line
                }
            } else {
                Grid(horizontalSpacing:8,verticalSpacing:8) {
                    ForEach(Array(stride(from:0,to:rows.count,by:2)),id:\.self) { start in
                        GridRow {
                            ForEach(0..<2) { offset in
                                if start+offset < rows.count {
                                    let row=rows[start+offset]
                        HStack(spacing:6) {
                            StockBadge(symbol:row.symbol,size:27)
                            Text(row.symbol).font(.system(size:13,weight:.bold))
                            Spacer(minLength:0)
                            Text(row.value).font(.system(size:13,weight:.semibold)).foregroundStyle(row.positive == false ? Ink.down : Ink.up)
                        }.padding(9).frame(maxWidth:.infinity).background(card,in:RoundedRectangle(cornerRadius:10))
                                } else {
                                    Color.clear.frame(maxWidth:.infinity)
                                }
                            }
                        }
                    }
                }
            }
            line
            HStack {
                Text("浪理财 · MyPicks Watchlist")
                Spacer()
                Text("行情数据仅供参考")
            }.font(.system(size:11)).foregroundStyle(muted)
        }.padding(36).frame(width:540,alignment:.leading).foregroundStyle(fg)
            .background(LinearGradient(colors:dark ? [Color(white:0.07),Color(white:0.04)] :
                [Color(red:0.98,green:0.97,blue:0.95),Color(red:0.94,green:0.91,blue:0.88)],startPoint:.top,endPoint:.bottom))
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
