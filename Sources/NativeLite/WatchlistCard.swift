import SwiftUI
import AppKit

enum WatchlistElapsed {
    static func label(start:Date?,now:Date) -> String {
        guard let start, start.timeIntervalSince1970>0, start<=now else { return "" }
        return "（\(Int(now.timeIntervalSince(start)/86_400))d）"
    }
}
/// The single-pick artwork includes the other return period as a separate row.
enum WatchlistShareComparison {
    /// Android rounds session change to four decimal places before ranking.
    /// Since-added returns retain their full precision until display.
    static func rate(price:Decimal?,base:Decimal?,sinceAdded:Bool) -> Decimal? {
        guard let price, let base, price>0, base>0 else { return nil }
        var result=(price-base)*100/base
        if !sinceAdded {
            var rounded=Decimal.zero
            NSDecimalRound(&rounded,&result,4,.plain)
            return rounded
        }
        return result
    }
    static func secondary(sinceAdded:Bool,price:Decimal?,reference:Decimal?,previousClose:Decimal?,
                          held:Bool,session:String?) -> (label:String,value:String)? {
        guard let price, price>0, let base=sinceAdded ? previousClose : reference, base>0 else { return nil }
        guard let value=rate(price:price,base:base,sinceAdded:!sinceAdded) else { return nil }
        let label=sinceAdded ? (session.map {$0+"涨跌"} ?? "今日涨跌") : (held ? "开仓至今" : "加入至今")
        return (label,WatchlistArtwork.formattedDecimalRate(value))
    }
}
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
    /// Hit-test the dragged card's centre against the original layout slots.
    static func target(visible:[String], frames:[String:CGRect], source:String,
                       translation:CGSize, grid:Bool, fallback:String) -> String {
        guard let frame=frames[source] else { return fallback }
        let point=CGPoint(x:frame.midX+(grid ? translation.width : 0),y:frame.midY+translation.height)
        for symbol in visible {
            if let slot=frames[symbol], slot.contains(point) { return symbol }
        }
        if let first=visible.first, let slot=frames[first], point.y<slot.minY { return first }
        if let last=visible.last, let slot=frames[last], point.y>slot.maxY { return last }
        return fallback
    }
    static func offset(for symbol:String, visible:[String], frames:[String:CGRect],
                       source:String, target:String, translation:CGSize, grid:Bool) -> CGSize {
        if symbol==source { return CGSize(width:grid ? translation.width : 0,height:translation.height) }
        let preview=moved(visible,from:source,to:target)
        guard let slot=preview.firstIndex(of:symbol), let old=frames[symbol],
              let new=frames[visible[slot]] else { return .zero }
        return CGSize(width:new.minX-old.minX,height:new.minY-old.minY)
    }
}

private struct WatchSlotFrames:PreferenceKey {
    static let defaultValue:[String:CGRect]=[:]
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]) {
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}
private struct WatchReorderDrag {
    let source:String
    var target:String
    var translation:CGSize = .zero
    var start:CGPoint?
}
private let watchReorderSpace="watchlist-reorder"

enum WatchPressPolicy {
    static let duration=0.32
    static let slop:CGFloat=10
    enum Action:Equatable { case detail, menu, reorder, none }
    static func action(longPress:Bool,distance:CGFloat=0,changedSlot:Bool=false,cancelled:Bool=false,
                       dragging:Bool=false,recentLongPress:Bool=false) -> Action {
        guard !cancelled else { return .none }
        if longPress {
            if changedSlot { return .reorder }
            return distance<slop ? .menu : .none
        }
        return dragging || recentLongPress ? .none : .detail
    }
}

/// Tracks one mouse press in window coordinates. Long presses consume the click.
struct WatchPointerTracker {
    enum Event:Equatable { case none, click, begin, move, finish, cancel }
    private enum State { case idle, pressed(CGPoint), dragging, cancelled }
    private var state:State = .idle
    mutating func down(at point:CGPoint) { state = .pressed(point) }
    mutating func hold(at point:CGPoint) -> Event {
        guard case .pressed(let start)=state else { return .none }
        guard hypot(point.x-start.x,point.y-start.y)<=WatchPressPolicy.slop else {
            state = .cancelled; return .none
        }
        state = .dragging
        return .begin
    }
    mutating func move(to point:CGPoint) -> Event {
        switch state {
        case .pressed(let start):
            if hypot(point.x-start.x,point.y-start.y)>WatchPressPolicy.slop { state = .cancelled; return .cancel }
            return .none
        case .dragging: return .move
        default: return .none
        }
    }
    mutating func up(at point:CGPoint) -> Event {
        let previous=state
        state = .idle
        switch previous {
        case .pressed(let start):
            return hypot(point.x-start.x,point.y-start.y)<=WatchPressPolicy.slop ? .click : .none
        case .dragging: return .finish
        default: return .none
        }
    }
    mutating func cancel() -> Event {
        defer { state = .idle }
        if case .dragging=state { return .cancel }
        return .none
    }
}

