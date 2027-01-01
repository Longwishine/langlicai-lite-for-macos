import SwiftUI
import UniformTypeIdentifiers

struct WatchRecord: Codable {
    var name: String
    var addedAt: Date
    var addedPrice: Decimal?
    var priceSource: String?
}
struct SavedPortfolio: Codable {
    var entries: [Entry] = []
    var watchlist: [String] = []
    var watchRecords: [String:WatchRecord]? = nil
    var regularOnlyWatchlist: [String]? = nil
    var quotes: [String:Quote] = [:]
    var fx: FX?
    var bookmarks: [NewsItem] = []
    var likedNews: Set<String>? = nil
    var samples: [AssetSample] = []
    var extendedArchive: [String:[String:ExtendedMark]]? = nil
}
struct AssetSample: Codable, Identifiable, Equatable {
    var date: Date
    var usd: Decimal
    var origin:String? = nil
    var id: Date { date }
}

struct FeedReport {
    var checked:Date
    var count:Int
    var expected:Int?
    var failed:Bool
}

@MainActor final class PortfolioStore: ObservableObject {
    @Published private(set) var data = SavedPortfolio() {
        didSet {
            if oldValue.entries != data.entries { replayValid=false }
            invalidateValuation()
        }
    }
    @Published private(set) var liveTrendSamples:[AssetSample]=[]
    @Published var preview = false
    @Published var currency: Currency = .cny { didSet { UserDefaults.standard.set(currency.rawValue, forKey:"currency") } }
    @Published var darkMode: String = "system" { didSet { UserDefaults.standard.set(darkMode, forKey:"appearance") } }
    @Published var advanced = true {
        didSet {
            UserDefaults.standard.set(advanced, forKey:"advanced")
            if !advanced { rowRegularOverrides.removeAll() }
        }
    }
    @Published var rowRegularOverrides:[String:Bool]=[:]
    private var previewRowRegularBackup:[String:Bool]=[:]
    @Published var autoRefresh = true { didSet { UserDefaults.standard.set(autoRefresh, forKey:"autoRefresh") } }
    @Published var poolMarket = "美股" { didSet { UserDefaults.standard.set(poolMarket, forKey:"poolMarket") } }
    @Published var busy = false
    @Published var status = "尚未获取行情"
    @Published var extendedQuotes: [String:ExtendedMark] = [:] { didSet { invalidateValuation() } }
    @Published var weekendQuotes: [String:WeekendQuote] = [:] { didSet { invalidateValuation() } }
    @Published var indices: [MarketIndex] = []
    @Published var indicesFetched:Date?
    private var fetchingIndices=false
    @Published var news: [NewsItem] = []
    @Published var newsStatus = ""
    @Published private(set) var feedReports:[String:FeedReport]=[:]
    @Published var error: String?
    private var live = SavedPortfolio()
    private let url: URL
    private var newsURL: URL { url.deletingLastPathComponent().appendingPathComponent("news-archive.json") }
    private var refreshing = false
    private var regularRequest:Task<[String:Quote]?,Never>?
    private var lastRegularBatch:[String:Quote]=[:]
    private var originalFetched: Date?
    private var newsGeneration=0
    private var newsRequest:Task<Void,Never>?
    private var lastPublicAttempt:Date?
    private var readable = true
    private var replayValid=false
    private var replayState=LedgerState()
    private struct ValuationSnapshot {
        var created:Date
        var expires:Date
        var advanced:Bool
        var preview:Bool
        var marks:[String:ExtendedMark]
        var quotes:[String:Quote]
    }
    private var cachedSnapshot:ValuationSnapshot?
    private var cachedValuation:(currency:Currency,value:Valuation)?
    private func invalidateValuation() {
        cachedSnapshot=nil
        cachedValuation=nil
    }
    /// Quotes and view updates do not change the ledger. Replay only when entries change.
    var state:LedgerState {
        if !replayValid {
            replayState=(try? LedgerState.replay(data.entries)) ?? LedgerState()
            replayValid=true
        }
        return replayState
    }
    func valuationMark(_ symbol:String,now:Date) -> ExtendedMark? {
        guard advanced && !preview else { return nil }
        let phase=ExchangeCalendar.phase(now)
        if let mark=extendedQuotes[symbol], mark.phase==phase, mark.quote.sourceTime<=now { return mark }
        if phase == .pre, let archive=data.extendedArchive?[symbol] {
            return ExtendedArchive.inherited(archive,now:now)
        }
        return nil
    }
    /// Share the same price selection across rows and aggregate calculations.
    /// Session transitions are minute-aligned, while quotes and entries can
    /// cross a boundary at any instant. Expire at the earliest such instant.
    private func valuationSnapshot(now:Date) -> ValuationSnapshot {
        if let cachedSnapshot, cachedSnapshot.advanced==advanced, cachedSnapshot.preview==preview,
           now>=cachedSnapshot.created, now<cachedSnapshot.expires { return cachedSnapshot }
        cachedValuation=nil
        let phase=ExchangeCalendar.phase(now)
        var marks:[String:ExtendedMark]=[:]
        if advanced && !preview {
            let symbols=Set(extendedQuotes.keys).union((data.extendedArchive ?? [:]).keys)
            for symbol in symbols {
                if let mark=extendedQuotes[symbol], mark.phase==phase, mark.quote.sourceTime<=now {
                    marks[symbol]=mark
                } else if phase == .pre, let archive=data.extendedArchive?[symbol],
                          let inherited=ExtendedArchive.inherited(archive,now:now) {
                    marks[symbol]=inherited
                }
            }
        }
        var quotes=data.quotes
        for (symbol,mark) in marks { quotes[symbol]=mark.quote }
        if advanced && !preview && ExchangeCalendar.weekendWindow(now) != nil {
            for (symbol,regular) in data.quotes where currencyForSymbol(symbol) == .usd {
                if let mark=WeekendMarket.valuationQuote(regular:regular,live:weekendQuotes[symbol],
                    archive:data.extendedArchive?[symbol] ?? [:],now:now) { quotes[symbol]=mark }
            }
        }
        var expires=Date(timeIntervalSince1970:(floor(now.timeIntervalSince1970/60)+1)*60)
        func boundary(_ date:Date) { if date>=now && date<expires { expires=date } }
        for entry in data.entries { boundary(entry.date) }
        for quote in data.quotes.values { boundary(quote.sourceTime) }
        if advanced && !preview {
            for mark in extendedQuotes.values { boundary(mark.quote.sourceTime) }
            for archive in (data.extendedArchive ?? [:]).values {
                for mark in archive.values { boundary(mark.quote.sourceTime) }
            }
            for quote in weekendQuotes.values {
                boundary(quote.time.addingTimeInterval(-5))
                // At the inclusive endpoint, do not retain the snapshot.
                boundary(quote.time.addingTimeInterval(60))
            }
        }
        let snapshot=ValuationSnapshot(created:now,expires:expires,advanced:advanced,preview:preview,marks:marks,quotes:quotes)
        cachedSnapshot=snapshot
        return snapshot
    }
    var valuationMarks: [String:ExtendedMark] { valuationSnapshot(now:Date()).marks }
    func displayQuote(_ symbol:String,regularOnly:Bool=false,now:Date=Date()) -> Quote? {
        guard let regular=data.quotes[symbol] else { return nil }
        guard advanced && !preview && !regularOnly else { return regular }
        if currencyForSymbol(symbol) == .usd,
           let weekend=WeekendMarket.valuationQuote(regular:regular,live:weekendQuotes[symbol],
                archive:data.extendedArchive?[symbol] ?? [:],now:now) { return weekend }
        return valuationMark(symbol,now:now)?.quote ?? regular
    }
    func valuationQuotes(at now:Date) -> [String:Quote] { valuationSnapshot(now:now).quotes }
    var valuationQuotes: [String:Quote] { valuationQuotes(at:Date()) }
    var valuation: Valuation {
        let now=Date()
        let snapshot=valuationSnapshot(now:now)
        if let cachedValuation, cachedValuation.currency==currency { return cachedValuation.value }
        var v = Valuation.calculate(state, quotes:snapshot.quotes, fx:data.fx, currency:currency)
        let session = SessionPerformance.calculate(entries:data.entries,quotes:data.quotes,
            extended:advanced && !preview ? extendedQuotes : [:],fx:data.fx,currency:currency,now:now,advanced:advanced)
        let chosen = advanced ? WeekendMarket.performance(entries:data.entries,quotes:data.quotes,weekend:preview ? [:] : weekendQuotes,
            archive:preview ? [:] : data.extendedArchive ?? [:],fx:data.fx,currency:currency,now:now) ?? session : session
        v.day = chosen.amount; v.opening = chosen.opening
        v.dayComplete = chosen.conversionComplete && chosen.hasMarks
        v.dayUnavailable = chosen.unavailable
        cachedValuation=(currency,v)
        return v
    }
    init(directory:URL? = nil) {
        let storageName=Bundle.main.bundleIdentifier=="com.longwishine.langlicai.lite.native.dev" ? "LangLiCaiLiteNativeDev" : "LangLiCaiLiteNative"
        let folder = directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent(storageName,isDirectory:true)
        url = folder.appendingPathComponent("portfolio.json")
        if let bytes = try? Data(contentsOf:url), let saved = try? JSONDecoder().decode(SavedPortfolio.self,from:bytes),
           (try? LedgerState.replay(saved.entries)) != nil { live = saved; data = saved }
        else if FileManager.default.fileExists(atPath:url.path) { readable = false; error = "账本无法读取，原文件已保留。" }
        let archive=url.deletingLastPathComponent().appendingPathComponent("news-archive.json")
        if let bytes=try? Data(contentsOf:archive), let saved=try? JSONDecoder().decode([NewsItem].self,from:bytes) {
            news=NewsArchive.merge([],saved)
        }
        let d = UserDefaults.standard
        currency = Currency(rawValue:d.string(forKey:"currency") ?? "") ?? .cny
        darkMode = d.string(forKey:"appearance") ?? "system"
        advanced = d.object(forKey:"advanced") as? Bool ?? true
        autoRefresh = d.object(forKey:"autoRefresh") as? Bool ?? true
        poolMarket = d.string(forKey:"poolMarket") ?? "美股"
        liveTrendSamples=data.samples
    }
    private func commit(_ next: SavedPortfolio) throws {
        guard readable || preview else { throw NSError(domain:"NativeLite",code:1,userInfo:[NSLocalizedDescriptionKey:"原账本无法读取，已阻止覆盖。"]) }
        let nextState = next.entries != data.entries ? try LedgerState.replay(next.entries) : nil
        if !preview {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:url,options:.atomic)
            live = next
        }
        if !preview && (next.entries != data.entries || next.samples != data.samples) {
            liveTrendSamples=next.samples
        }
        data = next
        if let nextState { replayState=nextState; replayValid=true }
    }
    func recordLiveTrend(now:Date=Date()) {
        guard !preview, autoRefresh, readable else { return }
        let ledger:LedgerState
        if data.entries.contains(where:{!$0.voided && $0.date>now}) {
            guard let active=try? LedgerState.replay(data.entries.filter {!$0.voided && $0.date<=now}) else { return }
            ledger=active
        } else { ledger=state }
        guard
              let sample=LiveTrendSampling.sample(state:ledger,quotes:lastRegularBatch,fx:data.fx,now:now),
              liveTrendSamples.last.map({floor($0.date.timeIntervalSince1970/5)<floor(sample.date.timeIntervalSince1970/5)}) ?? true else { return }
        liveTrendSamples.append(sample)
        if liveTrendSamples.count>100000 { liveTrendSamples.removeFirst(liveTrendSamples.count-100000) }
    }
    func flushLiveTrend() {
        guard !preview, readable, data.samples != liveTrendSamples else { return }
        var next=data; next.samples=liveTrendSamples
        do { try commit(next) } catch { self.error=error.localizedDescription }
    }
    private var recoveryRepository:LocalRecoveryRepository {
        LocalRecoveryRepository(directory:url.deletingLastPathComponent().appendingPathComponent("before-restore",isDirectory:true))
    }
    var localRecoveryItems:[LocalRecoveryItem] { recoveryRepository.list() }
    func readRecovery(_ item:LocalRecoveryItem) throws -> LocalRecoveryPayload { try recoveryRepository.read(item.url) }
    private func saveRecovery(_ scope:RecoveryScope) throws {
        guard !preview else { return }
        if scope == .ledger {
            guard !data.entries.isEmpty else { return }
            try recoveryRepository.save(NativeSnapshot(portfolio:SavedPortfolio(entries:data.entries)),scope:.ledger)
        } else {
            try recoveryRepository.save(NativeSnapshot.capture(data),scope:.full)
        }
    }
    func restoreRecovery(_ payload:LocalRecoveryPayload) throws {
        if payload.scope == .ledger { try replaceEntries(payload.snapshot.portfolio.entries,merge:false) }
        else { try restoreSnapshot(payload.snapshot) }
    }
    func restoreSnapshot(_ snapshot: NativeSnapshot) throws {
        guard snapshot.version == 1, Set(snapshot.portfolio.entries.map(\.id)).count == snapshot.portfolio.entries.count,
              Set(snapshot.portfolio.watchlist).count == snapshot.portfolio.watchlist.count,
              snapshot.portfolio.watchlist.allSatisfy({validSymbol($0) && MarketService.code($0) != nil}),
              snapshot.portfolio.fx.map({$0.cny>0 && $0.hkd>0}) ?? true,
              snapshot.settings?.valid ?? true,
              snapshot.portfolio.quotes.values.allSatisfy({$0.price>0}) else { throw LedgerError.format }
        _ = try LedgerState.replay(snapshot.portfolio.entries)
        try saveRecovery(.full)
        try commit(snapshot.portfolio)
        if let settings=snapshot.settings, !preview {
            currency=Currency(rawValue:settings.currency) ?? .cny
            darkMode=settings.appearance; advanced=settings.advanced
            autoRefresh=settings.autoRefresh; poolMarket=settings.poolMarket
            UserDefaults.standard.set(settings.weatherExcluded,forKey:"weatherExcluded")
            UserDefaults.standard.set(settings.newsPreferences,forKey:"newsPreferences")
            if let v=settings.mapGrouping { UserDefaults.standard.set(v,forKey:"mapGrouping") }
            if let v=settings.mapArea { UserDefaults.standard.set(v,forKey:"mapArea") }
            if let v=settings.mapPrecise { UserDefaults.standard.set(v,forKey:"mapPrecise") }
            if let v=settings.mapHighlight { UserDefaults.standard.set(v,forKey:"mapHighlight") }
            if let v=settings.mapSmart { UserDefaults.standard.set(v,forKey:"mapSmart") }
            if let v=settings.shareAmounts { UserDefaults.standard.set(v,forKey:"shareAmounts") }
            if let v=settings.marketWeatherSelection { UserDefaults.standard.set(v,forKey:"marketWeatherSelection") }
            if let v=settings.globalRealtime { UserDefaults.standard.set(v,forKey:"globalRealtime") }
            if let v=settings.watchlistCompact { UserDefaults.standard.set(v,forKey:"watchlistCompact") }
            if let v=settings.indexCompact { UserDefaults.standard.set(v,forKey:"indexCompact") }
            if let v=settings.favoriteIndices { UserDefaults.standard.set(v,forKey:"favoriteIndices") }
            if let v=settings.mapScope { UserDefaults.standard.set(v,forKey:"mapScope") }
            if let v=settings.mapPeriod { UserDefaults.standard.set(v,forKey:"mapPeriod") }
            if let v=settings.mapRoute { UserDefaults.standard.set(v,forKey:"mapRoute") }
        }
    }
    func restoreAndroidPreferences(_ prefs:AndroidCloudPreferences) throws {
        let next=try prefs.applying(to:data)
        try saveRecovery(.full)
        try commit(next)
        if !preview {
            UserDefaults.standard.set(prefs.news.encode(),forKey:"newsPreferences")
        }
    }
    func add(_ entry: Entry) throws {
        var next = data; next.entries.append(entry); next.samples = []; try commit(next)
    }
    func updateEntry(_ entry:Entry) throws {
        var next=data
        guard let i=next.entries.firstIndex(where:{$0.id==entry.id}) else { throw LedgerError.invalid }
        next.entries[i]=entry; next.samples=[]; try commit(next)
    }
    func setVoided(_ id: UUID, _ value: Bool) throws {
        var next = data
        guard let i = next.entries.firstIndex(where:{$0.id == id}) else { throw LedgerError.invalid }
        next.entries[i].voided = value; next.samples = []; try commit(next)
    }
    func replaceEntries(_ entries: [Entry], merge: Bool) throws {
        var next = data
        if merge {
            let plan=try LedgerMergePlan.make(existing:next.entries,incoming:entries)
            if plan.additions.isEmpty { return }
            next.entries += plan.additions
        } else {
            guard Set(entries.map(\.id)).count==entries.count else { throw LedgerError.format }
            _ = try LedgerState.replay(entries)
            if next.entries==entries { return }
            try saveRecovery(.ledger)
            next.entries = entries
        }
        next.samples = []; try commit(next)
    }
    func toggleWatch(_ raw: String) {
        let symbol = normalizeSymbol(raw)
        guard validSymbol(symbol), MarketService.code(symbol) != nil else { return }
        var next = data
        if next.watchlist.contains(symbol) {
            next.watchlist.removeAll { $0 == symbol }
            next.watchRecords?.removeValue(forKey:symbol)
            next.regularOnlyWatchlist?.removeAll { $0 == symbol }
        } else {
            next.watchlist.insert(symbol,at:0)
            let held = state.holdings.first { $0.symbol == symbol }
            let quote = valuationQuotes[symbol]
            var records = next.watchRecords ?? [:]
            records[symbol] = WatchRecord(name:held?.name ?? quote?.name ?? symbol,addedAt:Date(),
                addedPrice:held?.average ?? quote?.price,priceSource:held != nil ? nil : quote != nil ? "displayed_quote" : nil)
            next.watchRecords = records
        }
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }
    func watchQuote(_ symbol:String) -> Quote? {
        displayQuote(symbol,regularOnly:isRowRegular(symbol))
    }
    func setWatchRegular(_ symbol:String) {
        guard data.watchlist.contains(symbol) else { return }
        let nextRegular = !isRowRegular(symbol)
        rowRegularOverrides.removeValue(forKey:symbol)
        var next = data
        var symbols = Set(next.regularOnlyWatchlist ?? [])
        if nextRegular { symbols.insert(symbol) } else { symbols.remove(symbol) }
        next.regularOnlyWatchlist = symbols.sorted()
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }
    func watchReference(_ symbol:String) -> Decimal? {
        if let held = state.holdings.first(where:{$0.symbol == symbol}), held.average > 0 { return held.average }
        return data.watchRecords?[symbol]?.addedPrice
    }
    func reorderWatch(visible:[String]) {
        let ordered = WatchlistOrdering.apply(data.watchlist,visible:visible)
        guard ordered != data.watchlist else { return }
        var next=data; next.watchlist=ordered
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }
    func bookmark(_ item: NewsItem) {
        var next = data
        if next.bookmarks.contains(where:{$0.id == item.id}) {
            next.bookmarks.removeAll {$0.id == item.id}
            next.likedNews?.remove(item.id)
        }
        else { next.bookmarks.insert(item,at:0) }
        do { try commit(next) } catch { self.error = error.localizedDescription }
    }
    func toggleNewsLike(_ item: NewsItem) {
        var next=data
        var likes=next.likedNews ?? []
        if likes.remove(item.id) != nil {
            next.bookmarks.removeAll {$0.id == item.id}
        } else {
            likes.insert(item.id)
            next.bookmarks.removeAll {$0.id == item.id}
            next.bookmarks.insert(item,at:0)
        }
        next.likedNews=likes
        do { try commit(next) } catch { self.error=error.localizedDescription }
    }
    func setPreview(_ enabled: Bool) {
        guard enabled != preview else { return }
        if enabled {
            flushLiveTrend()
            lastRegularBatch=[:]
            live = data
            previewRowRegularBackup=rowRegularOverrides
            rowRegularOverrides=[:]
            preview = true
            let now = Date()
            var fixture = SavedPortfolio()
            fixture.entries = [
                Entry(kind:.deposit,currency:.cny,date:now.addingTimeInterval(-864000*40),amount:60000),
                Entry(kind:.buy,currency:.usd,symbol:"AAPL",name:"苹果",date:now.addingTimeInterval(-864000*20),amount:3600,shares:15,price:240),
                Entry(kind:.buy,currency:.usd,symbol:"NVDA",name:"英伟达",date:now.addingTimeInterval(-864000*12),amount:3300,shares:30,price:110),
                Entry(kind:.buy,currency:.usd,symbol:"MSFT",name:"微软",date:now.addingTimeInterval(-864000*8),amount:2800,shares:7,price:400),
                Entry(kind:.sell,currency:.usd,symbol:"AAPL",name:"苹果",date:now.addingTimeInterval(-864000*4),amount:765,shares:3,price:255),
                Entry(kind:.sell,currency:.usd,symbol:"NVDA",name:"英伟达",date:now.addingTimeInterval(-864000*2),amount:525,shares:5,price:105)
            ]
            fixture.fx = FX(cny:7,hkd:7.8,sourceTime:now)
            for (s,n,p,prev) in [("AAPL","苹果",235.0,240.0),("NVDA","英伟达",108.0,110.0),("MSFT","微软",395.0,400.0),("TSLA","特斯拉",420.0,415.0)] {
                fixture.quotes[s] = Quote(symbol:s,name:n,price:Decimal(p),previousClose:Decimal(prev),sourceTime:now,fetchedAt:now)
            }
            fixture.watchlist = ["AAPL","NVDA","MSFT","TSLA"]
            fixture.watchRecords = ["TSLA":WatchRecord(name:"特斯拉",addedAt:now.addingTimeInterval(-86400),addedPrice:415,priceSource:"displayed_quote")]
            data = fixture
            status = "示例预览 · 非实时行情"
        } else {
            preview = false; data = live; status = "尚未获取行情"
            rowRegularOverrides=previewRowRegularBackup
            previewRowRegularBackup=[:]
        }
    }
    private func report(_ key:String,count:Int,expected:Int? = nil,failed:Bool = false) {
        feedReports[key]=FeedReport(checked:Date(),count:count,expected:expected,failed:failed)
    }
    /// Fetch timestamps alone do not change the displayed market information.
    private func sameQuoteContent(_ a:Quote,_ b:Quote) -> Bool {
        a.symbol==b.symbol && a.name==b.name && a.price==b.price && a.previousClose==b.previousClose &&
        a.sourceTime==b.sourceTime && a.capitalization==b.capitalization && a.fiveDay==b.fiveDay &&
        a.tenDay==b.tenDay && a.year==b.year && a.vendor==b.vendor && a.turnover==b.turnover && a.fiveMinute==b.fiveMinute
    }
    func acceptRegularQuotes(_ quotes:[String:Quote]) {
        guard !preview else { return }
        lastRegularBatch=[:]
        var next=data, changed=false
        for (symbol,quote) in quotes {
            let old=next.quotes[symbol]
            guard quote.sourceTime >= (old?.sourceTime ?? .distantPast) else { continue }
            lastRegularBatch[symbol]=quote
            if old.map({ !sameQuoteContent($0,quote) }) ?? true {
                next.quotes[symbol]=quote
                changed=true
            }
        }
        // Frequent quote updates stay in memory. The regular refresh persists the latest snapshot.
        if changed { data=next; live=next }
    }
    func pollRegularQuotes() async -> [String:Quote]? {
        guard !preview else { return nil }
        if let request=regularRequest { return await request.value }
        let symbols=Array(QuoteUniverse.symbols(entries:data.entries,holdings:state.holdings,
                                                watchlist:data.watchlist,now:Date()))
        if symbols.isEmpty { lastRegularBatch=[:]; return [:] }
        let request=Task { try? await MarketService.quotes(symbols) }
        regularRequest=request
        let quotes=await request.value
        regularRequest=nil
        guard !preview else { return nil }
        acceptRegularQuotes(quotes ?? [:])
        report("quotes",count:quotes?.count ?? 0,expected:symbols.count,failed:quotes == nil && !symbols.isEmpty)
        if !symbols.isEmpty {
            status=quotes.map { $0.isEmpty ? "行情获取失败 · 保留上次报价" : "腾讯报价 · 可能延迟" + ($0.count<symbols.count ? " · 部分缺失" : "") }
                ?? "行情获取失败 · 保留上次报价"
        }
        return quotes
    }
    func refresh() async {
        guard !preview, !refreshing else { return }
        refreshing = true; busy = true
        defer { refreshing = false; busy = false }
        let symbols = Array(QuoteUniverse.symbols(entries:data.entries,holdings:state.holdings,
                                                 watchlist:data.watchlist,now:Date()))
        async let q = pollRegularQuotes()
        async let f = try? MarketService.fx()
        let (quotes, fx) = await (q,f)
        guard !preview else { return }
        report("fx",count:fx == nil ? 0 : 1,failed:fx == nil)
        // Publish regular quotes before slower extended-session providers finish.
        var regularUpdate=data
        if let quotes {
            for (s,quote) in quotes where quote.sourceTime >= (regularUpdate.quotes[s]?.sourceTime ?? .distantPast) {
                regularUpdate.quotes[s]=quote
            }
        }
        if let fx, fx.sourceTime >= (regularUpdate.fx?.sourceTime ?? .distantPast) { regularUpdate.fx=fx }
        do { try commit(regularUpdate) }
        catch { self.error=error.localizedDescription; return }
        if advanced && ExchangeCalendar.phase(Date()) != .regular && ExchangeCalendar.phase(Date()) != .closed {
            let regular = data.quotes.merging(quotes ?? [:]) { old,new in new.sourceTime >= old.sourceTime ? new : old }
            let eligible = symbols.compactMap { s -> (String,Quote)? in
                guard currencyForSymbol(s) == .usd, let q = regular[s] else { return nil }
                return (s,q)
            }
            var marks: [String:ExtendedMark] = [:]
            for start in stride(from:0,to:eligible.count,by:4) {
                let batch = Array(eligible[start..<min(start+4,eligible.count)])
                await withTaskGroup(of:(String,ExtendedMark?).self) { group in
                    for (s,q) in batch { group.addTask { (s,await MarketService.extended(s,regular:q,now:Date())) } }
                    for await (s,mark) in group { if let mark { marks[s] = mark } }
                }
            }
            if !preview && advanced {
                extendedQuotes = marks
                report("extended",count:marks.count,expected:eligible.count)
            }
        } else { extendedQuotes = [:] }
        guard !preview else { return }
        if advanced, let start=WeekendMarket.windowStart(entries:data.entries,now:Date()) {
            let regular=data.quotes.merging(quotes ?? [:]) { old,new in new.sourceTime >= old.sourceTime ? new : old }
            let held=state.holdings.filter {$0.currency == .usd}.map(\.symbol)
            let sold=data.entries.filter {!$0.voided && $0.kind == .sell && $0.currency == .usd && $0.date>start && $0.date<=Date()}.map(\.symbol)
            let closes=Dictionary(uniqueKeysWithValues:Set(held+sold).compactMap { s in regular[s].map {(s,$0.price)} })
            weekendQuotes=await WeekendMarket.fetch(closes,now:Date())
            report("weekend",count:weekendQuotes.count,expected:closes.count)
        } else { weekendQuotes=[:] }
        guard !preview else { return }
        var next = data
        var records = next.watchRecords ?? [:]
        let selectedQuotes=valuationQuotes
        let holdings=Dictionary(uniqueKeysWithValues:state.holdings.map {($0.symbol,$0)})
        for symbol in next.watchlist {
            let held = holdings[symbol]
            let q = selectedQuotes[symbol]
            var record = records[symbol] ?? WatchRecord(name:held?.name ?? q?.name ?? symbol,addedAt:Date(),addedPrice:nil,priceSource:nil)
            if let held, held.average > 0 {
                record.addedPrice=held.average; record.priceSource=nil
            } else if record.addedPrice == nil, let q, q.price > 0 {
                record.addedPrice=q.price; record.priceSource="displayed_quote"
            }
            if record.name == symbol, let q, !q.name.isEmpty { record.name=q.name }
            records[symbol]=record
        }
        if !records.isEmpty { next.watchRecords=records }
        if advanced {
            next.extendedArchive=ExtendedArchive.merge(next.extendedArchive ?? [:],extendedQuotes,now:Date())
        }
        if let quotes {
            for (s,quote) in quotes where quote.sourceTime >= (next.quotes[s]?.sourceTime ?? .distantPast) { next.quotes[s] = quote }
        }
        if let fx, fx.sourceTime >= (next.fx?.sourceTime ?? .distantPast) { next.fx = fx }
        do {
            next.samples=liveTrendSamples
            try commit(next)
            if symbols.isEmpty { status = fx == nil ? "汇率暂不可用" : "汇率已更新" }
            else if let quotes, !quotes.isEmpty { status = "腾讯报价 · 可能延迟" + (quotes.count < symbols.count ? " · 部分缺失" : "") }
            else { status = "行情获取失败 · 保留上次报价" }
        } catch { self.error = error.localizedDescription }
    }
    func refreshPublicSources(now:Date=Date()) async {
        guard !preview, autoRefresh, PublicRefreshSchedule.due(last:lastPublicAttempt,now:now) else { return }
        lastPublicAttempt=now
        async let market:Void=refreshIndices(quiet:true)
        async let headlines:Void=refreshNews()
        _ = await (market,headlines)
    }
    func refreshIndices(quiet:Bool=false) async {
        guard !fetchingIndices else { return }
        fetchingIndices=true
        defer { fetchingIndices=false }
        do {
            var base=try await MarketService.indices()
            let stamp=Date()
            for i in base.indices { base[i].fetchedAt=stamp }
            let baseIDs=Set(base.map(\.id))
            let retained=indices.filter { ExtraMarketIndices.parents[$0.id] != nil && !baseIDs.contains($0.id) }
            indices=base+retained
            indicesFetched=stamp
            report("indices",count:base.count)
            if let extra=await ExtraMarketIndices.fetch(base:base) {
                report("extraIndices",count:extra.count)
                let replaced=Set(extra.map(\.id))
                indices=base+retained.filter {!replaced.contains($0.id)}+extra
            }
        } catch {
            report("indices",count:0,failed:true)
            if indices.isEmpty && !quiet { self.error = "全球指数暂不可用，请检查网络。" }
        }
    }
    func refreshNews() async {
        if let newsRequest { await newsRequest.value; return }
        let request=Task { await self.loadNews() }
        newsRequest=request
        await request.value
        newsRequest=nil
    }
    private func loadNews() async {
        let generation=newsGeneration
        newsStatus = "正在更新"
        async let domestic=DomesticNews.fetch()
        let base=(try? await MarketService.news(symbols:state.holdings.map(\.symbol))) ?? []
        let fresh=base + (await domestic)
        guard generation==newsGeneration else { return }
        report("news",count:fresh.count,failed:fresh.isEmpty)
        for (source,key) in [("华尔街见闻","wscn"),("金十","jin10"),("财联社","cls"),("同花顺","ths"),("腾讯自选股","qqNews")] {
            report(key,count:fresh.filter { $0.source==source || (key=="qqNews" && $0.id.hasPrefix("qq:")) }.count)
        }
        if fresh.isEmpty { newsStatus="新闻暂不可用"; return }
        newsStatus="已更新"
        mergeNews(fresh)
    }
    func mergeNews(_ fresh:[NewsItem]) {
        news=NewsArchive.merge(fresh,news)
        if !preview {
            do {
                try FileManager.default.createDirectory(at:newsURL.deletingLastPathComponent(),withIntermediateDirectories:true)
                try JSONEncoder().encode(news).write(to:newsURL,options:.atomic)
            } catch { newsStatus="新闻已更新 · 本地保存失败" }
        }
    }
    func refreshOriginalNews() async -> [NewsItem] {
        if let last=originalFetched, Date().timeIntervalSince(last)<600 {
            return news.filter {$0.id.hasPrefix("rss:")}
        }
        let generation=newsGeneration
        let items=await NewsSources.original()
        guard generation==newsGeneration else { return [] }
        report("original",count:items.count,failed:items.isEmpty)
        if !items.isEmpty {
            originalFetched=Date()
            mergeNews(items)
        }
        return items
    }
    func clearNews() throws {
        var next=data; next.bookmarks=[]; next.likedNews=[]
        try commit(next)
        if !preview {
            try FileManager.default.createDirectory(at:newsURL.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode([NewsItem]()).write(to:newsURL,options:.atomic)
        }
        newsGeneration += 1
        news=[]; newsStatus=""; originalFetched=nil
    }
    func deleteNews(_ id:String) throws {
        let remaining=news.filter {$0.id != id}
        var next=data
        next.bookmarks.removeAll {$0.id==id}
        next.likedNews?.remove(id)
        if !preview {
            try FileManager.default.createDirectory(at:newsURL.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(remaining).write(to:newsURL,options:.atomic)
        }
        try commit(next)
        newsGeneration += 1
        news=remaining
    }
}


enum PublicRefreshSchedule {
    static func due(last:Date?,now:Date) -> Bool {
        guard let last else { return true }
        return now < last || now.timeIntervalSince(last)>=60
    }
}
