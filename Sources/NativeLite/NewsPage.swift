import SwiftUI

struct NewsHeadline: Equatable {
    let title: String
    var summary = ""
    static func wrappingTitle(_ text:String) -> String {
        let chars=Array(text)
        func han(_ c:Character) -> Bool {
            guard let v=c.unicodeScalars.first?.value else { return false }
            return (0x4e00...0x9fff).contains(v) || (0x3400...0x4dbf).contains(v)
        }
        var result=""
        for i in chars.indices {
            result.append(chars[i])
            if i+1<chars.count, han(chars[i]), han(chars[i+1]) || chars[i+1].isNumber {
                result.append("\u{200B}")
            }
        }
        return result
    }
    static func split(_ text: String) -> Self {
        let raw=text.trimmingCharacters(in:.whitespacesAndNewlines)
        if raw.first == "【", let end=raw.firstIndex(of:"】") {
            let n=raw.distance(from:raw.startIndex,to:end)
            if (9...70).contains(n) {
                return Self(title:String(raw[raw.index(after:raw.startIndex)..<end]),
                            summary:String(raw[raw.index(after:end)...]).trimmingCharacters(in:.whitespacesAndNewlines))
            }
        }
        if raw.count > 52, let end=raw.firstIndex(where:{ "。！？".contains($0) }) {
            let n=raw.distance(from:raw.startIndex,to:end)
            let after=raw.index(after:end)
            if (12...59).contains(n), raw.distance(from:end,to:raw.endIndex)>9,
               after < raw.endIndex, !"”’」』".contains(raw[after]) {
                return Self(title:String(raw[...end]),summary:String(raw[after...]).trimmingCharacters(in:.whitespacesAndNewlines))
            }
        }
        return Self(title:raw)
    }
}

enum NewsEditionClock {
    static func dayLabel(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date,inSameDayAs:now) { return "今天" }
        if let yesterday=calendar.date(byAdding:.day,value:-1,to:now), calendar.isDate(date,inSameDayAs:yesterday) { return "昨天" }
        let f=DateFormatter()
        f.locale=Locale(identifier:"zh_CN"); f.calendar=calendar
        f.dateFormat=calendar.component(.year,from:date)==calendar.component(.year,from:now) ? "M月d日 E" : "yyyy年M月d日 E"
        return f.string(from:date)
    }
    static func time(_ date: Date) -> String {
        let f=DateFormatter(); f.dateFormat="HH:mm"; return f.string(from:date)
    }
}