private struct WatchPressSurface:NSViewRepresentable {
    var label:String
    var click:()->Void
    var begin:(CGPoint)->Void
    var move:(CGPoint)->Void
    var finish:(CGPoint)->Void
    var cancel:()->Void
    var menu:()->Void
    final class Surface:NSView {
        var callbacks:WatchPressSurface?
        private var tracker=WatchPointerTracker()
        private var timer:Timer?
        private var lastPoint:CGPoint?
        override var acceptsFirstResponder:Bool { true }
        override func accessibilityPerformPress() -> Bool {
            guard let callbacks else { return false }
            callbacks.click()
            return true
        }
        override func keyDown(with event:NSEvent) {
            if [36,49,76].contains(event.keyCode) { _=accessibilityPerformPress() }
            else { super.keyDown(with:event) }
        }
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func mouseDown(with event:NSEvent) {
            timer?.invalidate()
            lastPoint=event.locationInWindow
            tracker.down(at:event.locationInWindow)
            let timer=Timer(timeInterval:WatchPressPolicy.duration,repeats:false) { [weak self] _ in
                Task { @MainActor in self?.held() }
            }
            self.timer=timer
            RunLoop.main.add(timer,forMode:.common)
            RunLoop.main.add(timer,forMode:.eventTracking)
        }
        private func held() {
            guard window != nil, let point=lastPoint else { return }
            if tracker.hold(at:point) == .begin { callbacks?.begin(point) }
        }
        override func mouseDragged(with event:NSEvent) {
            lastPoint=event.locationInWindow
            let result=tracker.move(to:event.locationInWindow)
            if result == .move { callbacks?.move(event.locationInWindow) }
            else if result == .cancel { timer?.invalidate() }
        }
        override func mouseUp(with event:NSEvent) {
            timer?.invalidate(); timer=nil
            lastPoint=nil
            switch tracker.up(at:event.locationInWindow) {
            case .click: callbacks?.click()
            case .finish: callbacks?.finish(event.locationInWindow)
            default: break
            }
        }
        override func rightMouseDown(with event:NSEvent) { callbacks?.menu() }
        func stop() {
            timer?.invalidate(); timer=nil
            lastPoint=nil
            if tracker.cancel() == .cancel { callbacks?.cancel() }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window==nil { stop() }
        }
    }
    func makeNSView(context:Context) -> Surface {
        let view=Surface()
        view.callbacks=self
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.setAccessibilityLabel(label)
        return view
    }
    func updateNSView(_ view:Surface,context:Context) {
        view.callbacks=self
        view.setAccessibilityLabel(label)
    }
    static func dismantleNSView(_ view:Surface,coordinator:()) { view.stop(); view.callbacks=nil }
}

/// Scroll speed in points per tick, measured from the viewport's top edge.
enum WatchDragScrollPolicy {
    static func step(y:CGFloat,height:CGFloat) -> CGFloat {
        guard height>0, y.isFinite, height.isFinite else { return 0 }
        if y<=0 { return -9 }
        if y>=height { return 9 }
        let edge=min(64,height/3)
        guard edge>0 else { return 0 }
        if y<edge { return -max(1,9*(edge-y)/edge) }
        if y>height-edge { return max(1,9*(y-(height-edge))/edge) }
        return 0
    }
}

