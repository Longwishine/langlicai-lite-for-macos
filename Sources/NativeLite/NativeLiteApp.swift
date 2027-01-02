import SwiftUI
import UpdateSupport
import AppKit

private let mainScrollSpace="lite-main-scroll"
private struct HoldingsAtTopPreference:PreferenceKey {
    static let defaultValue=true
    static func reduce(value:inout Bool,nextValue:()->Bool) { value = value && nextValue() }
}

enum LitePage: Int, CaseIterable {
    case overview, holdings, market, heatmap, news, data
    var title: String { ["总览","明细","市场","热力图","市场消息","数据"][rawValue] }
    var icon: String { ["wallet.bifold","chart.pie","chart.line.uptrend.xyaxis","square.grid.2x2","text.bubble","slider.horizontal.3"][rawValue] }
}
enum LiteSheet: Identifiable {
    case entry, symbol(String), watchlistSymbol(String), heatmapStock(CatalogStock,HeatmapQuoteBook), holdingsShare([Position]), allocation([AllocationSlice]), realized(Bool), ledger, status, advisor, cloud, backup, fullBackup, updates
    var id: String {
        switch self {
        case .entry: return "entry"
        case .symbol(let s): return "symbol:" + s
        case .watchlistSymbol(let s): return "watchlistSymbol:" + s
        case .heatmapStock(let stock,_): return "heatmapStock:" + stock.id
        case .holdingsShare: return "holdingsShare"
        case .allocation: return "allocation"
        case .realized(let bySymbol): return "realized:" + String(bySymbol)
        case .ledger: return "ledger"
        case .status: return "status"
        case .advisor: return "advisor"
        case .cloud: return "cloud"
        case .backup: return "backup"
        case .fullBackup: return "fullBackup"
        case .updates: return "updates"
        }
    }
}
@main struct NativeLiteApp: App {
    @StateObject private var store = PortfolioStore()
    init() { NativeTypography.register() }
    var body: some Scene {
        WindowGroup("浪理财Lite") {
            WindowPresentationHost { LiteRoot() }.environmentObject(store)
                .preferredColorScheme(store.darkMode == "dark" ? .dark : store.darkMode == "light" ? .light : nil)
                .frame(minWidth:320,minHeight:480)
        }
        .defaultSize(width:341,height:731)
        .commands {
            CommandMenu("浪理财") {
                Toggle("示例预览（不保存）",isOn:Binding(get:{store.preview},set:{store.setPreview($0)}))
                Button("本地全量备份…") { NotificationCenter.default.post(name:.showFullLocalBackup,object:nil) }
                Button("查看更新一览") { NotificationCenter.default.post(name:.showNativeWelcome,object:nil) }
                Button("刷新行情") { Task { await store.refresh() } }.keyboardShortcut("r",modifiers:.command)
                Menu("窗口尺寸") {
                    Button("Android 对照尺寸") { WindowPreset.apply(width:341,height:740) }
                        .keyboardShortcut("1",modifiers:[.command,.option])
                    Button("桌面布局") { WindowPreset.apply(width:720,height:800) }
                        .keyboardShortcut("2",modifiers:[.command,.option])
                    Button("宽屏布局") { WindowPreset.apply(width:1100,height:760) }
                        .keyboardShortcut("3",modifiers:[.command,.option])
                    Button("紧凑窗口") { WindowPreset.apply(width:320,height:480) }
                        .keyboardShortcut("4",modifiers:[.command,.option])
                }
            }
        }
    }
}
enum WindowPreset {
    @MainActor static func apply(width:CGFloat,height:CGFloat) {
        guard let window=NSApp.mainWindow ?? NSApp.keyWindow, window.sheetParent == nil else { return }
        let content=NSRect(x:0,y:0,width:width,height:height)
        var frame=window.frameRect(forContentRect:content)
        frame.origin.x=window.frame.minX
        frame.origin.y=window.frame.maxY-frame.height
        if let screen=window.screen?.visibleFrame {
            frame.origin.x=min(max(frame.minX,screen.minX),max(screen.minX,screen.maxX-frame.width))
            frame.origin.y=min(max(frame.minY,screen.minY),max(screen.minY,screen.maxY-frame.height))
        }
        window.setFrame(frame,display:true,animate:true)
    }
}
enum LiteContentLayout {
    // The Android reference renders 1 dp at 1.875 px and the Retina
    // reference renders 1 pt at 2 px. Compare logical sizes at that scale.
    static let pointsPerAndroidDP:CGFloat=0.9375
    static func androidPoints(_ dp:CGFloat) -> CGFloat { dp*pointsPerAndroidDP }
    // The overview summary and trend need more room than two list cards.
    static let splitWidth:CGFloat=960
    static let desktopWidth:CGFloat=androidPoints(600)
    static let watchlistWidth:CGFloat=androidPoints(540)
    static let expandedMaxWidth:CGFloat=1440
    static func contentWidth(_ windowWidth:CGFloat, page:LitePage) -> CGFloat {
        let limit:CGFloat = page == .overview ? .infinity : page == .holdings ? expandedMaxWidth : 1080
        return min(limit,max(0,windowWidth-22))
    }
    static func isSplit(_ width:CGFloat) -> Bool { width >= splitWidth }
    static func isCardSplit(_ width:CGFloat) -> Bool { width >= desktopWidth }
    static func isWatchlistSplit(_ width:CGFloat,windowWidth:CGFloat) -> Bool {
        width >= watchlistWidth || windowWidth >= androidPoints(580)
    }
}
struct LiteRoot: View {
    @EnvironmentObject var store: PortfolioStore
    @State private var page: LitePage = .overview
    @State private var sheet: LiteSheet?
    @State private var editingEntry:Entry?
    @State private var managedEntry:Entry?
    @State private var importReview:LedgerImportReview?
    @State private var dataNewsKeywords=false
    @State private var confirmingEntry=false
    @State private var managementError:String?
    @State private var toast: String?
    @State private var dataSection = "数据"
    @State private var heatmapFull = false
    @StateObject private var portfolioTrendPresentation = PortfolioTrendPresentation()
    // Retain the quote book without observing it at the root. The heatmap
    // subscribes only while visible and cancels its work when it disappears.
    @State private var heatmapBook=HeatmapQuoteBook()
    @State private var updateNotice:NativeVersion?
    @State private var lastNewsRetap:Date = .distantPast
    @State private var newsReset=0
    @State private var showWelcome=false
    @State private var holdingsAtTop=true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                LinearGradient(colors:[Ink.background,Ink.canvasMid,Ink.background],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
                if page == .news {
                    NewsPage(availableHeight:geo.size.height,wide:geo.size.width>=580,resetToken:newsReset).equatable()
                        .frame(maxWidth:720).padding(.horizontal,11).padding(.top,21)
                        .frame(maxWidth:.infinity)
                } else if page == .data && dataSection == "理财师" {
                    AdvisorPage(back:{dataSection="数据"},availableHeight:geo.size.height)
                        .frame(maxWidth:720).padding(.horizontal,11).padding(.top,14)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                } else if page == .heatmap {
                    HeatmapPage(book:heatmapBook,full:$heatmapFull,availableHeight:geo.size.height,availableWidth:geo.size.width,
                        open:{ sheet = .symbol($0) },openStock:{ sheet = .heatmapStock($0,$1) },
                        interactionsBlocked:isPanel || sheet != nil || showWelcome || store.error != nil || updateNotice != nil)
                        .frame(maxWidth:heatmapFull ? .infinity : 1080,maxHeight:.infinity,alignment:.topLeading)
                        .padding(.horizontal,heatmapFull ? 0 : 11)
                        .padding(.top,heatmapFull ? 0 : 14)
                        .padding(.bottom,heatmapFull ? 0 : 80)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                } else if portfolioTrendPresentation.isExpanded {
                    Color.clear
                } else {
                ScrollView {
                    let contentWidth=LiteContentLayout.contentWidth(geo.size.width,page:page)
                    VStack(alignment:.leading,spacing:14) {
                        switch page {
                        case .overview: OverviewPage(open:{ sheet = .symbol($0) }, write:{ openEntry(nil) },wide:contentWidth>=LiteContentLayout.desktopWidth,
                                                     split:LiteContentLayout.isSplit(contentWidth),
                                                     watchlistWide:LiteContentLayout.isWatchlistSplit(contentWidth,windowWidth:geo.size.width),
                                                     openWatchlist:{ sheet = .watchlistSymbol($0) })
                        case .holdings: HoldingsPage(open:{ sheet = .symbol($0) },share:{ sheet = .holdingsShare($0) },
                            allocation:{ sheet = .allocation($0) },wide:LiteContentLayout.isCardSplit(contentWidth),atTop:holdingsAtTop)
                        case .market: MarketPage(open:{ sheet = .symbol($0) },wide:contentWidth>=LiteContentLayout.desktopWidth)
                        case .heatmap: EmptyView()
                        case .news: EmptyView()
                        case .data: DataPage(section:$dataSection, open:{ item in
                            if case .entry = item { openEntry(nil) } else { sheet=item }
                        },edit:{ openEntry($0) },manage:{ managedEntry=$0; confirmingEntry=false },reviewImport:{ importReview=$0 },showNewsKeywords:{ dataNewsKeywords=true },
                            wide:LiteContentLayout.isSplit(contentWidth))
                        }
                    }
                    .frame(maxWidth:heatmapFull && page == .heatmap || page == .overview ? .infinity : (page == .holdings ? LiteContentLayout.expandedMaxWidth : 1080),alignment:.leading)
                    .padding(.horizontal,heatmapFull && page == .heatmap ? 0 : 11)
                    .padding(.top,heatmapFull && page == .heatmap ? 0 : 14)
                    .padding(.bottom,heatmapFull && page == .heatmap ? 0 : 96)
                    .frame(maxWidth:.infinity)
                    .background {
                        if page == .holdings {
                            GeometryReader { proxy in
                                Color.clear.preference(key:HoldingsAtTopPreference.self,
                                    value:proxy.frame(in:.named(mainScrollSpace)).minY >= -0.5)
                            }.allowsHitTesting(false)
                        }
                    }
                }
                .coordinateSpace(name:mainScrollSpace)
                .onPreferenceChange(HoldingsAtTopPreference.self) { top in
                    if holdingsAtTop != top { holdingsAtTop=top }
                }
                .id(page == .data ? dataSection : page.title)
                .allowsHitTesting(!portfolioTrendPresentation.isExpanded)
                .accessibilityHidden(portfolioTrendPresentation.isExpanded)
                }
                if (!heatmapFull || page != .heatmap) && !portfolioTrendPresentation.isExpanded { nav
                    .frame(maxWidth:min(DockNavigationLayout.maxWidth,max(1,geo.size.width-22)))
                    .padding(.horizontal,11).padding(.bottom,9) }
                if store.preview && page != .heatmap {
                    VStack { HStack { Spacer(); Text("示例预览").font(.caption.weight(.semibold))
                        .padding(7).background(.regularMaterial,in:Capsule()) }.padding(10); Spacer() }
                        .allowsHitTesting(false)
                }
                if let toast {
                    Text(toast).font(.system(size:13,weight:.medium)).padding(12)
                        .background(.regularMaterial,in:Capsule()).padding(.bottom,78)
                        .transition(.opacity)
                }
                if portfolioTrendPresentation.isExpanded {
                    PortfolioTrendFullscreen()
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .background { WindowPanelEscape { portfolioTrendPresentation.isExpanded=false } }
                }
            }
        }
        .environmentObject(portfolioTrendPresentation)
        .allowsHitTesting(!showWelcome && !isPanel)
        .accessibilityHidden(showWelcome || isPanel)
        .overlay {
            if showWelcome {
                GeometryReader { geo in
                    ZStack(alignment:.bottom) {
                        Color.black.opacity(0.55).ignoresSafeArea()
                        WelcomePanel(maxHeight:geo.size.height*0.84) { withAnimation(.easeOut(duration:0.18)) { showWelcome=false } }
                            .frame(maxWidth:520).padding(.horizontal,11).padding(.bottom,8)
                            .frame(maxWidth:.infinity)
                    }
                }.transition(.opacity)
            }
        }
        .overlay { activePanels }
        .environment(\.tokenStagePaused,sheet != nil || showWelcome || isPanel)
        .onReceive(NotificationCenter.default.publisher(for:.showFullLocalBackup)) { _ in
            if !isPanel && sheet==nil { sheet = .fullBackup }
        }
        .onReceive(NotificationCenter.default.publisher(for:.showNativeWelcome)) { _ in
            if sheet==nil { withAnimation(.easeOut(duration:0.18)) { showWelcome=true } }
        }
        .task {
            guard WelcomeLaunch.claim() else { return }
            try? await Task.sleep(for:.milliseconds(700))
            guard !Task.isCancelled, sheet==nil else { return }
            withAnimation(.easeOut(duration:0.18)) { showWelcome=true }
        }
        .windowSheet(item:Binding<LiteSheet?>(get:{ isPanel ? nil : sheet },set:{ sheet=$0 }),
                     width:isFullBackup ? 440 : 520,height:isFullBackup ? 370 : 640) { item in
            Group {
                switch item {
                case .entry: EmptyView()
                case .holdingsShare: EmptyView()
                case .allocation: EmptyView()
                case .realized: EmptyView()
                case .symbol: EmptyView()
                case .watchlistSymbol: EmptyView()
                case .heatmapStock: EmptyView()
                case .ledger: LedgerPage()
                case .status: EmptyView()
                case .advisor: AdvisorPage()
                case .cloud: EmptyView()
                case .backup: EmptyView()
                case .fullBackup: SnapshotPage()
                case .updates: UpdatePage()
                }
            }.environmentObject(store)
        }
        .windowSheet(isPresented:Binding(get:{store.error != nil},set:{if !$0 { store.error=nil }}),width:400,height:230) {
            WindowNoticeContent(title:"提示",message:store.error ?? "",actions:[("好",{ store.error=nil })])
        }
        .windowSheet(isPresented:Binding(get:{updateNotice != nil},set:{if !$0 { updateNotice=nil }}),width:400,height:230) {
            WindowNoticeContent(title:"发现原生版更新",message:"原生版 " + (updateNotice?.description ?? "") + " 已发布。",
                actions:[("稍后",{ updateNotice=nil }),("查看更新",{ updateNotice=nil; sheet = .updates })])
        }
        .task {
            if let result=NativeUpdateService.unreadResult() { store.error=result }
            let defaults=UserDefaults.standard
            let last=defaults.object(forKey:"lastNativeUpdateCheck") as? Date ?? .distantPast
            guard Date().timeIntervalSince(last)>86400 else { return }
            do {
                let release=try await NativeUpdateService.check()
                defaults.set(Date(),forKey:"lastNativeUpdateCheck")
                if let version=release?.version, version>NativeUpdateService.installed { updateNotice=version }
            } catch {}
        }
        .task {
            await store.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(30))
                if store.autoRefresh && !Task.isCancelled { await store.refresh() }
            }
        }
        .task(id:scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                if store.autoRefresh { _ = await store.pollRegularQuotes() }
                try? await Task.sleep(for:.seconds(5))
            }
        }
        .task(id:scenePhase) {
            guard scenePhase == .active else { store.flushLiveTrend(); return }
            while !Task.isCancelled {
                store.recordLiveTrend()
                try? await Task.sleep(for:.seconds(5))
            }
        }
        .task(id:scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.refreshPublicSources()
                try? await Task.sleep(for:.seconds(15))
            }
        }
    }
    @ViewBuilder private var activePanels:some View {
            if dataNewsKeywords {
                GeometryReader { geo in
                    EntryPanel(close:{ dataNewsKeywords=false },fitContent:true) {
                        DataNewsKeywords(close:{ dataNewsKeywords=false },scrollHeight:geo.size.height*0.56)
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if case .heatmapStock(let stock,let book)? = sheet {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil },fitContent:true) {
                        HeatmapStockDetail(stock:stock,book:book,
                            close:{ sheet=nil },panelHeight:geo.size.height*0.56).environmentObject(store)
                    }
                }.transition(.opacity)
            } else if case .watchlistSymbol(let symbol)? = sheet {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil },fitContent:true) {
                        WatchlistSymbolDetail(symbol:symbol,close:{ sheet=nil },panelHeight:geo.size.height*0.56)
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if case .symbol(let symbol)? = sheet {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil },fitContent:true) {
                        SymbolDetail(symbol:symbol,openHeatmap:{ sheet=nil; page = .heatmap },
                                     onClose:{ sheet=nil },panelHeight:geo.size.height*0.56)
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if isEntry {
                GeometryReader { geo in
                    EntryPanel(close:closeEntry) {
                        EntryEditor(existing:editingEntry,maxBodyHeight:geo.size.height*0.56,onSaved:{ page = .data; dataSection="交易流水" },onCancel:closeEntry)
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if isStatus {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil }) {
                        StatusPage(scrollHeight:geo.size.height*0.56,close:{ sheet=nil })
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if let review=importReview {
                EntryPanel(close:{ importReview=nil }) {
                    LedgerImportPanel(review:review,cancel:{ importReview=nil },confirm:{
                        do {
                            guard store.data.entries==review.base else { throw LedgerError.format }
                            // The plan retains local order and contains only new entries.
                            try store.replaceEntries(review.plan.additions,merge:true)
                            showToast("已导入 \(review.plan.additions.count) 条流水")
                            importReview=nil
                            Task { await store.refresh() }
                        } catch { importReview=nil; store.error=error.localizedDescription }
                    })
                }.transition(.opacity)
            } else if case .holdingsShare(let positions)? = sheet {
                EntryPanel(close:{ sheet=nil }) {
                    HoldingsSharePanel(positions:positions,quotes:HoldingQuoteSelection.quotes(positions,store:store),fx:store.data.fx,
                        currency:store.currency,sample:store.preview,
                        heldDays:positions.count == 1 ? positions.first.flatMap {store.state.heldDays($0)} : nil,
                        sessionLabel:positions.count == 1 ? positions.first.flatMap {
                            store.compactSession($0.symbol,regularOnly:store.isRowRegular($0.symbol))?.rawValue
                        } : nil,close:{ sheet=nil },completed:showToast)
                }.transition(.opacity)
            } else if case .realized(let bySymbol)? = sheet {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil }) {
                        RealizedDetail(bySymbol:bySymbol,maxHeight:geo.size.height*0.56,close:{ sheet=nil })
                            .environmentObject(store)
                    }
                }.transition(.opacity)
            } else if case .allocation(let slices)? = sheet {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil }) {
                        AllocationDetailPanel(slices:slices,maxHeight:geo.size.height*0.56,close:{ sheet=nil })
                    }
                }.transition(.opacity)
            } else if isCloud {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil }) {
                        CloudActionPanel(height:geo.size.height,close:{ sheet=nil }).environmentObject(store)
                    }
                }.transition(.opacity)
            } else if isRecovery {
                GeometryReader { geo in
                    EntryPanel(close:{ sheet=nil }) {
                        LocalRecoveryPanel(height:geo.size.height,close:{ sheet=nil },restored:{ showToast("备份已恢复") }).environmentObject(store)
                    }
                }.transition(.opacity)
            } else if let entry=managedEntry {
                EntryPanel(close:closeManagement,fitContent:true) {
                    LedgerActionPanel(entry:entry,confirming:confirmingEntry,error:managementError,edit:{
                        closeManagement(); openEntry(entry)
                    },proceed:{ managementError=nil; confirmingEntry=true },confirm:{
                        do {
                            try store.setVoided(entry.id,!entry.voided)
                            showToast(entry.voided ? "已恢复" : "已作废")
                        } catch { managementError=error.localizedDescription; return }
                        closeManagement()
                    },cancel:closeManagement)
                }.transition(.opacity)
            }
    }
    private func showToast(_ message:String) {
        toast=message
        Task {
            try? await Task.sleep(for:.seconds(2))
            if toast==message { toast=nil }
        }
    }
    private func openEntry(_ entry:Entry?) {
        editingEntry=entry
        sheet = .entry
    }
    private func closeEntry() {
        sheet=nil
        editingEntry=nil
    }
    private var isStatus:Bool {
        if case .status? = sheet { return true }
        return false
    }
    private var isSymbol:Bool {
        if case .symbol? = sheet { return true }
        if case .watchlistSymbol? = sheet { return true }
        if case .heatmapStock? = sheet { return true }
        return false
    }
    private func closeManagement() { managedEntry=nil; confirmingEntry=false; managementError=nil }
    private var isFullBackup:Bool {
        if case .fullBackup? = sheet { return true }
        return false
    }
    private var isCloud:Bool {
        if case .cloud? = sheet { return true }
        return false
    }
    private var isRecovery:Bool {
        if case .backup? = sheet { return true }
        return false
    }
    private var isHoldingShare:Bool {
        if case .holdingsShare? = sheet { return true }
        return false
    }
    private var isRealized:Bool {
        if case .realized? = sheet { return true }
        return false
    }
    private var isAllocation:Bool {
        if case .allocation? = sheet { return true }
        return false
    }
    private var isPanel:Bool { dataNewsKeywords || isSymbol || isEntry || isStatus || isRecovery || isCloud || isHoldingShare || isRealized || isAllocation || managedEntry != nil || importReview != nil }
    private var isEntry:Bool {
        if case .entry? = sheet { return true }
        return false
    }
    private var nav: some View {
        DockNavigation(page:page) { selectPage($0) }
    }
    private func selectPage(_ item:LitePage) {
        if item==page {
            if item == .news {
                let now=Date()
                if now.timeIntervalSince(lastNewsRetap)<0.42 { newsReset += 1; lastNewsRetap = .distantPast }
                else { lastNewsRetap=now }
            }
            return
        }
        lastNewsRetap = .distantPast
        // The dock animates its retained layer independently. Animating the
        // entire page insertion can composite every chart and row at once.
        var transaction=Transaction(animation:nil)
        transaction.disablesAnimations=true
        withTransaction(transaction) {
            page=item
            if item == .data { dataSection="数据" }
        }
    }
    private var geoShowsLabels: Bool { false }
}