struct NewsPage: View, Equatable {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.colorScheme) private var scheme
    let availableHeight: CGFloat
    let wide: Bool
    var resetToken:Int=0
    static func == (lhs:Self,rhs:Self) -> Bool {
        lhs.availableHeight == rhs.availableHeight && lhs.wide == rhs.wide && lhs.resetToken == rhs.resetToken
    }
    @AppStorage("readNewsIDs") private var readIDs=""
    @AppStorage("newsPreferences") private var preferences=""
    @State private var settings=false
    @State private var reader:NewsItem?
    @State private var selectedIndex:MarketIndex?
    @State private var selectedSymbol:String?
    @State private var channel="关注"
    @State private var query=""
    @State private var searching=false
    @State private var loading=true
    @State private var updated:[String:Date]=[:]
    @State private var failed:Set<String>=[]
    @State private var limit=100
    @State private var translations:[String:String]=[:]
    @State private var originalShown:Set<String>=[]
    @State private var translating:Set<String>=[]
    @State private var translationError:String?
    @State private var deleting:NewsItem?
    @State private var shareFeedback:String?
    @State private var feedbackTask:Task<Void,Never>?
    @State private var positions:[String:String]=[:]
    @State private var previous:[String:[String]]=[:]
    @State private var pending:[String:Int]=[:]
    private let channels=["关注","快讯","外媒","论坛","收藏"]
    private var rules:NewsPreferences { .decode(preferences) }
    private func isForum(_ item:NewsItem) -> Bool { item.id.hasPrefix("guba:") || item.id.hasPrefix("em:") }
    private func items(rules:NewsPreferences) -> [NewsItem] {
        let list:[NewsItem]
        switch channel {
        case "关注":
            let holdings=store.state.holdings, matcher=rules.matcher(positions:holdings)
            let symbols=Set(holdings.map(\.symbol).filter {!rules.suppressed.contains(NewsPreferences.key($0))})
            list=store.news.filter {!isForum($0) && (($0.symbol.map { symbols.contains($0) } ?? false) || matcher.matches($0.title)) }
        case "外媒": list=store.news.filter {$0.id.hasPrefix("rss:")}
        case "论坛": list=store.news.filter {isForum($0)}
        case "收藏": list=store.data.bookmarks
        default: list=store.news.filter {!$0.id.hasPrefix("rss:") && !isForum($0)}
        }
        return list.filter { rules.allows($0) && (query.isEmpty || ($0.title+" "+$0.source+" "+($0.symbol ?? "")).localizedCaseInsensitiveContains(query)) }
    }
    private var position:Binding<String?> {
        let selected=channel
        return Binding(get:{positions[selected]},set:{positions[selected]=$0})
    }
    var body:some View {
        let visible=items(rules:rules)
        let tickerMatcher=NewsTickerDirectory.Matcher(positions:store.state.holdings)
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:2) {
                Text("市场消息").font(NativeTypography.heading(24.5)).offset(y:0.5)
                Spacer()
                Button { searching.toggle(); if !searching { query="" } } label:{ newsIcon("magnifyingglass") }.buttonStyle(.plain).help("搜索新闻")
                Button { Task { await reload(channel) } } label:{ newsIcon("arrow.clockwise") }.buttonStyle(.plain).help("刷新新闻")
                Button { settings=true } label:{ newsIcon("ellipsis") }.buttonStyle(.plain).help("新闻设置")
            }.padding(.leading,8).frame(height:44).offset(y:-8)
            HStack(spacing:12) {
                ForEach(channels,id:\.self) { c in
                    Button { select(c) } label: {
                        VStack(spacing:5) {
                            Text(c).font(.system(size:14,weight:channel==c ? .bold : .medium))
                                .foregroundStyle(channel==c ? Ink.text : Ink.muted)
                                .offset(y:-6)
                            Capsule().fill(channel==c ? Ink.text : .clear).frame(width:26,height:3)
                        }.fixedSize(horizontal:true,vertical:false)
                    }.buttonStyle(.plain)
                }
                Spacer(minLength:0)
                if channel != "收藏" {
                    Button { Task { await reload(channel) } } label: {
                        Text(loading ? "更新中" : failed.contains(channel) ? "更新失败 · 重试" :
                             updated[channel].map { NewsEditionClock.time($0)+" 更新" } ?? "")
                            .font(.system(size:11)).foregroundStyle(Ink.muted).lineLimit(1)
                            .offset(y:-6)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,6)
                .overlay(alignment:.bottom) {
                    Rectangle().fill(Ink.stroke).frame(height:0.5).padding(.top,2).allowsHitTesting(false)
                }
            if searching { TextField("搜索标题、代码或来源",text:$query).textFieldStyle(.roundedBorder) }
            ScrollView {
                if channel=="论坛" && wide {
                    LazyVGrid(columns:[GridItem(.flexible(),alignment:.top),GridItem(.flexible(),alignment:.top)],alignment:.leading,spacing:8) {
                        ForEach(Array(visible.prefix(limit))) { item in
                            story(item,lead:false,tickerMatcher:tickerMatcher).id(item.id)
                        }
                    }.scrollTargetLayout().padding(.bottom,96)
                } else {
                LazyVStack(alignment:.leading,spacing:0) {
                    if visible.isEmpty {
                        NewsEmptyPanel(channel:channel,loading:loading,failed:failed.contains(channel),query:query) {
                            if !query.isEmpty { query="" }
                            else if channel=="收藏" || channel=="关注" { select("快讯") }
                            else { Task { await reload(channel) } }
                        }.frame(height:max(260,availableHeight-185))
                    }
                    ForEach(Array(visible.prefix(limit).enumerated()),id:\.element.id) { i,item in
                        let lead=i==0 && query.isEmpty && channel != "收藏" && !isForum(item)
                        if !lead && (i==0 || !Calendar.current.isDate(item.date,inSameDayAs:visible[i-1].date)) {
                            Text(NewsEditionClock.dayLabel(item.date)).font(.caption.weight(.semibold))
                                .foregroundStyle(Ink.muted).padding(.top,16).padding(.bottom,4)
                        }
                        story(item,lead:lead,tickerMatcher:tickerMatcher)
                            .id(item.id)
                    }
                    if visible.count > limit {
                        Button("加载更多") { limit += 100 }.frame(maxWidth:.infinity).padding(12)
                    }
                }.scrollTargetLayout().padding(.bottom,96)
                }
            }
            .scrollPosition(id:position,anchor:.top)
            .overlay(alignment:.top) {
                if let count=pending[channel], count>0, let first=visible.first {
                    Button {
                        pending[channel]=nil
                        withAnimation(.easeOut(duration:0.2)) { positions[channel]=first.id }
                    } label: {
                        Label("\(count) 条新消息",systemImage:"arrow.up")
                            .font(.caption.weight(.semibold)).padding(.horizontal,12).padding(.vertical,7)
                            .background(.regularMaterial,in:Capsule())
                    }.buttonStyle(.plain).padding(6)
                }
            }
            .id(channel)
            .simultaneousGesture(DragGesture(minimumDistance:35).onEnded { value in
                guard abs(value.translation.width)>70, abs(value.translation.width)>abs(value.translation.height),
                      let i=channels.firstIndex(of:channel) else { return }
                let next=i+(value.translation.width<0 ? 1 : -1)
                if channels.indices.contains(next) { select(channels[next]) }
            })
        }
        .frame(maxHeight:.infinity,alignment:.top)
        .onChange(of:visible.map(\.id),initial:true) { _,ids in
            if let old=previous[channel], let head=old.first, let index=ids.firstIndex(of:head), index>0,
               let current=positions[channel], current != head {
                pending[channel]=(pending[channel] ?? 0)+index
            }
            previous[channel]=ids
        }
        .onChange(of:resetToken) { _,_ in
            pending[channel]=nil
            if let first=items(rules:rules).first { withAnimation(.easeOut(duration:0.2)) { positions[channel]=first.id } }
            Task { await reload(channel) }
        }
        .onChange(of:query) { _,_ in limit=100; positions[channel]=nil; pending[channel]=nil }
        .task(id:channel) {
            limit=100
            await reload(channel)
            if channel == "外媒" && !Task.isCancelled { await pretranslate() }
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(90))
                guard !Task.isCancelled else { break }
                if store.autoRefresh && channel != "收藏" { await reload(channel) }
            }
        }
        .windowSheet(item:$selectedIndex,width:500,height:410) { IndexDetail(index:$0) }
        .windowSheet(isPresented:Binding(get:{selectedSymbol != nil},set:{if !$0 { selectedSymbol=nil }}),width:500,height:640) {
            if let symbol=selectedSymbol { SymbolDetail(symbol:symbol).environmentObject(store) }
        }
        .windowSheet(item:$reader,width:700,height:760) { NewsReader(item:$0).environmentObject(store) }
        .windowSheet(isPresented:$settings,width:380,height:WindowChoiceLayout.preferredHeight(actionCount:store.news.isEmpty ? 3 : 4)) { NewsSettings().environmentObject(store) }
        .overlay(alignment:.bottom) {
            if let shareFeedback {
                Text(shareFeedback).font(.caption.weight(.medium)).padding(10)
                    .background(.regularMaterial,in:Capsule()).padding(.bottom,82)
                    .allowsHitTesting(false)
            }
        }
        .windowSheet(isPresented:Binding(get:{deleting != nil},set:{if !$0 { deleting=nil }}),width:400,height:230) {
            WindowNoticeContent(title:"删除这条新闻？",message:"删除后将从本机资讯归档移除。",actions:[
                ("取消",{ deleting=nil }),
                ("删除",{
                    if let id=deleting?.id {
                        do {
                            try store.deleteNews(id)
                            readIDs=readIDs.split(separator:"|").map(String.init).filter {$0 != id}.joined(separator:"|")
                            if !readIDs.isEmpty { readIDs="|"+readIDs+"|" }
                        } catch { store.error=error.localizedDescription }
                    }
                    deleting=nil
                })
            ])
        }
        .windowSheet(isPresented:Binding(get:{translationError != nil},set:{if !$0 { translationError=nil }}),width:400,height:230) {
            WindowNoticeContent(title:"翻译",message:translationError ?? "",actions:[("好",{ translationError=nil })])
        }
    }
    private func select(_ c:String) {
        guard c != channel else { return }
        channel=c; query=""; searching=false; limit=100; loading=false
    }
    private func newsIcon(_ name:String) -> some View {
        Image(systemName:name).font(.system(size:21,weight:.regular))
            .frame(width:40,height:42).contentShape(Rectangle())
    }
    @ViewBuilder private func story(_ item:NewsItem,lead:Bool,tickerMatcher:NewsTickerDirectory.Matcher) -> some View {
        let forum=isForum(item)
        let shown=originalShown.contains(item.id) ? item.title : translations[item.id] ?? item.title
        let copy=NewsHeadline.split(shown)
        let saved=store.data.bookmarks.contains {$0.id==item.id}
        let liked=store.data.likedNews?.contains(item.id) ?? false
        VStack(alignment:.leading,spacing:lead ? 6 : 8) {
            if forum {
                let kicker=item.source.replacingOccurrences(of:"东财股吧",with:"").trimmingCharacters(in:CharacterSet(charactersIn:" ·"))
                if !kicker.isEmpty { Text(kicker).font(.caption).foregroundStyle(Ink.muted) }
            }
            if lead {
                Text("最新   ·   "+NewsEditionClock.time(item.date)).font(.system(size:12.2,weight:.bold))
                    .foregroundStyle(Ink.text).padding(.bottom,6)
            }
            Button {
                var ids=readIDs.split(separator:"|").map(String.init).filter {$0 != item.id}
                ids.append(item.id); readIDs="|"+ids.suffix(500).joined(separator:"|")+"|"
                reader=item
            } label: {
                Text(NewsHeadline.wrappingTitle(copy.title))
                    .font(forum ? .system(size:15) : NativeTypography.heading(lead ? 19.55 : 15.4))
                    .foregroundStyle(readIDs.contains("|"+item.id+"|") ? Ink.muted : Ink.text)
                    .multilineTextAlignment(.leading).lineSpacing(lead ? 8.5 : 7.5)
                    .lineLimit(lead ? 5 : forum ? 4 : 3).frame(maxWidth:.infinity,alignment:.leading)
            }.buttonStyle(.plain).accessibilityLabel(copy.title)
            if !copy.summary.isEmpty {
                Text(copy.summary).font(.system(size:13.1)).foregroundStyle(Ink.muted).lineSpacing(2.8).lineLimit(2)
            }
            let countries=CountryIndexMatcher.detect(item.title)
            if !countries.isEmpty {
                HStack(spacing:5) {
                    ForEach(countries) { country in
                        Button {
                            selectedIndex=store.indices.first(where:{$0.id==country.indexCode}) ??
                                MarketIndex(id:country.indexCode,name:country.indexName,region:"",value:"—",change:"",status:"")
                            Task { await store.refreshIndices() }
                        } label: {
                            HStack(spacing:4) {
                                IndexFlag(code:country.flagCode,width:13.1)
                                Text(country.label).font(.system(size:9.4))
                            }.padding(.horizontal,5).padding(.vertical,2)
                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain).help("查看"+country.indexName+"分时")
                    }
                }.padding(.top,lead ? 2 : 0)
            }
            HStack(spacing:forum ? 8 : 0) {
                Text(lead ? item.source : NewsEditionClock.time(item.date)+(forum ? "" : "    "+item.source))
                    .font(.system(size:12)).foregroundStyle(Ink.muted)
                    .lineLimit(1).fixedSize(horizontal:true,vertical:false)
                Spacer(minLength:2)
                ForEach(tickerMatcher.tickers(item.title,fallback:item.symbol),id:\.self) { symbol in
                    Button { selectedSymbol=symbol } label: {
                        HStack(spacing:4) {
                            StockBadge(symbol:symbol,size:15)
                            Text(symbol).font(.system(size:forum ? 10 : 9.5,weight:.bold)).lineLimit(1).fixedSize(horizontal:true,vertical:false)
                        }.padding(.horizontal,forum ? 5 : 4).padding(.vertical,3).fixedSize(horizontal:true,vertical:false)
                            .background(Ink.pill,in:RoundedRectangle(cornerRadius:8.5))
                            .overlay(RoundedRectangle(cornerRadius:8.5).strokeBorder(Ink.stroke,lineWidth:0.5))
                    }.buttonStyle(.plain).padding(.leading,forum ? 0 : 4).help("查看"+symbol+"标的速览")
                }
                if FinanceTranslation.isEnglish(item.title) {
                    Button {
                        if translations[item.id] != nil {
                            if originalShown.contains(item.id) { originalShown.remove(item.id) } else { originalShown.insert(item.id) }
                        } else { Task { await translate(item) } }
                    } label: {
                        if translating.contains(item.id) { ProgressView().controlSize(.mini) }
                        else { Image(systemName:"character.bubble") }
                    }.buttonStyle(.plain).help("翻译或查看原文")
                }
                Button { if forum { store.toggleNewsLike(item) } else { store.bookmark(item) } } label: {
                    Image(systemName:forum ? (liked ? "heart.fill" : "heart") : (saved ? "bookmark.fill" : "bookmark"))
                        .font(.system(size:19)).foregroundStyle((forum ? liked : saved) ? Ink.up : Ink.muted)
                        .frame(width:43,height:lead ? 43 : forum ? 48 : 44).contentShape(Rectangle())
                }.buttonStyle(.plain).help(forum ? "喜欢" : "收藏")
            }.padding(.top,lead ? 3 : forum ? 0 : -6.5)
        }
        .padding(.leading,lead ? 17 : forum ? 14 : 8)
        .padding(.trailing,lead ? 8 : forum ? 12 : 0)
        .padding(.top,lead ? 19 : forum ? 12 : 15)
        .padding(.bottom,lead ? 7 : forum ? 8 : 5)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
            if forum {
                UnevenRoundedRectangle(topLeadingRadius:4,bottomLeadingRadius:18,bottomTrailingRadius:18,topTrailingRadius:18)
                    .fill(Ink.card)
                    .overlay(UnevenRoundedRectangle(topLeadingRadius:4,bottomLeadingRadius:18,bottomTrailingRadius:18,topTrailingRadius:18).strokeBorder(Ink.stroke,lineWidth:1))
            } else if lead {
                RoundedRectangle(cornerRadius:17)
                    .fill(LinearGradient(colors:[Ink.heroTop,Ink.heroBottom],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay { NewsLeadRings().clipShape(RoundedRectangle(cornerRadius:17)).allowsHitTesting(false) }
                    .overlay(RoundedRectangle(cornerRadius:17).strokeBorder(Ink.stroke,lineWidth:1))
            }
        }
        .padding(.vertical,forum ? 4 : 0)
        .contextMenu {
            Button("打开阅读器") { reader=item }
            Button("分享快讯卡片") {
                shareFeedback=copyArtwork(NewsArtwork(item:item,title:shown,dark:scheme == .dark,related:tickerMatcher.tickers(item.title,fallback:item.symbol))) ? "已复制 · ⌘V" : "复制失败"
                feedbackTask?.cancel()
                feedbackTask=Task { try? await Task.sleep(for:.seconds(2)); if !Task.isCancelled { shareFeedback=nil } }
            }
            Button("用浏览器打开") { NSWorkspace.shared.open(item.url) }
            Button("复制链接") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.absoluteString,forType:.string)
            }
            Button(forum ? (liked ? "取消喜欢" : "喜欢") : (saved ? "取消收藏" : "收藏")) {
                if forum { store.toggleNewsLike(item) } else { store.bookmark(item) }
            }
            Button("删除这条新闻",role:.destructive) { deleting=item }
        }
        if !lead && !forum { Divider() }
    }
    private func translate(_ item:NewsItem) async {
        guard translating.insert(item.id).inserted else { return }
        defer { translating.remove(item.id) }
        do { translations[item.id]=try await FinanceTranslation.translate(item.title); originalShown.remove(item.id) }
        catch { if !Task.isCancelled { translationError="翻译服务暂不可用，请稍后重试。" } }
    }
    private func pretranslate() async {
        let work=Array(items(rules:rules).filter { FinanceTranslation.isEnglish($0.title) && translations[$0.id] == nil }.prefix(30))
        await withTaskGroup(of:(String,String?).self) { group in
            var next=0
            func start(_ i:Int) {
                let item=work[i]
                group.addTask { (item.id,try? await FinanceTranslation.translate(item.title)) }
            }
            while next<min(4,work.count) { start(next); next += 1 }
            for await (id,value) in group {
                if Task.isCancelled { group.cancelAll(); break }
                if let value { translations[id]=value }
                if next<work.count { start(next); next += 1 }
            }
        }
    }
    private func reload(_ selected:String) async {
        guard selected != "收藏" else { return }
        if selected==channel { loading=true }
        defer { if selected==channel { loading=false } }
        switch selected {
        case "外媒": _ = await store.refreshOriginalNews()
        case "论坛":
            let fresh=await NewsSources.forum(store.state.holdings.map(\.symbol))
            if !fresh.isEmpty && !Task.isCancelled { store.mergeNews(fresh) }
        default: await store.refreshNews()
        }
        if Task.isCancelled { return }
        let success:Bool
        switch selected {
        case "外媒": success=store.news.contains {$0.id.hasPrefix("rss:")}
        case "论坛": success=store.news.contains {isForum($0)}
        default: success=store.newsStatus=="已更新"
        }
        if success { updated[selected]=Date(); failed.remove(selected) }
        else { failed.insert(selected) }
    }
}

