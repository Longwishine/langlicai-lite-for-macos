import SwiftUI

enum NewsArchive {
    private static func sourceOrder(_ item:NewsItem) -> Int {
        if item.id.hasPrefix("wscn:") { return 0 }
        if item.id.hasPrefix("jin10:") { return 1 }
        if item.id.hasPrefix("cls:") { return 2 }
        if item.id.hasPrefix("ths:") { return 3 }
        if item.id.hasPrefix("qq:") { return 4 }
        return 5
    }
    static func merge(_ fresh:[NewsItem], _ old:[NewsItem]) -> [NewsItem] {
        (fresh+old).filter {$0.url.scheme=="https" && $0.date<=Date().addingTimeInterval(300)}
            .uniqued(by:\.id).sorted {
                if $0.date != $1.date { return $0.date > $1.date }
                return sourceOrder($0) < sourceOrder($1)
            }
            .prefix(10000).map {$0}
    }
}
struct NewsPreferences: Codable {
    var custom: Set<String> = []
    var suppressed: Set<String> = []
    var blockedWords: Set<String> = []
    var blockedMedia: Set<String> = []
    static let media = ["华尔街见闻","财联社","同花顺","腾讯自选股","东财股吧","华尔街日报","彭博社","金融时报","路透社","CNBC","巴伦周刊","纽约时报","经济学人","南华早报","日经亚洲","美联社","MarketWatch","BBC","CNN","联合早报","华盛顿邮报","福布斯","财富","卫报","IBD","TechCrunch","Wired","MIT科技评论","Investing.com","亚洲新闻台","CBS财经","NPR商业","天空新闻","德国之声","France24","海峡时报"]
    static func key(_ s:String) -> String { s.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }
    static func decode(_ raw:String) -> Self {
        (try? JSONDecoder().decode(Self.self,from:Data(raw.utf8))) ?? Self()
    }
    func encode() -> String {
        String(decoding:(try? JSONEncoder().encode(self)) ?? Data(),as:UTF8.self)
    }
    func allows(_ item:NewsItem) -> Bool {
        let source=Self.key(item.source), text=Self.key(item.title+" "+item.source+" "+(item.symbol ?? ""))
        if blockedMedia.contains(where:{ source.contains(Self.key($0)) }) { return false }
        if blockedMedia.contains("腾讯自选股") && source.hasPrefix("自选股") { return false }
        return !blockedWords.contains { text.contains(Self.key($0)) }
    }
    static func words(_ position:Position) -> [String] {
        ([position.symbol,position.name] + (SecuritySearch.aliases[position.symbol] ?? [])).filter {!$0.isEmpty}.uniqued()
    }
    static func matches(_ text:String, word:String) -> Bool {
        let w=word.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !w.isEmpty else { return false }
        if w.unicodeScalars.allSatisfy({$0.isASCII && CharacterSet.alphanumerics.contains($0)}) && w.count<=5 {
            let pattern="(?i)(?<![A-Z0-9])"+NSRegularExpression.escapedPattern(for:w)+"(?![A-Z0-9])"
            return text.range(of:pattern,options:.regularExpression) != nil
        }
        return text.localizedCaseInsensitiveContains(w)
    }
    func follows(_ item:NewsItem, positions:[Position]) -> Bool {
        if let s=item.symbol, positions.contains(where:{$0.symbol==s}), !suppressed.contains(Self.key(s)) { return true }
        let words=Array(custom) + positions.flatMap(Self.words).filter {!suppressed.contains(Self.key($0))}
        return words.contains { Self.matches(item.title,word:$0) }
    }
    func matcher(positions:[Position]) -> NewsMatcher {
        let words=(Array(custom)+positions.flatMap(Self.words)).filter {!suppressed.contains(Self.key($0))}
        return NewsMatcher(words:words)
    }
}
struct NewsMatcher {
    private var plain:[String]=[]
    private var patterns:[NSRegularExpression]=[]
    init(words:[String]) {
        for word in words.uniqued() where !word.isEmpty {
            if word.unicodeScalars.allSatisfy({$0.isASCII && CharacterSet.alphanumerics.contains($0)}) && word.count<=5 {
                let pattern="(?i)(?<![A-Z0-9])"+NSRegularExpression.escapedPattern(for:word)+"(?![A-Z0-9])"
                if let regex=try? NSRegularExpression(pattern:pattern) { patterns.append(regex) }
            } else { plain.append(word) }
        }
    }
    func matches(_ text:String) -> Bool {
        if plain.contains(where:{text.localizedCaseInsensitiveContains($0)}) { return true }
        let range=NSRange(text.startIndex..<text.endIndex,in:text)
        return patterns.contains {$0.firstMatch(in:text,range:range) != nil}
    }
}
struct NewsSettings: View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.windowDismiss) private var dismiss
    @AppStorage("newsPreferences") private var raw=""
    @State private var mode="关注词"
    @State private var entry=""
    @State private var expanded:Set<String>=[]
    @State private var confirmClear=false
    private var rules:NewsPreferences { .decode(raw) }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text("新闻设置").font(.title2.bold()); Spacer(); AndroidInlineButton(title:"完成") { dismiss() } }
            SegmentBar(options:["关注词","屏蔽设置"],selection:$mode,label:{$0})
            HStack {
                TextField(mode=="关注词" ? "公司、代码或关键词" : "输入要屏蔽的关键词",text:$entry).textFieldStyle(.roundedBorder)
                Button("添加") { add() }.disabled(NewsPreferences.key(entry).count<2)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if mode=="关注词" {
                        Text("我的关注").font(.headline)
                        ForEach(rules.custom.sorted(),id:\.self) { word in
                            HStack { Text(word); Spacer(); Button("移除") { edit {$0.custom.remove(word)} } }
                        }
                        Text("持仓自动关注").font(.headline).padding(.top,8)
                        ForEach(store.state.holdings) { p in
                            Button {
                                if expanded.contains(p.id) { expanded.remove(p.id) } else { expanded.insert(p.id) }
                            } label: {
                                HStack { Text(p.name+" · "+p.symbol); Spacer(); Image(systemName:expanded.contains(p.id) ? "chevron.up" : "chevron.down") }
                            }.buttonStyle(.plain)
                            if expanded.contains(p.id) {
                                ForEach(NewsPreferences.words(p),id:\.self) { word in
                                    Toggle(word,isOn:Binding(get:{!rules.suppressed.contains(NewsPreferences.key(word))},set:{ enabled in
                                        edit { if enabled { $0.suppressed.remove(NewsPreferences.key(word)) } else { $0.suppressed.insert(NewsPreferences.key(word)) } }
                                    })).toggleStyle(AndroidLabeledToggleStyle())
                                }
                            }
                        }
                    } else {
                        Text("屏蔽词").font(.headline)
                        ForEach(rules.blockedWords.sorted(),id:\.self) { word in
                            HStack { Text(word); Spacer(); Button("移除") { edit {$0.blockedWords.remove(word)} } }
                        }
                        Text("媒体来源").font(.headline).padding(.top,8)
                        ForEach(NewsPreferences.media,id:\.self) { media in
                            Toggle(media,isOn:Binding(get:{!rules.blockedMedia.contains(media)},set:{ enabled in
                                edit { if enabled { $0.blockedMedia.remove(media) } else { $0.blockedMedia.insert(media) } }
                            })).toggleStyle(AndroidLabeledToggleStyle())
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            Button("清空本地新闻与收藏",role:.destructive) { confirmClear=true }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity)
        .onChange(of:mode) { _,_ in entry="" }
        .windowSheet(isPresented:$confirmClear,width:420,height:240) {
            WindowNoticeContent(title:"清空本地新闻与收藏？",message:"本地新闻和收藏将被清空，后续更新可能再次获取新闻。",actions:[
                ("取消",{ confirmClear=false }),
                ("清空",{ confirmClear=false; do { try store.clearNews() } catch { store.error=error.localizedDescription } })
            ])
        }
    }
    private func edit(_ change:(inout NewsPreferences)->Void) {
        var next=rules; change(&next); raw=next.encode()
    }
    private func add() {
        let word=entry.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (2...40).contains(word.count) else { return }
        if mode=="关注词" { edit { $0.custom.insert(word); $0.suppressed.remove(NewsPreferences.key(word)) } }
        else { edit { $0.blockedWords.insert(word) } }
        entry=""
    }
}
