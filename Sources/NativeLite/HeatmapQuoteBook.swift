import SwiftUI
import Combine

/// Determines whether a smart mark belongs to the session currently being shown.
/// An inherited mark keeps its original timestamp and is explicitly identified.
enum HeatmapQuoteValidity {
    enum Disposition:Equatable {
        case live
        case inherited(String)
    }
    static func disposition(_ quote:Quote,now:Date) -> Disposition? {
        HeatmapSelectionClock(now:now).disposition(quote)
    }
    static func validRegular(_ quote:Quote,now:Date) -> Bool {
        !isSmartSource(quote) && quote.price>0 && quote.sourceTime<=now &&
            quote.sourceTime > .distantPast.addingTimeInterval(86400)
    }
    static func isSmartSource(_ quote:Quote) -> Bool {
        guard let vendor=quote.vendor else { return false }
        return ["TradingView","BOATS","百度股市通","腾讯自选股","东方财富快照",
                "Trade.xyz 标记价","Binance TradFi 标记价","Polymarket 标记价"].contains(vendor)
    }
}

/// Match Android's holding-area rule. Weekend perpetual marks can color
/// tiles, but the real-weekend area uses the last spot price.
enum HeatmapHoldingWeight {
    static func unitPrice(display:Quote?,regular:Quote?,portfolio:Quote?,average:Decimal,realWeekend:Bool) -> Decimal {
        let selected=display.flatMap { quote -> Quote? in
            if realWeekend && quote.vendor?.hasSuffix("标记价")==true { return nil }
            return quote
        }
        return [selected?.price,regular?.price,portfolio?.price,average]
            .compactMap {$0}.first { !$0.isNaN && $0>0 } ?? 0
    }
}

/// One clock evaluation is shared across a batch. Exchange-calendar work is
/// cached by source minute instead of repeated for every ticker.
private final class HeatmapSelectionClock {
    let now:Date
    let phase:ExchangeCalendar.Phase
    let weekend:(Date,Date)?
    private let weekendClose:Date?
    private let calendar=ExchangeCalendar.calendar(.usd)
    private var phases:[Int64:ExchangeCalendar.Phase]=[:]
    init(now:Date,smart:Bool=true) {
        self.now=now
        guard smart else {
            phase = .closed; weekend=nil; weekendClose=nil
            return
        }
        phase=ExchangeCalendar.phase(now)
        weekend=ExchangeCalendar.weekendWindow(now)
        if weekend != nil, let day=ExchangeCalendar.latestClosed(now,.usd) {
            weekendClose=ExchangeCalendar.close(day,.usd)
        } else { weekendClose=nil }
    }
    private func sourcePhase(_ date:Date) -> ExchangeCalendar.Phase {
        let minute=Int64(floor(date.timeIntervalSince1970/60))
        if let value=phases[minute] { return value }
        let value=ExchangeCalendar.phase(date)
        phases[minute]=value
        return value
    }
    func disposition(_ quote:Quote) -> HeatmapQuoteValidity.Disposition? {
        let stamp=quote.sourceTime, age=now.timeIntervalSince(stamp)
        guard quote.price>0, age>=0, stamp > .distantPast.addingTimeInterval(86400) else { return nil }
        if let (start,end)=weekend {
            if stamp>=start && stamp<end && age<=60 { return .live }
            if let close=weekendClose, stamp>=close && stamp<=start.addingTimeInterval(1200),
               (sourcePhase(stamp) == .post || stamp==close), calendar.isDate(stamp,inSameDayAs:close) {
                return .inherited("盘后收盘")
            }
            return nil
        }
        if [.pre,.post,.night].contains(phase), age<=900, sourcePhase(stamp)==phase { return .live }
        if phase == .pre && sourcePhase(stamp) == .night {
            let day=calendar.startOfDay(for:now)
            guard let previous=calendar.date(byAdding:.day,value:-1,to:day) else { return nil }
            let start=ExchangeCalendar.at(previous,minute:1200,currency:.usd)
            let end=ExchangeCalendar.at(day,minute:240,currency:.usd)
            if stamp>=start && stamp<end { return .inherited("夜盘收盘") }
        }
        return nil
    }
}