/// Locates the enclosing SwiftUI scroll view through the local view hierarchy.
/// No event monitor is installed. The timer exists only during a drag.
@MainActor final class WatchDragScroll:ObservableObject {
    weak var probe:NSView?
    private var timer:Timer?
    private var moved:((CGPoint)->Void)?
    private var pointer:CGPoint?
    func start(at point:CGPoint,moved:@escaping (CGPoint)->Void) {
        pointer=point
        self.moved=moved
        guard timer==nil else { return }
        let timer=Timer(timeInterval:1.0/60.0,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        self.timer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func stop() {
        timer?.invalidate()
        timer=nil
        moved=nil
        pointer=nil
    }
    func updatePointer(_ point:CGPoint) { pointer=point }
    private func tick() {
        guard let probe, probe.window != nil, let pointer else { stop(); return }
        if let point=scroll(atWindowPoint:pointer) { moved?(point) }
    }
    func scroll(atWindowPoint pointer:CGPoint) -> CGPoint? {
        guard let probe, let window=probe.window, let scroll=probe.enclosingScrollView,
              scroll.documentView != nil, window === scroll.window else { return nil }
        let clip=scroll.contentView
        let local=clip.convert(pointer,from:nil)
        let bounds=clip.bounds
        guard local.x>=bounds.minX, local.x<=bounds.maxX else { return nil }
        let y=clip.isFlipped ? local.y-bounds.minY : bounds.maxY-local.y
        let step=WatchDragScrollPolicy.step(y:y,height:bounds.height)
        guard step != 0 else { return nil }
        var proposed=bounds
        proposed.origin.y += clip.isFlipped ? step : -step
        let constrained=clip.constrainBoundsRect(proposed)
        guard constrained.origin != bounds.origin else { return nil }
        clip.scroll(to:constrained.origin)
        scroll.reflectScrolledClipView(clip)
        // The card's named coordinate space moves with the document.
        // Converting the stationary pointer keeps the dragged card under it.
        return probe.convert(pointer,from:nil)
    }
}

private struct WatchDragScrollProbe:NSViewRepresentable {
    let controller:WatchDragScroll
    final class Probe:NSView {
        override var isFlipped:Bool { true }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
    }
    func makeNSView(context:Context) -> Probe {
        let view=Probe()
        controller.probe=view
        return view
    }
    func updateNSView(_ view:Probe,context:Context) { controller.probe=view }
}

struct WatchlistCard: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    var open:(String)->Void
    var wide:Bool
    @AppStorage("watchlistCompact") private var compact=true
    @State private var filter=0
    @State private var searching=false
    @State private var sharing=false
    @State private var dragging:WatchReorderDrag?
    @State private var slotFrames:[String:CGRect]=[:]
    @StateObject private var dragScroll=WatchDragScroll()
    @State private var actionSymbol:String?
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
                            }.zIndex(rowIsDragged(i) ? 2 : 0)
                            if i+2<visible.count { Divider() }
                        }
                    } else {
                        tableHeader
                        Divider()
                        ForEach(visible,id:\.self) { s in
                            item(s)
                                .zIndex(dragging?.source == s ? 2 : 0)
                            if s != visible.last { Divider().padding(.leading,12) }
                        }
                    }
                }.background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            } else if wide && visible.count >= 2 {
                VStack(spacing:10) {
                    ForEach(Array(stride(from:0,to:visible.count,by:2)),id:\.self) { i in
                        EqualHeightColumns(spacing:10) {
                            item(visible[i])
                            if i+1<visible.count { item(visible[i+1]) } else { Color.clear }
                        }.zIndex(rowIsDragged(i) ? 2 : 0)
                    }
                }
            } else {
                VStack(spacing:10) {
                    ForEach(visible,id:\.self) { s in item(s).zIndex(dragging?.source == s ? 2 : 0) }
                }
            }
        }.foregroundStyle(Ink.text).padding(16).frame(maxWidth:.infinity,alignment:.leading).surface()
            .coordinateSpace(name:watchReorderSpace)
            .background { WatchDragScrollProbe(controller:dragScroll).allowsHitTesting(false) }
            .onPreferenceChange(WatchSlotFrames.self) { frames in
                if dragging != nil { slotFrames.merge(frames,uniquingKeysWith:{_,new in new}) }
                else { slotFrames=frames }
            }
            .windowSheet(isPresented:$searching,width:500,height:600) { WatchSearchPage().environmentObject(store) }
            .windowSheet(isPresented:$sharing,width:380,height:260) {
                WindowChoiceContent(title:"选择分享自选口径",actions:[
                    ("加入至今表现",{ sharing=false; share(true) }),
                    ("最新行情涨跌",{ sharing=false; share(false) }),
                    ("取消",{ sharing=false })
                ])
            }
            .windowSheet(isPresented:Binding(get:{actionSymbol != nil},set:{if !$0 { actionSymbol=nil }}),
                         width:380,height:WindowChoiceLayout.preferredHeight(
                            actionCount:actionSymbol.map {actions(for:$0).count} ?? 3)) {
                if let symbol=actionSymbol {
                    WindowChoiceContent(title:name(symbol)+" · "+symbol,actions:actions(for:symbol))
                }
            }
            .windowSheet(isPresented:Binding(get:{shareFeedback != nil},set:{if !$0 { shareFeedback=nil }}),width:380,height:190) {
                WindowNoticeContent(title:shareFeedback ?? "",message:"",actions:[("好",{ shareFeedback=nil })])
            }
            .onDisappear { dragScroll.stop(); dragging=nil }
    }
    private func rowIsDragged(_ index:Int) -> Bool {
        guard let source=dragging?.source, let i=visible.firstIndex(of:source) else { return false }
        return i==index || i==index+1
    }
    private func actions(for symbol:String) -> [(String,()->Void)] {
        var result:[(String,()->Void)]=[
            ("查看行情详情",{ actionSymbol=nil; open(symbol) }),
            ("分享自选标的",{ actionSymbol=nil; shareSingle(symbol) })
        ]
        if store.advanced && currencyForSymbol(symbol) == .usd {
            result.append((store.isRowRegular(symbol) ? "使用智能时段" : "只看盘中",{
                actionSymbol=nil; store.setWatchRegular(symbol)
            }))
        }
        result.append(("移出 MyPicks Watchlist",{ actionSymbol=nil; store.toggleWatch(symbol) }))
        result.append(("取消",{ actionSymbol=nil }))
        return result
    }
    private func empty(_ text:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(text).font(.system(size:13,weight:.medium)).foregroundStyle(Ink.muted)
                .frame(maxWidth:.infinity,minHeight:66).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain)
    }
    private var tableHeader:some View {
        CompactTrendColumns {
            Text("标的名称").frame(maxWidth:.infinity,alignment:.leading)
            Text("分时走势").frame(maxWidth:.infinity)
            Text("最新 / 涨跌").frame(maxWidth:.infinity,alignment:.trailing)
        }.font(.system(size:10)).foregroundStyle(Ink.muted).padding(.horizontal,12).padding(.vertical,9)
            .frame(maxWidth:.infinity)
    }
    private func rowQuote(_ s:String) -> Quote? {
        store.rowDisplayQuote(s,regularOnly:store.isRowRegular(s))
    }
    private func name(_ s:String) -> String {
        let n=store.data.watchRecords?[s]?.name
        return n != nil && n != s ? n! : store.state.holdings.first(where:{$0.symbol == s})?.name ?? rowQuote(s)?.name ?? s
    }
    private func change(_ s:String) -> Decimal? {
        guard let q=rowQuote(s), let base=q.previousClose, base>0 else { return nil }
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
        return WatchlistElapsed.label(start:start,now:Date())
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
        guard let q=rowQuote(s), let base=store.watchReference(s), base>0 else { return "—" }
        return signedPercent(q.price-base,base)
    }
    private func changeText(_ s:String) -> String {
        guard let d=change(s), let base=rowQuote(s)?.previousClose else { return "—" }
        return signedPercent(d,base)
    }
    private func item(_ s:String) -> some View {
        let q=rowQuote(s)
        let d=change(s)
        let identity=HStack(spacing:8) {
            StockBadge(symbol:s,size:30)
            VStack(alignment:.leading,spacing:2) {
                Text(name(s)).font(.system(size:14,weight:.semibold)).lineLimit(1).truncationMode(.tail)
                HStack(spacing:4) {
                    Text(s).font(.system(size:10)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.tail)
                    if held.contains(s) { Image(systemName:"briefcase.fill").font(.system(size:9)).foregroundStyle(Ink.muted).help("已持仓") }
                    if let kind=store.compactSession(s,regularOnly:store.isRowRegular(s)) {
                        SessionBadge(kind:kind,bare:true)
                            .help(rowQuote(s)?.vendor ?? kind.rawValue)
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
                .background(Ink.changeBadge(d),in:RoundedRectangle(cornerRadius:6))
        }
        return itemContent(s,identity:identity,latest:latest,quote:q,delta:d)
            .scaleEffect(dragging?.source == s ? (compact ? 1.015 : 1.03) : 1)
            .shadow(color:dragging?.source == s ? .black.opacity(0.22) : .clear,radius:8,y:3)
            .offset(dragOffset(s))
            .animation(.easeOut(duration:0.17),value:dragging?.source == s ? nil : dragging?.target)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key:WatchSlotFrames.self,
                        value:[s:geometry.frame(in:.named(watchReorderSpace))])
                }
            }
            .contentShape(Rectangle())
            .zIndex(dragging?.source == s ? 2 : 0)
    }
    @ViewBuilder private func itemContent(_ s:String,identity:some View,latest:some View,
                                          quote q:Quote?,delta d:Decimal?) -> some View {
            if compact {
                interactive(CompactTrendColumns {
                    identity
                    MiniTrend(symbol:s,preview:store.preview,
                        reference:q?.previousClose.map { NSDecimalNumber(decimal:$0).doubleValue },revision:q?.sourceTime)
                    latest.frame(maxWidth:.infinity,alignment:.trailing)
                }.padding(.horizontal,12).padding(.vertical,8).frame(maxWidth:.infinity,minHeight:66),s)
            } else {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        interactive(identity,s)
                        QuoteSessionControl(symbol:s,regular:store.isRowRegular(s)) { store.setWatchRegular(s) }
                    }
                    interactive(HStack(alignment:.bottom) {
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
                    },s)
                    if let label=store.nightRowLabel(s,regularOnly:store.isRowRegular(s)) {
                        Text(label).font(.system(size:11)).foregroundStyle(Ink.muted)
                    }
                    HoldingChart(symbol:s,currency:currencyForSymbol(s),
                                 average:held.contains(s) ? store.watchReference(s) : nil)
                    interactive(HStack {
                        Text((held.contains(s) ? "开仓价 " : "加入时价 ") + (store.watchReference(s).map { money($0,currencyForSymbol(s)) } ?? "—"))
                        Spacer(minLength:4)
                        Text((held.contains(s) ? "开仓至今" : "加入至今") + elapsed(s) + "  " + since(s))
                            .foregroundStyle(q.flatMap { quote in store.watchReference(s).map { Ink.movement(quote.price-$0) } } ?? Ink.muted)
                    }.font(.system(size:11)).foregroundStyle(Ink.muted),s)
                }.padding(13).frame(maxWidth:.infinity,maxHeight:wide ? .infinity : nil,alignment:.topLeading)
                    .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
                    .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            }
    }
    private func dragOffset(_ symbol:String) -> CGSize {
        guard let dragging else { return .zero }
        return WatchlistOrdering.offset(for:symbol,visible:visible,frames:slotFrames,source:dragging.source,
            target:dragging.target,translation:dragging.translation,grid:wide && visible.count>=2)
    }
    private func updateDrag(_ symbol:String,location:CGPoint) {
        guard var current=dragging, current.source==symbol, let start=current.start else { return }
        current.translation=CGSize(width:location.x-start.x,height:location.y-start.y)
        let target=WatchlistOrdering.target(visible:visible,frames:slotFrames,source:symbol,
            translation:current.translation,grid:wide && visible.count>=2,fallback:current.target)
        if target != current.target {
            current.target=target
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
        }
        dragging=current
    }
    private func interactive<V:View>(_ view:V,_ symbol:String) -> some View {
        view.overlay {
            WatchPressSurface(label:name(symbol)+" · "+symbol,click:{ open(symbol) },begin:{ point in
                guard dragging==nil, let probe=dragScroll.probe else { return }
                let start=probe.convert(point,from:nil)
                dragging=WatchReorderDrag(source:symbol,target:symbol,start:start)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic,performanceTime:.now)
                dragScroll.start(at:point) { location in updateDrag(symbol,location:location) }
            },move:{ point in
                dragScroll.updatePointer(point)
                if let probe=dragScroll.probe { updateDrag(symbol,location:probe.convert(point,from:nil)) }
            },finish:{ point in
                if let probe=dragScroll.probe { updateDrag(symbol,location:probe.convert(point,from:nil)) }
                finishDrag(symbol)
            },cancel:{
                dragScroll.stop()
                if dragging?.source==symbol { dragging=nil }
            },menu:{ actionSymbol=symbol })
        }
    }
    private func finishDrag(_ symbol:String) {
        dragScroll.stop()
        guard let current=dragging, current.source==symbol else { return }
        let distance=hypot(current.translation.width,current.translation.height)
        switch WatchPressPolicy.action(longPress:true,distance:distance,changedSlot:current.target != current.source) {
        case .reorder:
            store.reorderWatch(visible:WatchlistOrdering.moved(visible,from:current.source,to:current.target))
        case .menu: actionSymbol=symbol
        default: break
        }
        dragging=nil
    }
    private func shareSingle(_ s:String) {
        guard let q=rowQuote(s), q.price>0 else { shareFeedback="暂无可用行情"; return }
        let currency=currencyForSymbol(s), isHeld=held.contains(s)
        let reference=store.watchReference(s)
        let hasReference=reference.map {$0>0} == true
        guard hasReference || (q.previousClose.map {$0>0} == true) else { shareFeedback="暂无可用基准价"; return }
        let cost=(hasReference ? reference : q.previousClose).map {quoteMoney($0,currency)}
        let price=quoteMoney(q.price,currency)
        let days=elapsed(s)
        let cleanDays=days.isEmpty ? nil : String(days.dropFirst().dropLast()).replacingOccurrences(of:"d",with:"天")
        let title=hasReference ? (isHeld ? "开仓至今涨跌幅" : "加入至今涨跌幅") : "最新涨跌幅"
        let rateTitle=title+(hasReference ? cleanDays.map {" · "+(isHeld ? "已开仓 " : "已加入 ")+$0} ?? "" : "")
        let session=store.compactSession(s,regularOnly:store.isRowRegular(s))?.rawValue
        let secondary=WatchlistShareComparison.secondary(sinceAdded:hasReference,price:q.price,reference:reference,
            previousClose:q.previousClose,held:isHeld,session:session)
        let ok=copyArtwork(ReturnArtwork(title:name(s),rate:hasReference ? since(s) : changeText(s),symbol:s,
            amount:secondary?.value,cost:cost,price:price,
            rateTitle:rateTitle,amountLabel:secondary?.label ?? "变动金额",dark:scheme == .dark,sample:store.preview,footerLabel:"MyPicks Watchlist",
            costLabel:hasReference ? (isHeld ? "开仓价" : "加入时价") : "昨收",
            sessionLabel:session))
        shareFeedback=ok ? "已复制 · ⌘V" : "复制失败"
    }
    private func share(_ sinceAdded:Bool) {
        let held=Set(store.state.holdings.map(\.symbol))
        let rows=visible.map { s in
            let q=rowQuote(s), session=store.compactSession(s,regularOnly:store.isRowRegular(s))?.rawValue
            let reference=sinceAdded ? store.watchReference(s) : q?.previousClose
            let label=sinceAdded ? (held.contains(s) ? "开仓价" : "加入时价") : (session == nil ? "昨收" : "基准价")
            let days=elapsed(s)
            let dayLabel=days.isEmpty ? nil : String(days.dropFirst().dropLast()).replacingOccurrences(of:"d",with:"天")
            let rawRate=WatchlistShareComparison.rate(price:q?.price,base:reference,sinceAdded:sinceAdded)
            return WatchArtworkRow(symbol:s,name:name(s),value:rawRate.map {WatchlistArtwork.formattedDecimalRate($0)} ?? "—",
                price:q.map { quoteMoney($0.price,currencyForSymbol(s)) },
                positive:sinceAdded ? rowQuote(s).flatMap { q in store.watchReference(s).map { q.price >= $0 } } : change(s).map { $0 >= 0 },
                held:held.contains(s),refLabel:label,reference:reference.map {quoteMoney($0,currencyForSymbol(s))},
                daysLabel:sinceAdded ? dayLabel : nil,sessionLabel:session,rawRate:rawRate)
        }
        if rows.count == 1,let row=rows.first,row.rate != nil {
            let q=rowQuote(row.symbol)
            let reference=sinceAdded ? store.watchReference(row.symbol) : q?.previousClose
            let baseTitle=sinceAdded ? "自选清单 · 加入至今平均涨跌" : "自选清单 · 最新行情平均涨跌"
            let title=baseTitle+(row.daysLabel.map {" · 已加入 "+$0} ?? "")
            let secondary=WatchlistShareComparison.secondary(sinceAdded:sinceAdded,price:q?.price,
                reference:store.watchReference(row.symbol),previousClose:q?.previousClose,
                held:row.held,session:row.sessionLabel)
            let art=ReturnArtwork(title:row.name,rate:row.value,symbol:row.symbol,
                amount:secondary?.value,
                cost:reference.map {quoteMoney($0,currencyForSymbol(row.symbol))},
                price:row.price,rateTitle:title,amountLabel:secondary?.label ?? "变动金额",
                dark:scheme == .dark,sample:store.preview,footerLabel:"MyPicks Watchlist",costLabel:row.refLabel,
                sessionLabel:row.sessionLabel)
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
struct WatchArtworkRow {
    let symbol:String
    let name:String
    let value:String
    let price:String?
    let positive:Bool?
    let held:Bool
    var refLabel:String="昨收"
    var reference:String?=nil
    var daysLabel:String?=nil
    var sessionLabel:String?=nil
    var rawRate:Decimal?=nil
    var decimalRate:Decimal? {
        if let rawRate { return rawRate }
        let normalized=value.replacingOccurrences(of:"%",with:"").replacingOccurrences(of:"−",with:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        return Decimal(string:normalized,locale:Locale(identifier:"en_US_POSIX"))
    }
    var rate:Double? {
        decimalRate.map {NSDecimalNumber(decimal:$0).doubleValue}
    }
}
struct WatchlistShareHeaderLayout {
    let titleMaxWidth:CGFloat
    let badge:CGRect?
    init(title:String,filter:String) {
        let badgeWidth=filter.isEmpty || filter == "全部" ? 0 : ShareCanvas.textWidth(filter,size:20,bold:true)+28
        titleMaxWidth=max(1,936-(badgeWidth>0 ? badgeWidth+16 : 0))
        let titleWidth=min(ShareCanvas.textWidth(title,size:28,bold:true),titleMaxWidth)
        let x=72+titleWidth+16
        badge=badgeWidth>0 && x+badgeWidth<=1008.001 ? CGRect(x:x,y:206,width:badgeWidth,height:32) : nil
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
    static func formattedRate(_ n:Double) -> String {
        guard n.isFinite else { return "—" }
        return (n>0 ? "+" : n<0 ? "−" : "")+String(format:"%.2f%%",abs(n))
    }
    static func formattedDecimalRate(_ n:Decimal) -> String {
        var magnitude=absDecimal(n), rounded=Decimal.zero
        NSDecimalRound(&rounded,&magnitude,2,.plain)
        return (n>0 ? "+" : n<0 ? "−" : "")+String(format:"%.2f%%",NSDecimalNumber(decimal:rounded).doubleValue)
    }
    private func tint(_ row:WatchArtworkRow) -> UInt32 { (row.rate ?? 0)<0 ? down : (row.rate ?? 0)>0 ? up : muted }
    private func rateText(_ row:WatchArtworkRow) -> String { row.decimalRate.map(Self.formattedDecimalRate) ?? "—" }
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
        let title=sinceAdded ? "自选清单 · 加入至今平均涨跌" : "自选清单 · 最新行情平均涨跌"
        let header=WatchlistShareHeaderLayout(title:title,filter:filter)
        let decimalRates=rows.compactMap(\.decimalRate)
        let avg:Decimal? = {
            guard !decimalRates.isEmpty else { return nil }
            var mean=decimalRates.reduce(Decimal.zero,+)/Decimal(decimalRates.count), rounded=Decimal.zero
            NSDecimalRound(&rounded,&mean,4,.plain)
            return rounded
        }()
        let wins=rates.filter {$0>0}.count, losses=rates.filter {$0<0}.count
        let missing=rows.count-rates.count
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,height:height,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ col:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=936) {
                    ShareCanvas.text(c,s,x,y,size,col,bold:bold,align:align,maxWidth:max)
                }
                ShareCanvas.masthead(c,left:72,top:72,logo:60,title:34,white:white,muted:muted,dark:dark)
                t(sample ? "示例预览" : ShareCanvas.stamp(),1008,113,26,muted,false,1,420)
                ShareCanvas.rule(c,72,178,1008,dark)
                t(title,72,232,28,white,true,0,header.titleMaxWidth)
                if let badge=header.badge {
                    c.addPath(CGPath(roundedRect:badge,cornerWidth:11,cornerHeight:11,transform:nil))
                    c.setFillColor(ShareCanvas.color(dark ? 0x2c2f37 : 0xf3ede3)); c.fillPath()
                    t(filter,badge.minX+14,229,20,muted,true,0,badge.width-28)
                }
                if let avg { ShareCanvas.percentage(c,Self.formattedDecimalRate(avg),66,360,128,white,maxWidth:620) }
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
                    c.translateBy(x:540,y:stageTop+196); c.scaleBy(x:1,y:0.36)
                    ShareCanvas.radial(c,.zero,480,[ShareCanvas.color(0xb99b6b,dark ? 46/255.0 : 40/255.0),
                                                   ShareCanvas.color(0xb99b6b,0)])
                    c.restoreGState()
                    c.saveGState()
                    c.translateBy(x:540,y:stageTop+206); c.rotate(by:-4 * .pi/180)
                    c.setLineWidth(3); c.setLineDash(phase:0,lengths:[10,8])
                    c.addEllipse(in:CGRect(x:-420,y:-96,width:840,height:192)); c.replacePathWithStrokedPath(); c.clip()
                    ShareCanvas.gradient(c,CGRect(x:-420,y:-96,width:840,height:192),
                        [ShareCanvas.color(0xb99b6b,0),ShareCanvas.color(0xb99b6b,140/255.0),ShareCanvas.color(0xb99b6b,0)],
                        CGPoint(x:-420,y:0),CGPoint(x:420,y:0))
                    c.restoreGState()
                    if let overflow {
                        let rect=CGRect(x:overflow.x-overflow.d/2,y:overflow.y-overflow.d/2,width:overflow.d,height:overflow.d)
                        let r=overflow.d/2
                        c.setFillColor(ShareCanvas.color(0x000000,dark ? 0.33 : 0.09))
                        c.fillEllipse(in:CGRect(x:overflow.x-r*0.9,y:overflow.y+r*0.85,width:r*1.8,height:r*0.25))
                        c.setFillColor(ShareCanvas.color(dark ? 0x2a2218 : 0x5e4a30))
                        c.fillEllipse(in:rect.offsetBy(dx:0,dy:r*0.1))
                        c.setFillColor(ShareCanvas.color(dark ? 0x2c2f37 : 0xf3ede3)); c.fillEllipse(in:rect)
                        c.saveGState(); c.setStrokeColor(ShareCanvas.color(dark ? 0x8a7656 : 0xb99b6b))
                        c.setLineWidth(2.5); c.setLineDash(phase:0,lengths:[8,6]); c.strokeEllipse(in:rect.insetBy(dx:3,dy:3)); c.restoreGState()
                        let label="+\(ranked.count-5)", size=min(36,max(24,overflow.d*0.27))
                        let font=NSFont.systemFont(ofSize:size,weight:.medium)
                        let width=(label as NSString).size(withAttributes:[.font:font]).width
                        ShareCanvas.number(c,label,overflow.x-width/2,overflow.y+11,size,white,maxWidth:overflow.d*0.72)
                    }
                    for i in spots.indices {
                        let p=spots[i], row=ranked[i], label=rateText(row)
                        let col:UInt32=(row.rate ?? 0)<0 ? down : up
                        let y=p.y+p.d/2+p.d*(18/532)+20
                        let w:CGFloat=i==0 ? max(132,36+CGFloat(label.count)*16) : max(112,28+CGFloat(label.count)*14)
                        let rect=CGRect(x:p.x-w/2,y:y,width:w,height:i==0 ? 44 : 40)
                        c.addPath(CGPath(roundedRect:rect,cornerWidth:22,cornerHeight:22,transform:nil))
                        c.setFillColor(ShareCanvas.color(col,i==0 ? 1 : 0.18)); c.fillPath()
                        ShareCanvas.number(c,label,p.x,y+(i==0 ? 31 : 28),i==0 ? 26 : 23,
                            i==0 ? (dark ? 0x15171b : 0xffffff) : col,align:0.5,maxWidth:w-16)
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
                    t(label,x,cy-(single ? 8 : 6),single ? 29 : 25,white,true,0,single ? 480 : 228)
                    let sub:String
                    if single {
                        sub=row.refLabel+" "+(row.reference ?? "—")+"  ·  现价 "+(row.price ?? "—")
                    } else {
                        let parts=[row.price.map {"现价 "+$0},row.daysLabel,row.sessionLabel].compactMap {$0}
                        sub=parts.isEmpty ? row.symbol : parts.joined(separator:" · ")
                    }
                    ShareCanvas.number(c,sub,x,cy+(single ? 32 : 25),single ? 21 : 19,muted,
                        maxWidth:single ? 470 : 228)
                    if single {
                        let meta=[row.daysLabel,row.sessionLabel].compactMap {$0}.filter {!$0.isEmpty}.joined(separator:" · ")
                        t(meta,792,cy+8,21,muted,false,1,148)
                    }
                    let pw:CGFloat=single ? 176 : 136
                    let right:CGFloat=single ? 988 : 80+CGFloat(col)*468+452-14
                    let rect=CGRect(x:right-pw,y:cy-(single ? 26 : 22),width:pw,height:single ? 52 : 44)
                    c.addPath(CGPath(roundedRect:rect,cornerWidth:22,cornerHeight:22,transform:nil))
                    let flat=row.rate == nil || row.rate == 0
                    let bg:UInt32=flat ? (dark ? 0x2c2f37 : 0xf3ede3) : (row.rate ?? 0)<0
                        ? (dark ? 0x45282a : 0xfbe9e8) : (dark ? 0x1f3a2e : 0xe6f4ec)
                    c.setFillColor(ShareCanvas.color(bg)); c.fillPath()
                    if row.rate == nil {
                        t(single ? "等待行情" : "等待",rect.midX,cy+9,single ? 22 : 20,muted,true,0.5,pw-16)
                    } else {
                        ShareCanvas.number(c,rateText(row),rect.midX,cy+(single ? 10 : 8),single ? 27 : 22,
                            tint(row),align:0.5,maxWidth:pw-16)
                    }
                    if single && i<rows.count-1 { ShareCanvas.rule(c,176,ledgerTop+128+CGFloat(i)*116,988,dark) }
                }
                ShareCanvas.rule(c,72,footer,1008,dark)
                t("行情数据仅供参考",1008,footer+56,23,muted,false,1)
            }.frame(width:540,height:height/2)
            footerBrand
            ArtworkBrandMark(size:30).position(x:51,y:51)
            ForEach([3,4,1,2,0].filter {$0<spots.count},id:\.self) { i in
                ShareCoin(symbol:ranked[i].symbol,diameter:spots[i].d/2,tilt:[-4,-9,8,-14,13][i],dark:dark)
                    .position(x:spots[i].x/2,y:spots[i].y/2)
            }
            ForEach(Array(rows.enumerated()),id:\.offset) { i,row in
                let single=rows.count<=6
                let x:CGFloat=single ? 122 : 122+CGFloat(i%2)*468
                let cy:CGFloat=single ? ledgerTop+70+CGFloat(i)*116 : ledgerTop+72+CGFloat(i/2)*112
                ShareMiniCoin(symbol:row.symbol,diameter:single ? 33 : 24,dark:dark).position(x:x/2,y:cy/2)
            }
        }.frame(width:540,height:height/2)
    }
    private var footerBrand:some View {
        HStack(spacing:4.75) {
            ReturnFooterBadge(kind:.pick,dark:dark).frame(width:14,height:14)
            watchlistTitle("MyPicks Watchlist").font(.system(size:11.5,weight:.bold))
                .foregroundStyle(Color(cgColor:ShareCanvas.color(muted)))
        }.frame(width:468,alignment:.leading).position(x:270,y:footer/2+24)
    }
}
