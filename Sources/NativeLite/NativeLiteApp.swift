import SwiftUI
import UpdateSupport
import AppKit

enum LitePage: Int, CaseIterable {
    case overview, holdings, market, heatmap, news, data
    var title: String { ["总览","明细","市场","热力图","市场消息","数据"][rawValue] }
    var icon: String { ["wallet.bifold","chart.pie","chart.line.uptrend.xyaxis","square.grid.2x2","text.bubble","slider.horizontal.3"][rawValue] }
}
enum LiteSheet: Identifiable {
    case entry, symbol(String), holdingsShare([Position]), allocation([AllocationSlice]), realized(Bool), ledger, status, advisor, cloud, backup, fullBackup, updates
    var id: String {
        switch self {
        case .entry: return "entry"
        case .symbol(let s): return "symbol:" + s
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
            LiteRoot().environmentObject(store)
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
                    Button("宽屏布局") { WindowPreset.apply(width:1100,height:760) }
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
struct LiteRoot: View {
    @EnvironmentObject var store: PortfolioStore
    @State private var page: LitePage = .overview
    @State private var sheet: LiteSheet?
    @State private var editingEntry:Entry?
    @State private var managedEntry:Entry?
    @State private var importReview:LedgerImportReview?
    @State private var confirmingEntry=false
    @State private var toast: String?
    @State private var dataSection = "数据"
    @State private var heatmapFull = false
    @State private var updateNotice:NativeVersion?
    @State private var lastNewsRetap:Date = .distantPast
    @State private var newsReset=0
    @State private var showWelcome=false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                LinearGradient(colors:[Ink.background,Ink.canvasMid,Ink.background],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
                if page == .news {
                    NewsPage(availableHeight:geo.size.height,availableWidth:geo.size.width,resetToken:newsReset)
                        .frame(maxWidth:720).padding(.horizontal,11).padding(.top,21)
                        .frame(maxWidth:.infinity)
                } else if page == .data && dataSection == "理财师" {
                    AdvisorPage(back:{dataSection="数据"},availableHeight:geo.size.height)
                        .frame(maxWidth:720).padding(.horizontal,11).padding(.top,14)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                } else {
                ScrollView {
                    VStack(alignment:.leading,spacing:14) {
                        switch page {
                        case .overview: OverviewPage(open:{ sheet = .symbol($0) }, write:{ openEntry(nil) },wide:min(1080,geo.size.width-22)>=600)
                        case .holdings: HoldingsPage(open:{ sheet = .symbol($0) },share:{ sheet = .holdingsShare($0) },
                            allocation:{ sheet = .allocation($0) },wide:min(1080,geo.size.width-22)>=600)
                        case .market: MarketPage(open:{ sheet = .symbol($0) },wide:min(1080,geo.size.width-22)>=600)
                        case .heatmap: HeatmapPage(full:$heatmapFull,availableHeight:geo.size.height,availableWidth:geo.size.width,open:{ sheet = .symbol($0) })
                        case .news: EmptyView()
                        case .data: DataPage(section:$dataSection, open:{ item in
                            if case .entry = item { openEntry(nil) } else { sheet=item }
                        },edit:{ openEntry($0) },manage:{ managedEntry=$0; confirmingEntry=false },reviewImport:{ importReview=$0 })
                        }
                    }
                    .frame(maxWidth:heatmapFull && page == .heatmap ? .infinity : 1080,alignment:.leading)
                    .padding(.horizontal,heatmapFull && page == .heatmap ? 0 : 11)
                    .padding(.top,heatmapFull && page == .heatmap ? 0 : 14)
                    .padding(.bottom,heatmapFull && page == .heatmap ? 0 : 96)
                    .frame(maxWidth:.infinity)
                }
                .id(page == .data ? dataSection : page.title)
                }
                if !heatmapFull || page != .heatmap { nav
                    .frame(maxWidth:min(560,geo.size.width-22))
                    .padding(.horizontal,11).padding(.bottom,9) }
                if store.preview {
                    VStack { HStack { Spacer(); Text("示例预览").font(.caption.weight(.semibold))
                        .padding(7).background(.regularMaterial,in:Capsule()) }.padding(10); Spacer() }
                        .allowsHitTesting(false)
                }
                if let toast {
                    Text(toast).font(.system(size:13,weight:.medium)).padding(12)
                        .background(.regularMaterial,in:Capsule()).padding(.bottom,78)
                        .transition(.opacity)
                }
            }
        }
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
        .sheet(item:Binding<LiteSheet?>(get:{ isPanel ? nil : sheet },set:{ sheet=$0 })) { item in
            Group {
                switch item {
                case .entry: EmptyView()
                case .holdingsShare: EmptyView()
                case .allocation: EmptyView()
                case .realized: EmptyView()
                case .symbol(let symbol):
                    SymbolDetail(symbol:symbol,openHeatmap:{ sheet=nil; page = .heatmap })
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
        .alert("提示",isPresented:Binding(get:{store.error != nil},set:{if !$0 { store.error = nil }})) {
            Button("好") { store.error = nil }
        } message: { Text(store.error ?? "") }
        .alert("发现原生版更新",isPresented:Binding(get:{updateNotice != nil},set:{if !$0 { updateNotice=nil }})) {
            Button("查看更新") { updateNotice=nil; sheet = .updates }
            Button("稍后",role:.cancel) { updateNotice=nil }
        } message: { Text("原生版 " + (updateNotice?.description ?? "") + " 已发布。") }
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
            if isEntry {
                GeometryReader { geo in
                    EntryPanel(close:closeEntry) {
                        EntryEditor(existing:editingEntry,maxBodyHeight:geo.size.height*0.50,onSaved:{ page = .data; dataSection="交易流水" },onCancel:closeEntry)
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
                    HoldingsSharePanel(positions:positions,quotes:store.valuationQuotes,fx:store.data.fx,
                        currency:store.currency,sample:store.preview,close:{ sheet=nil },completed:showToast)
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
                EntryPanel(close:closeManagement) {
                    LedgerActionPanel(entry:entry,confirming:confirmingEntry,edit:{
                        closeManagement(); openEntry(entry)
                    },proceed:{ confirmingEntry=true },confirm:{
                        do {
                            try store.setVoided(entry.id,!entry.voided)
                            showToast(entry.voided ? "已恢复" : "已作废")
                        } catch { store.error=error.localizedDescription }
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
    private func closeManagement() { managedEntry=nil; confirmingEntry=false }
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
    private var isPanel:Bool { isEntry || isStatus || isRecovery || isCloud || isHoldingShare || isRealized || isAllocation || managedEntry != nil || importReview != nil }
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
        withAnimation(.spring(response:0.3,dampingFraction:0.82)) {
            page=item
            if item == .data { dataSection="数据" }
        }
    }
    private var geoShowsLabels: Bool { false }
}
