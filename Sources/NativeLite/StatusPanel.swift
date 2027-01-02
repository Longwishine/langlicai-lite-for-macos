import SwiftUI

struct StatusPage:View {
    @EnvironmentObject var store:PortfolioStore
    let scrollHeight:CGFloat
    let close:()->Void
    @State private var checking=false
    @State private var completed:Date?
    @AppStorage("yahooEquityHistoryFallback") private var yahooHistoryFallback=false
    private var busy:Bool { checking || store.busy }
    private var summary:String {
        let mode=store.autoRefresh ? "自动刷新中" : "自动刷新已停"
        if busy { return mode+" · 拉取最新数据…" }
        if let completed { return mode+" · 已刷新 "+completed.formatted(date:.omitted,time:.standard) }
        return mode+" · 各源最近状态"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity)
            Text("数据状态").font(.system(size:20,weight:.bold))
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        Text(summary).font(.system(size:12)).foregroundStyle(Ink.muted)
                        Spacer(minLength:4)
                        Button { refresh() } label: {
                            Label(busy ? "刷新中" : "刷新",systemImage:"arrow.clockwise")
                                .font(.system(size:13,weight:.semibold))
                                .padding(.horizontal,12).frame(height:38)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:13))
                        }.buttonStyle(.plain).disabled(busy)
                    }
                    HStack {
                        VStack(alignment:.leading,spacing:3) {
                            Text("自动刷新").font(.system(size:13.5,weight:.bold))
                            Text(store.autoRefresh ? "前台定时更新行情" : "仅手动刷新行情")
                                .font(.system(size:11)).foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        Toggle("",isOn:$store.autoRefresh).labelsHidden().toggleStyle(StatusSwitchStyle())
                            .accessibilityLabel("自动刷新")
                            .onChange(of:store.autoRefresh) { _,enabled in
                                if enabled { Task { await store.refresh() } }
                            }
                    }.padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:3) {
                            Text("美股个股历史备用源").font(.system(size:13,weight:.semibold))
                            Text("开启后，腾讯缺少历史 K 线时会将美股代码发送至 Yahoo Finance 查询。")
                                .font(.system(size:11)).foregroundStyle(Ink.muted)
                        }
                        Spacer(minLength:4)
                        Toggle("",isOn:$yahooHistoryFallback).labelsHidden().toggleStyle(StatusSwitchStyle())
                            .accessibilityLabel("美股个股历史备用源")
                    }.padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                    group("核心行情") {
                        row("持仓与自选报价","腾讯",key:"quotes")
                        row("盘中分时","腾讯",idle:"按需")
                        row("美股分时补盲","百度",idle:"平盘触发")
                        row("个股 K 线",yahooHistoryFallback ? "腾讯 / Yahoo" : "腾讯",idle:"按需")
                        row("组合走势回填",yahooHistoryFallback ? "腾讯 / Yahoo" : "腾讯",idle:"按需")
                        row("自选搜索联想","腾讯 Smartbox",idle:"按需")
                        row("代币池速览","腾讯",idle:"按需")
                    }
                    group("美股盘前盘后与夜盘") {
                        TimelineView(.periodic(from:.now,by:15)) { context in
                            extendedRows("盘前",phase:.pre,now:context.date)
                            extendedRows("盘后",phase:.post,now:context.date)
                            extendedRows("夜盘",phase:.night,now:context.date)
                        }
                    }
                    group("休市与周末") {
                        row("周末行情","PERP / 现货参考",key:"weekend",idle:"非休市")
                    }
                    group("市场、汇率与热力图") {
                        row("全球指数","腾讯",key:"indices")
                        row("沪深与恒生科技","腾讯",key:"extraIndices")
                        row("指数分时与 K 线","腾讯 / Yahoo",idle:"按需")
                        row("美元汇率",store.data.fx.map {"CNY "+decimalText($0.cny)+" · HKD "+decimalText($0.hkd)} ?? "腾讯",key:"fx")
                        row("热力图行情与盘口","腾讯",key:"map",idle:"按需")
                        row("热力图延长秒开","TradingView / BOATS",key:"mapExtended",idle:"按需")
                        row("热力图 5 分钟","腾讯 / 百度 / TradingView",key:"mapMinutes",idle:"按需")
                        row("热力图区间涨跌","腾讯直读 / 前复权",key:"mapDaily",idle:"按需")
                        row("个股异动解读","Finviz",idle:"按需")
                    }
                    group("快讯、外媒与社区") {
                        row("华尔街见闻","快讯",key:"wscn")
                        row("金十数据","快讯",key:"jin10")
                        row("财联社","快讯",key:"cls")
                        row("同花顺","快讯",key:"ths")
                        row("腾讯自选股","关注个股",key:"qqNews",idle:"按持仓")
                        row("外媒聚合","公开 RSS",key:"original",idle:"按需")
                        row("持仓论坛","东方财富股吧",idle:"按持仓")
                    }
                    group("内置服务") {
                        row("标题与异动翻译","有道 / Google",idle:"按需")
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.scrollBounceBehavior(.basedOnSize)
                .frame(height:max(80,scrollHeight))
            Button(action:close) {
                Text("关闭").font(.system(size:15,weight:.bold))
                    .frame(maxWidth:.infinity,minHeight:48*0.9375)
                    .background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
                    .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
            }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
            .foregroundStyle(Ink.text)
    }
    private static func time(_ date:Date) -> String {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="HH:mm:ss"
        return f.string(from:date)
    }
    private func refresh() {
        guard !busy else { return }
        checking=true
        Task {
            async let quotes:Void=store.refresh()
            async let indices:Void=store.refreshIndices()
            async let news:Void=store.refreshNews()
            _ = await (quotes,indices,news)
            completed=Date(); checking=false
        }
    }
    @ViewBuilder private func extendedRows(_ title:String,phase:ExchangeCalendar.Phase,now:Date) -> some View {
        let active=ExchangeCalendar.phase(now)==phase
        let symbols=QuoteUniverse.symbols(entries:store.data.entries,holdings:store.state.holdings,
            watchlist:store.data.watchlist,now:now).filter { currencyForSymbol($0) == .usd }
        let clock=ExtendedMark.Clock(now:now)
        let marks=store.extendedQuotes.filter { symbols.contains($0.key) && $0.value.isCurrent(clock:clock) }.map(\.value)
        let requested=store.feedReports["extended"].map { report in
            guard let start=clock.began else { return false }
            return report.checked>=start && report.checked<=now
        } ?? false
        ForEach(ExtendedFeedProvider.forPhase(phase),id:\.self) { provider in
            let evidence:[ExtendedFeedEvidence] = phase == .night ? symbols.compactMap { symbol in
                guard let report=store.nightReports[symbol], report.isCurrent(at:now),
                      let state=report.sources.first(where:{$0.key.rawValue==provider.rawValue})?.value else { return nil }
                return ExtendedFeedEvidence(rawValue:state.rawValue)
            } : []
            let row=ExtendedFeedPresentation.make(provider:provider,phase:phase,active:active,
                advanced:store.advanced,expected:symbols.count,marks:marks,evidence:evidence,requested:requested)
            line(title+" · "+provider.title,row.detail,status:row.status,detail:nil,positive:row.positive)
        }
    }
    private func group<Content:View>(_ title:String,@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:12,weight:.bold)).foregroundStyle(Ink.muted)
            VStack(spacing:0,content:content).padding(.horizontal,12)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:15))
        }
    }
    private func row(_ title:String,_ provider:String,key:String?=nil,idle:String="待请求") -> some View {
        let report=key.flatMap {store.feedReports[$0]}
        let status=report.map {$0.failed ? "失败" : $0.count==0 ? (key=="quotes" && $0.expected==0 ? "无缓存" : "无数据") : "正常"} ?? idle
        let detail=report.map { r in
            let count=r.expected.map {"\(r.count)/\($0)"} ?? "\(r.count) 条"
            return count+" · "+Self.time(r.checked)
        }
        return line(title,provider,status:status,detail:detail)
    }
    private func line(_ title:String,_ provider:String,status:String,detail:String?,positive:Bool=false) -> some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:3) {
                HStack {
                    Text(title).font(.system(size:13.5,weight:.bold))
                    Spacer(minLength:4)
                    Text(status).font(.system(size:12))
                        .foregroundStyle(status=="正常" || positive ? Ink.up : status=="失败" ? Ink.down : Ink.muted)
                }
                Text([provider,detail].compactMap {$0}.joined(separator:" · "))
                    .font(.system(size:11)).foregroundStyle(Ink.muted)
            }.padding(.vertical,9)
            Rectangle().fill(Ink.stroke).frame(height:0.5)
        }
    }
}

struct StatusSwitchStyle:ToggleStyle {
    func makeBody(configuration:Configuration) -> some View {
        Button { withAnimation(.easeInOut(duration:0.18)) { configuration.isOn.toggle() } } label: {
            Capsule().fill(configuration.isOn ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.adaptive(0x3e4148,0xd6dbe4))
                .overlay(Capsule().strokeBorder(Ink.adaptive(0x565960,0xbfc5cf),lineWidth:0.7))
                .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                    Circle().fill(configuration.isOn ? Ink.adaptive(0x16181c,0xffffff) : .white)
                        .frame(width:24,height:24).padding(3)
                }.frame(width:49,height:30)
        }.buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? "开" : "关")
    }
}