@MainActor final class HeatmapQuoteBook:@preconcurrency ObservableObject {
    let objectWillChange=ObservableObjectPublisher()
    private struct State {
        var regularQuotes:[String:Quote]=[:]
        var smartQuotes:[String:Quote]=[:]
        var quotes:[String:Quote]=[:]
        var returns:[String:Double]=[:]
        var status=""
        var scope="美股"
        var period="1D"
        var smart=false
        var weights:[String:Double]=[:]
        var positions:[String:Position]=[:]
        var fx:FX?
    }
    private var state=State()
    private var selectionDirty=true
    private var lastSelectionSecond:Int64?
    private var displayMode:String?
    private var readySymbols:Set<String>?
    private var weekendSpots:[String:Quote]=[:]
    private var previewMode=false
    func matchesDisplayMode(_ key:String) -> Bool { displayMode==key }
    // Cache metadata is not published. It survives a tab change without
    // invalidating the rest of the application.
    var cachedRegularScope=""
    var cachedRegularAt:Date?
    private var cachedRegularPreview=false
    func prepareRegularCache(scope:String,preview:Bool) {
        guard cachedRegularScope != scope || cachedRegularPreview != preview else { return }
        cachedRegularScope=scope
        cachedRegularAt=nil
        cachedRegularPreview=preview
        regularQuotes=[:]
    }
    private func notify() { objectWillChange.send() }
    /// Clear colors immediately while retaining regular fundamentals for layout
    /// and as the reference for extended quotes. Only new responses can color
    /// a symbol in the new mode.
    @discardableResult
    func beginDisplayMode(_ key:String,smart:Bool,preview:Bool=false) -> Bool {
        guard displayMode != key else { return false }
        displayMode=key
        readySymbols=[]
        previewMode=preview
        notify()
        state.smart=smart
        state.smartQuotes=[:]
        weekendSpots=[:]
        state.quotes=[:]
        state.returns=[:]
        selectionDirty=true
        lastSelectionSecond=nil
        return true
    }
    private func regularCanColor(_ symbol:String,clock:HeatmapSelectionClock) -> Bool {
        if previewMode { return true }
        guard state.smart, currencyForSymbol(symbol) == .usd else { return true }
        return clock.weekend == nil && (clock.phase == .regular || clock.phase == .closed)
    }
    private func isReady(_ symbol:String) -> Bool { readySymbols?.contains(symbol) ?? true }
    var regularQuotes:[String:Quote] {
        get { state.regularQuotes }
        set { notify(); state.regularQuotes=newValue; selectionDirty=true }
    }
    var smartQuotes:[String:Quote] {
        get { state.smartQuotes }
        set { notify(); state.smartQuotes=newValue; selectionDirty=true }
    }
    var quotes:[String:Quote] {
        get { state.quotes }
        set { notify(); state.quotes=newValue }
    }
    var returns:[String:Double] {
        get { state.returns }
        set { guard state.returns != newValue else { return }; notify(); state.returns=newValue }
    }
    var status:String {
        get { state.status }
        set { guard state.status != newValue else { return }; notify(); state.status=newValue }
    }
    var scope:String {
        get { state.scope }
        set { guard state.scope != newValue else { return }; notify(); state.scope=newValue }
    }
    var period:String {
        get { state.period }
        set { guard state.period != newValue else { return }; notify(); state.period=newValue }
    }
    var smart:Bool {
        get { state.smart }
        set { guard state.smart != newValue else { return }; notify(); state.smart=newValue; selectionDirty=true }
    }
    var weights:[String:Double] {
        get { state.weights }
        set { guard state.weights != newValue else { return }; notify(); state.weights=newValue }
    }
    var positions:[String:Position] {
        get { state.positions }
        set { guard !Self.samePositions(state.positions,newValue) else { return }; notify(); state.positions=newValue }
    }
    var fx:FX? {
        get { state.fx }
        set { guard !Self.sameFX(state.fx,newValue) else { return }; notify(); state.fx=newValue }
    }
    private static func samePositions(_ a:[String:Position],_ b:[String:Position]) -> Bool {
        guard a.count==b.count else { return false }
        for (key,x) in a {
            guard let y=b[key], x.symbol==y.symbol, x.name==y.name, x.currency==y.currency,
                  x.shares==y.shares, x.cost==y.cost else { return false }
        }
        return true
    }
    private static func sameFX(_ a:FX?,_ b:FX?) -> Bool {
        guard let a,let b else { return a==nil && b==nil }
        return a.cny==b.cny && a.hkd==b.hkd && a.sourceTime==b.sourceTime
    }
    private static func sameQuote(_ a:Quote,_ b:Quote) -> Bool {
        a.symbol==b.symbol && a.name==b.name && a.price==b.price && a.previousClose==b.previousClose &&
        a.sourceTime==b.sourceTime && a.fetchedAt==b.fetchedAt && a.capitalization==b.capitalization &&
        a.fiveDay==b.fiveDay && a.tenDay==b.tenDay && a.year==b.year && a.vendor==b.vendor &&
        a.turnover==b.turnover && a.fiveMinute==b.fiveMinute
    }
    private static func sameQuotes(_ a:[String:Quote],_ b:[String:Quote]) -> Bool {
        guard a.count==b.count else { return false }
        for (key,value) in a {
            guard let other=b[key], sameQuote(value,other) else { return false }
        }
        return true
    }
    /// Synchronize view context in one notification. Unchanged context is silent.
    func updateContext(scope:String,period:String,smart:Bool,positions:[String:Position],fx:FX?,weights:[String:Double]) {
        let changed=state.scope != scope || state.period != period || state.smart != smart ||
            !Self.samePositions(state.positions,positions) || !Self.sameFX(state.fx,fx) || state.weights != weights
        guard changed else { return }
        notify()
        if state.smart != smart { selectionDirty=true }
        state.scope=scope; state.period=period; state.smart=smart
        state.positions=positions; state.fx=fx; state.weights=weights
    }
    private func selected(_ symbol:String,regular:[String:Quote],smart:[String:Quote],
                          enabled:Bool,clock:HeatmapSelectionClock) -> Quote? {
        guard isReady(symbol) else { return nil }
        if enabled, let mark=smart[symbol], currencyForSymbol(symbol) == .usd,
           mark.symbol==symbol, clock.disposition(mark) != nil { return mark }
        if enabled, let spot=weekendSpots[symbol], clock.disposition(spot) != nil { return spot }
        if readySymbols != nil && !regularCanColor(symbol,clock:clock) { return nil }
        guard let quote=regular[symbol], quote.symbol==symbol,
              HeatmapQuoteValidity.validRegular(quote,now:clock.now) else { return nil }
        return quote
    }
    func smartDisposition(for symbol:String,now:Date=Date()) -> HeatmapQuoteValidity.Disposition? {
        guard state.smart, currencyForSymbol(symbol) == .usd else { return nil }
        let clock=HeatmapSelectionClock(now:now)
        for mark in [state.smartQuotes[symbol],weekendSpots[symbol]].compactMap({$0}) where mark.symbol==symbol {
            if let disposition=clock.disposition(mark) { return disposition }
        }
        return nil
    }
    /// Retain the spot close separately from a live perpetual mark. Once the
    /// mark expires, the close can be selected with its original timestamp.
    func rememberWeekendSpots(_ spots:[String:WeekendQuote],regular:[String:Quote],now:Date) {
        for (symbol,spot) in spots {
            guard var quote=regular[symbol], spot.price>0,
                  spot.time >= (weekendSpots[symbol]?.sourceTime ?? .distantPast) else { continue }
            quote.previousClose=quote.price; quote.price=spot.price; quote.sourceTime=spot.time
            quote.fetchedAt=now; quote.vendor=spot.source
            weekendSpots[symbol]=quote
            if readySymbols != nil { readySymbols?.insert(symbol) }
        }
        selectionDirty=true
        refresh(now:now)
    }
    func quote(for symbol:String,now:Date=Date()) -> Quote? {
        selected(symbol,regular:state.regularQuotes,smart:state.smartQuotes,enabled:state.smart,
                 clock:HeatmapSelectionClock(now:now,smart:state.smart))
    }
    /// Refresh at session boundaries and expiry. No notification when the
    /// selected quotes are unchanged.
    func refresh(now:Date=Date()) {
        let second=Int64(now.timeIntervalSince1970)
        if !selectionDirty && (!state.smart || lastSelectionSecond==second) { return }
        let clock=HeatmapSelectionClock(now:now,smart:state.smart)
        var result:[String:Quote]=[:]
        result.reserveCapacity(state.regularQuotes.count)
        for symbol in Set(state.regularQuotes.keys).union(state.smartQuotes.keys) {
            if let q=selected(symbol,regular:state.regularQuotes,smart:state.smartQuotes,enabled:state.smart,clock:clock) {
                result[symbol]=q
            }
        }
        selectionDirty=false; lastSelectionSecond=second
        if !Self.sameQuotes(state.quotes,result) { notify(); state.quotes=result }
    }
    /// Merge a whole response with one notification and one copy per table.
    /// A response may never replace a newer source timestamp.
    func applyRegular(_ batch:[String:Quote],now:Date=Date()) {
        apply(batch,smart:false,now:now)
    }
    func applySmart(_ batch:[String:Quote],now:Date=Date()) {
        apply(batch,smart:true,now:now)
    }
    private func apply(_ batch:[String:Quote],smart isSmart:Bool,now:Date) {
        guard !batch.isEmpty else { return }
        if readySymbols != nil && isSmart && !state.smart { return }
        let clock=HeatmapSelectionClock(now:now,smart:state.smart || isSmart)
        var regular=state.regularQuotes, marks=state.smartQuotes
        var changed:[String]=[]
        for (symbol,q) in batch where symbol==q.symbol {
            if isSmart {
                guard q.price>0, q.sourceTime<=now, clock.disposition(q) != nil,
                      q.sourceTime >= (marks[symbol]?.sourceTime ?? .distantPast) else { continue }
                if readySymbols != nil { readySymbols?.insert(symbol) }
                if let old=marks[symbol], Self.sameQuote(old,q) { continue }
                marks[symbol]=q
            } else {
                guard HeatmapQuoteValidity.validRegular(q,now:now),
                      q.sourceTime >= (regular[symbol]?.sourceTime ?? .distantPast) else { continue }
                let newlyReady = readySymbols != nil && !isReady(symbol) && regularCanColor(symbol,clock:clock)
                if newlyReady { readySymbols?.insert(symbol) }
                if let old=regular[symbol], Self.sameQuote(old,q), !newlyReady { continue }
                regular[symbol]=q
            }
            changed.append(symbol)
        }
        guard !changed.isEmpty else { refresh(now:now); return }
        let second=Int64(now.timeIntervalSince1970)
        let full=selectionDirty || (state.smart && lastSelectionSecond != second)
        var display=full ? [String:Quote]() : state.quotes
        let symbols=full ? Set(regular.keys).union(marks.keys) : Set(changed)
        for symbol in symbols {
            display[symbol]=selected(symbol,regular:regular,smart:marks,enabled:state.smart,clock:clock)
        }
        notify()
        state.regularQuotes=regular; state.smartQuotes=marks; state.quotes=display
        selectionDirty=false; lastSelectionSecond=second
    }
    func mergeRegular(_ quote:Quote,now:Date=Date()) { applyRegular([quote.symbol:quote],now:now) }
    private func change(_ symbol:String,quote:Quote?) -> Double? {
        if state.period=="开仓至今" {
            guard let position=state.positions[symbol], position.cost>0,
                  let quote=quote ?? state.regularQuotes[symbol] else { return nil }
            return NSDecimalNumber(decimal:(quote.price*position.shares-position.cost)/position.cost*100).doubleValue
        }
        if state.period=="1D" {
            guard isReady(symbol), let quote, let base=quote.previousClose, base>0 else { return nil }
            return NSDecimalNumber(decimal:(quote.price-base)/base*100).doubleValue
        }
        // Historical returns use the regular fundamentals or the requested
        // history series, even while the current extended mark is unavailable.
        let fundamentals=state.regularQuotes[symbol] ?? quote
        let embedded:Double?
        switch state.period {
        case "5D": embedded=fundamentals?.fiveDay
        case "10D": embedded=fundamentals?.tenDay
        case "年初至今": embedded=fundamentals?.year
        case "5分钟": embedded=fundamentals?.fiveMinute
        default: embedded=nil
        }
        return [embedded,state.returns[symbol]].compactMap {$0}.first {$0.isFinite}
    }
    // Rendering uses the last atomically selected snapshot. Explicit clocks
    // remain available to callers testing or inspecting a different session.
    func change(for symbol:String) -> Double? { change(symbol,quote:state.quotes[symbol]) }
    func change(for symbol:String,now:Date) -> Double? { change(symbol,quote:quote(for:symbol,now:now)) }
    func area(for symbol:String) -> Double? { area(symbol,quote:state.quotes[symbol]) }
    func area(for symbol:String,now:Date) -> Double? { area(symbol,quote:quote(for:symbol,now:now)) }
    private func area(_ symbol:String,quote:Quote?) -> Double? {
        let value:Double?
        if state.scope=="持仓", let position=state.positions[symbol], let quote {
            let amount=position.shares*quote.price
            let usd:Decimal?
            if position.currency == .usd { usd=amount }
            else if let fx=state.fx { usd=fx.safeConvert(amount,from:position.currency,to:.usd) }
            else { usd=nil }
            value=usd.map {NSDecimalNumber(decimal:$0).doubleValue}
        } else if state.scope=="持仓" { value=nil }
        else { value=quote?.capitalization }
        return value.flatMap {$0.isFinite && $0>0 ? $0 : nil}
    }
}