private struct NewsLeadRings:View {
    var body:some View {
        Canvas { context,size in
            let center=CGPoint(x:size.width+16,y:-19)
            for radius in stride(from:46.0,through:100.0,by:9) {
                let r=CGFloat(radius)
                let path=Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:2*r,height:2*r))
                context.stroke(path,with:.color(Ink.muted.opacity(0.13)),lineWidth:0.7)
            }
        }
    }
}
private struct NewsEmptyPanel:View {
    let channel:String
    let loading:Bool
    let failed:Bool
    let query:String
    let action:()->Void
    private var message:String {
        if loading {
            return channel=="论坛" ? "正在聚合持仓论坛讨论…" : channel=="外媒" ? "正在聚合全球权威财经外媒…" : "正在加载快讯…"
        }
        if !query.isEmpty { return "没有找到相关资讯" }
        if failed { return channel=="论坛" ? "论坛讨论暂时无法加载" : channel=="外媒" ? "外媒资讯暂时无法加载" : "快讯暂时无法更新" }
        return channel=="收藏" ? "还没有收藏的资讯" : channel=="关注" ? "暂无关注资讯" : channel=="论坛" ? "暂无持仓论坛讨论" : channel=="外媒" ? "暂无外媒资讯" : "暂无快讯"
    }
    var body:some View {
        VStack(spacing:12) {
            if loading { ProgressView().controlSize(.regular).tint(Ink.muted) }
            Text(message).font(.system(size:15,weight:.bold)).foregroundStyle(Ink.text)
            if loading {
                Text(channel=="论坛" ? "正在并发拉取持仓标的最新股吧讨论" : channel=="外媒" ? "正在汇总全球权威财经媒体" : "正在同步最新市场与持仓相关快讯")
                    .font(.system(size:12)).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                VStack(spacing:10) {
                    ForEach(0..<3) { index in NewsSkeleton(index:index) }
                }.padding(.top,6)
            } else {
                Button(!query.isEmpty ? "清除搜索" : channel=="收藏" || channel=="关注" ? "查看快讯" : "重新加载",action:action)
                    .buttonStyle(.bordered)
            }
        }.padding(.horizontal,28).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
private struct NewsSkeleton:View {
    let index:Int
    @State private var bright=false
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Capsule().fill(Ink.stroke).frame(width:index==0 ? 190 : 160,height:12)
            Capsule().fill(Ink.stroke).frame(width:114,height:10)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:0.5))
            .opacity(bright ? 0.88 : 0.4)
            .onAppear {
                withAnimation(.easeInOut(duration:0.85).repeatForever(autoreverses:true).delay(Double(index)*0.14)) { bright=true }
            }
    }
}
