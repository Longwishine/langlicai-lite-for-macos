import SwiftUI

private enum NewsSettingsDestination:String,Identifiable {
    case keywords, blocks, clear
    var id:String { rawValue }
}

struct NewsSettings:View {
    @EnvironmentObject private var store:PortfolioStore
    @Environment(\.windowDismiss) private var dismiss
    @State private var destination:NewsSettingsDestination?
    private var actions:[(String,()->Void)] {
        var result:[(String,()->Void)]=[
            ("管理关注词",{ destination = .keywords }),
            ("屏蔽词与媒体开关",{ destination = .blocks })
        ]
        if !store.news.isEmpty {
            result.append(("清空本地新闻 · \(store.news.count) 条",{ destination = .clear }))
        }
        result.append(("取消",{ dismiss() }))
        return result
    }
    var body:some View {
        WindowChoiceContent(title:"新闻设置",actions:actions)
            .windowSheet(item:$destination,width:destination == .clear ? 420 : 500,
                         height:destination == .clear ? 240 : 580) { item in
                switch item {
                case .keywords:
                    DataNewsKeywords(close:{ destination=nil; dismiss() }).environmentObject(store)
                case .blocks:
                    NewsBlockSettings(close:{ destination=nil; dismiss() }).environmentObject(store)
                case .clear:
                    WindowNoticeContent(title:"清空本地新闻？",message:"已收藏的新闻也会删除。后续抓取的新闻可能再次出现。",actions:[
                        ("取消",{ destination=nil }),
                        ("清空",{ destination=nil; do { try store.clearNews() } catch { store.error=error.localizedDescription }; dismiss() })
                    ])
                }
            }
    }
}

struct NewsBlockSettings:View {
    let close:()->Void
    @AppStorage("newsPreferences") private var raw=""
    @State private var draft=NewsPreferences()
    @State private var input=""
    private func add() {
        let word=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        draft.blockedWords.insert(String(word.prefix(40)))
        input=""
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,15)
            Text("屏蔽词与媒体").font(.system(size:20,weight:.bold)).padding(.bottom,12)
            HStack(spacing:8) {
                TextField("输入要屏蔽的关键词",text:$input)
                    .textFieldStyle(.plain).font(.system(size:15)).padding(.horizontal,13)
                    .frame(height:47).controlSurface(radius:14,pill:true)
                    .onSubmit { add() }
                    .onChange(of:input) { _,value in if value.count>40 { input=String(value.prefix(40)) } }
                Button { add() } label: {
                    Text("添加").font(.system(size:14,weight:.bold)).foregroundStyle(Ink.background)
                        .frame(width:64,height:47).background(Ink.text,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Text("屏蔽词  \(draft.blockedWords.count)")
                        Spacer()
                        if !draft.blockedWords.isEmpty {
                            Button("清空") { draft.blockedWords.removeAll() }.buttonStyle(.plain)
                        }
                    }.font(.system(size:12.2,weight:.bold)).foregroundStyle(Ink.muted).frame(minHeight:42)
                    if draft.blockedWords.isEmpty {
                        Text("暂无屏蔽词（添加后在关注/快讯/外媒/论坛全栏目生效）")
                            .font(.system(size:12)).foregroundStyle(Ink.muted)
                    } else {
                        DataWordFlow {
                            ForEach(draft.blockedWords.sorted(),id:\.self) { word in
                                Button { draft.blockedWords.remove(word) } label: {
                                    Text(word+"   ×").font(.system(size:14)).lineLimit(1).truncationMode(.middle)
                                        .padding(.horizontal,13).frame(height:40)
                                        .background(Ink.primaryTile,in:RoundedRectangle(cornerRadius:14))
                                }.buttonStyle(.plain).accessibilityLabel("移除屏蔽词 "+word)
                            }
                        }
                    }
                    HStack {
                        Text("屏蔽媒体开关（开启即屏蔽）")
                        Spacer()
                        if !draft.blockedMedia.isEmpty {
                            Button("全部取消") { draft.blockedMedia.removeAll() }.buttonStyle(.plain)
                        }
                    }.font(.system(size:12.2,weight:.bold)).foregroundStyle(Ink.muted).frame(minHeight:44)
                    ForEach(NewsPreferences.media,id:\.self) { media in
                        Toggle(media,isOn:Binding(get:{draft.blockedMedia.contains(media)},set:{ on in
                            if on { draft.blockedMedia.insert(media) } else { draft.blockedMedia.remove(media) }
                        })).toggleStyle(AndroidLabeledToggleStyle()).frame(minHeight:47)
                        Rectangle().fill(Ink.stroke).frame(height:1)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.padding(.top,5)
            HStack(spacing:10) {
                Button("取消",action:close).frame(maxWidth:.infinity,minHeight:47).controlSurface(radius:15,pill:true)
                Button {
                    add(); raw=draft.encode(); close()
                } label: {
                    Text("完成").foregroundStyle(Ink.background).frame(maxWidth:.infinity,minHeight:47)
                        .background(Ink.text,in:RoundedRectangle(cornerRadius:15))
                }
            }.font(.system(size:14,weight:.bold)).buttonStyle(.plain).padding(.top,12)
        }
        .padding(.horizontal,19).padding(.top,12).padding(.bottom,17)
        .onAppear { draft=NewsPreferences.decode(raw) }
    }
}
