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
            .windowSheet(isPresented:$searching,width:500,height:600) { WatchSearchPage().environmentObject(store) }
            .windowSheet(isPresented:$sharing,width:380,height:260) {
                WindowChoiceContent(title:"选择分享自选口径",actions:[
                    ("加入至今表现",{ sharing=false; share(true) }),
                    ("最新行情涨跌",{ sharing=false; share(false) }),
                    ("取消",{ sharing=false })
                ])
            }
            .windowSheet(isPresented:Binding(get:{shareFeedback != nil},set:{if !$0 { shareFeedback=nil }}),width:380,height:190) {
                WindowNoticeContent(title:shareFeedback ?? "",message:"",actions:[("好",{ shareFeedback=nil })])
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
        if rows.count == 1,let row=rows.first,row.rate != nil {
            let q=store.watchQuote(row.symbol)
            let reference=sinceAdded ? store.watchReference(row.symbol) : q?.previousClose
            let art=ReturnArtwork(title:row.name,rate:row.value,symbol:row.symbol,
                cost:shareAmounts ? reference.map {money($0,currencyForSymbol(row.symbol))} : nil,
                price:row.price,rateTitle:sinceAdded ? "加入至今表现" : "最新行情涨跌",
                dark:scheme == .dark,sample:store.preview,footerLabel:"MyPicks Watchlist",costLabel:sinceAdded ? "加入价" : "昨收")
            shareFeedback=copyArtwork(art) ? "已复制 · ⌘V" : "复制失败"
            return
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

struct WatchArtworkRow {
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
struct WatchlistArtwork:View {
    let rows:[WatchArtworkRow]
    let sinceAdded:Bool
    let filter:String
    let dark:Bool
    let sample:Bool
    private var white:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var muted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var up:UInt32 { dark ? 0x89d5b4 : 0x12894f }
    private var down:UInt32 { dark ? 0xff938a : 0xcc3b35 }
    private var rates:[Double] { rows.compactMap(\.rate).filter {$0.isFinite} }
    private var ranked:[WatchArtworkRow] {
        rows.enumerated().filter {$0.element.rate?.isFinite == true}.sorted {
            if $0.element.rate != $1.element.rate { return ($0.element.rate ?? 0)>($1.element.rate ?? 0) }
            if $0.element.held != $1.element.held { return $0.element.held }
            return $0.offset<$1.offset
        }.map(\.element)
    }
    private func pct(_ n:Double) -> String { (n>=0 ? "+" : "−")+String(format:"%.2f%%",abs(n)) }
    private func tint(_ row:WatchArtworkRow) -> UInt32 { (row.rate ?? 0)<0 ? down : (row.rate ?? 0)>0 ? up : muted }
    private var stageTop:CGFloat { 420 }
    private var ribbonTop:CGFloat { stageTop+(ranked.isEmpty ? 16 : 420) }
    private var ledgerTop:CGFloat { ribbonTop+74 }
    private var ledgerHeight:CGFloat {
        rows.count<=6 ? CGFloat(rows.count)*116+24 : 48+CGFloat((rows.count+1)/2)*96+CGFloat(max(0,(rows.count+1)/2-1))*16
    }
    private var footer:CGFloat { ledgerTop+ledgerHeight+40 }
    private var height:CGFloat { footer+110 }
    var estimatedHeight:CGFloat { height/2 }
    private struct Place {
        let x:CGFloat, y:CGFloat, d:CGFloat
    }
    private var places:([Place],Place?) {
        let n=min(5,ranked.count)
        guard n>0 else { return ([],nil) }
        let ds=Array([CGFloat(244),194,186,148,142].prefix(n)), rs=ds.map {$0/2}
        var xs=Array(repeating:CGFloat(540),count:n)
        if n>1 { xs[1]=540-(rs[0]+rs[1])*0.88 }
        if n>2 { xs[2]=540+(rs[0]+rs[2])*0.88 }
        if n>3 { xs[3]=xs[1]-(rs[1]+rs[3])*0.88 }
        if n>4 { xs[4]=xs[2]+(rs[2]+rs[4])*0.88 }
        let od=min(ds.last ?? 134,134)
        let ox=(xs.max() ?? 540)+(rs.last ?? 67)*0.88+od/2*0.88
        let overflow=ranked.count>5
        var l=zip(xs,rs).map {$0-$1}.min() ?? 0, r=zip(xs,rs).map {$0+$1}.max() ?? 1080
        if overflow { l=min(l,ox-od/2); r=max(r,ox+od/2) }
        let scale=min(1,968/max(1,r-l)), shift=540-(l+r)/2
        func x(_ v:CGFloat) -> CGFloat { 540+(v+shift-540)*scale }
        let ys:[CGFloat]=[196,184,182,164,162]
        return (xs.indices.map {Place(x:x(xs[$0]),y:stageTop+ys[$0],d:ds[$0]*scale)},
                overflow ? Place(x:x(ox),y:stageTop+162,d:od*scale) : nil)
    }
    var body:some View {
        let (spots,overflow)=places
        let avg=rates.isEmpty ? nil : rates.reduce(0,+)/Double(rates.count)
        let wins=rates.filter {$0>0}.count, losses=rates.filter {$0<0}.count
        let missing=rows.count-rates.count
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,height:height,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ col:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=936) {
                    ShareCanvas.text(c,s,x,y,size,col,bold:bold,align:align,maxWidth:max)
                }
                t("浪理财",140,113,34,white,true); t("Langlicai",260,112,25,muted,true)
                t(sample ? "示例预览" : ShareCanvas.stamp(),1008,113,26,muted,false,1,420)
                ShareCanvas.rule(c,72,178,1008,dark)
                if let avg { ShareCanvas.percentage(c,pct(avg),66,360,128,white,maxWidth:620) }
                else { ShareCanvas.number(c,"—",66,360,128,white,maxWidth:620) }
                let pill=CGPath(roundedRect:CGRect(x:720,y:292,width:288,height:58),cornerWidth:29,cornerHeight:29,transform:nil)
                c.addPath(pill); c.setFillColor(ShareCanvas.color(white,0.08)); c.fillPath()
                for (x,col) in [(CGFloat(750),up),(848,down)] {
                    c.setFillColor(ShareCanvas.color(col)); c.fillEllipse(in:CGRect(x:x-7,y:314,width:14,height:14))
                }
                t("\(wins) 涨",766,330,24,white,true,0,90); t("\(losses) 跌",864,330,24,white,true,0,90)
                t("\(rows.count) 只",986,330,24,muted,false,1,80)
                t("等权统计 · 实时同步自选",74,404,23,muted)
                if !ranked.isEmpty {
                    c.saveGState()
                    c.translateBy(x:540,y:stageTop+206); c.rotate(by:-4 * .pi/180)
                    c.setStrokeColor(ShareCanvas.color(0xb99b6b,0.5)); c.setLineWidth(3); c.setLineDash(phase:0,lengths:[10,8])
                    c.strokeEllipse(in:CGRect(x:-420,y:-96,width:840,height:192)); c.restoreGState()
                    if let overflow {
                        let rect=CGRect(x:overflow.x-overflow.d/2,y:overflow.y-overflow.d/2,width:overflow.d,height:overflow.d)
                        c.setFillColor(ShareCanvas.color(dark ? 0x2c2f37 : 0xf3ede3)); c.fillEllipse(in:rect)
                        t("+\(ranked.count-5)",overflow.x,overflow.y+10,30,white,true,0.5,overflow.d*0.75)
                    }
                    for i in spots.indices {
                        let p=spots[i], row=ranked[i], label=row.value
                        let y=p.y+p.d/2+p.d*(18/532)+20
                        let w:CGFloat=i==0 ? max(132,36+CGFloat(label.count)*16) : max(112,28+CGFloat(label.count)*14)
                        let rect=CGRect(x:p.x-w/2,y:y,width:w,height:i==0 ? 44 : 40)
                        c.addPath(CGPath(roundedRect:rect,cornerWidth:22,cornerHeight:22,transform:nil))
                        c.setFillColor(ShareCanvas.color(tint(row),i==0 ? 1 : 0.18)); c.fillPath()
                        t(label,p.x,y+(i==0 ? 31 : 28),i==0 ? 26 : 23,i==0 ? (dark ? 0x15171b : 0xffffff) : tint(row),false,0.5,w-16)
                    }
                }
                t("表现分布",74,ribbonTop+24,24,muted,true)
                t(missing>0 ? "\(missing) 只等待行情" : "上涨 \(wins) · 下跌 \(losses)",1006,ribbonTop+24,22,muted,false,1)
                let flat=rates.count-wins-losses
                let segments=[(wins,up),(flat,muted),(losses,down)].filter {$0.0>0}
                var bx:CGFloat=72
                let span:CGFloat=936-(missing>0 ? 56 : 0)-CGFloat(max(0,segments.count-1))*6
                for (count,col) in segments {
                    let w=span*CGFloat(count)/CGFloat(max(1,rates.count))
                    c.setFillColor(ShareCanvas.color(col)); c.addPath(CGPath(roundedRect:CGRect(x:bx,y:ribbonTop+44,width:w,height:14),cornerWidth:7,cornerHeight:7,transform:nil)); c.fillPath()
                    bx+=w+6
                }
                if missing>0 {
                    c.setStrokeColor(ShareCanvas.color(muted,0.6)); c.setLineWidth(4); c.setLineDash(phase:0,lengths:[8,6])
                    c.move(to:CGPoint(x:bx,y:ribbonTop+51)); c.addLine(to:CGPoint(x:1008,y:ribbonTop+51)); c.strokePath(); c.setLineDash(phase:0,lengths:[])
                }
                ShareCanvas.card(c,CGRect(x:56,y:ledgerTop,width:968,height:ledgerHeight),32,dark)
                for (i,row) in rows.enumerated() {
                    let single=rows.count<=6
                    let col=i%2, r=i/2
                    let x:CGFloat=single ? 176 : 160+CGFloat(col)*468
                    let cy:CGFloat=single ? ledgerTop+70+CGFloat(i)*116 : ledgerTop+72+CGFloat(r)*112
                    let label=row.name == row.symbol || row.name.isEmpty ? row.symbol : row.name+" ("+row.symbol+")"
                    if !single {
                        let left=80+CGFloat(col)*468, top=ledgerTop+24+CGFloat(r)*112
                        c.addPath(CGPath(roundedRect:CGRect(x:left,y:top,width:452,height:96),cornerWidth:20,cornerHeight:20,transform:nil))
                        c.setFillColor(ShareCanvas.color(white,0.06)); c.fillPath()
                    }
                    t(label,x,cy-(single ? 8 : 6),single ? 29 : 25,white,true,0,single ? 470 : 218)
                    let sub=row.price.map {"现价 "+$0} ?? row.symbol
                    t(sub,x,cy+(single ? 32 : 25),single ? 21 : 19,muted,false,0,single ? 470 : 218)
                    let pw:CGFloat=single ? 176 : 136
                    let right:CGFloat=single ? 988 : 80+CGFloat(col)*468+452-14
                    let rect=CGRect(x:right-pw,y:cy-(single ? 26 : 22),width:pw,height:single ? 52 : 44)
                    c.addPath(CGPath(roundedRect:rect,cornerWidth:22,cornerHeight:22,transform:nil))
                    c.setFillColor(ShareCanvas.color(tint(row),0.15)); c.fillPath()
                    t(row.rate == nil ? (single ? "等待行情" : "等待") : row.value,rect.midX,cy+9,single ? 27 : 22,tint(row),false,0.5,pw-16)
                    if single && i<rows.count-1 { ShareCanvas.rule(c,176,ledgerTop+128+CGFloat(i)*116,988,dark) }
                }
                ShareCanvas.rule(c,72,footer,1008,dark)
                t("MyPicks Watchlist",112,footer+56,23,muted,true)
                t("行情数据仅供参考",1008,footer+56,23,muted,false,1)
            }.frame(width:540,height:height/2)
            ArtworkBrandMark(size:30).position(x:51,y:51)
            HStack(spacing:5) {
                Image(systemName:"sparkle").font(.system(size:12,weight:.bold))
                    .frame(width:18,height:18).foregroundStyle(dark ? Color(white:0.12) : .white)
                    .background(dark ? Color(white:0.95) : Color(white:0.12),in:RoundedRectangle(cornerRadius:4))
                watchlistTitle("MyPicks Watchlist").font(.system(size:13.5,weight:.bold))
                Rectangle().fill(Color.gray.opacity(0.4)).frame(width:1,height:13)
                Text(sinceAdded ? "自选清单 · 加入至今平均涨跌" : "自选清单 · 最新行情平均涨跌")
                    .font(.system(size:12.7,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                if filter != "全部" {
                    Text(filter).font(.system(size:10,weight:.bold)).padding(.horizontal,7).padding(.vertical,3)
                        .background(Ink.pill,in:RoundedRectangle(cornerRadius:5))
                }
            }.foregroundStyle(dark ? Color(white:0.95) : Color(white:0.12))
                .frame(width:468,height:20,alignment:.leading).position(x:270,y:111)
            ForEach([3,4,1,2,0].filter {$0<spots.count},id:\.self) { i in
                ShareCoin(symbol:ranked[i].symbol,diameter:spots[i].d/2,tilt:[-4,-9,8,-14,13][i])
                    .position(x:spots[i].x/2,y:spots[i].y/2)
            }
            ForEach(Array(rows.enumerated()),id:\.offset) { i,row in
                let single=rows.count<=6
                let x:CGFloat=single ? 122 : 122+CGFloat(i%2)*468
                let cy:CGFloat=single ? ledgerTop+70+CGFloat(i)*116 : ledgerTop+72+CGFloat(i/2)*112
                ShareCoin(symbol:row.symbol,diameter:single ? 33 : 24,tilt:0).position(x:x/2,y:cy/2)
            }
        }.frame(width:540,height:height/2)
    }
}
