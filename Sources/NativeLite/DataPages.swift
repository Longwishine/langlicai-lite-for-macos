import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum DataHomeGroup:CaseIterable {
    case shortcuts, realized, quotes, stockPool, appearance, management
}
enum DataPageLayout {
    static let maximumWidth=LiteContentLayout.androidPoints(720)
}

struct DataPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Binding var section: String
    var open: (LiteSheet)->Void
    var edit:((Entry?)->Void)? = nil
    var manage:((Entry)->Void)? = nil
    var reviewImport:(LedgerImportReview)->Void = {_ in}
    var showNewsKeywords:()->Void = {}
    var wide=false
    @AppStorage("realizedGroup") private var realizedGroup = "按标的"
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
        if section == "交易流水" {
            LedgerPage(back:{section="数据"},presentEntry:edit,manageEntry:manage,wide:wide)
        } else if section == "迁移与备份" {
            MigrationPage(back:{section="数据"},open:open,reviewImport:reviewImport)
        } else {
            Text("数据").font(NativeTypography.heading(24)).offset(y:-0.5)
                .frame(maxWidth:.infinity,minHeight:45,alignment:.leading).padding(.leading,4).padding(.bottom,-4)
            // Android's data and migration pages remain a single reading column.
            ForEach(DataHomeGroup.allCases,id:\.self) { group in homeGroup(group) }
            VStack(spacing:3) {
                HStack(spacing:4) {
                    Text("Co-Engineered with OpenAI")
                    DataFooterLogo.openAI.resizable().scaledToFit().frame(width:12,height:12)
                    Text("and Gemini")
                    DataFooterLogo.gemini.resizable().scaledToFit().frame(width:12,height:12)
                }
                (watchlistTitle("Langlicai") + Text(" Finance Terminal 2026-2027 ©"))
            }.font(.system(size:10.3)).foregroundStyle(Ink.muted).frame(maxWidth:.infinity)
                .padding(.top,17).padding(.bottom,11)
        }
        }.frame(maxWidth:DataPageLayout.maximumWidth,alignment:.leading)
            .frame(maxWidth:.infinity,alignment:.center)
    }
    @ViewBuilder private func homeGroup(_ group:DataHomeGroup) -> some View {
        switch group {
        case .shortcuts:
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:4),spacing:0) {
                shortcut("交易录入",.write) { open(.entry) }
                shortcut("数据状态",.status) { open(.status) }
                shortcut("交易流水",.book) { section="交易流水" }
                shortcut("理财师",.advisor) { section="理财师" }
            }.padding(.horizontal,7.5).padding(.vertical,9.4).dataSurface(radius:20.6).padding(.bottom,-1)
        case .realized:
            RealizedCard(group:$realizedGroup,openDetail:{ open(.realized($0)) })
        case .quotes:
            heading("行情模式")
            QuoteModePicker(advanced:Binding(get:{ store.advanced },set:{
                QuoteModeSelection.set($0,store:store)
            })) {
                if store.autoRefresh { Task { await store.refresh() } }
            }
        case .stockPool:
            heading("股票池市场")
            DataMarketSelector(selection:$store.poolMarket)
        case .appearance:
            heading("外观")
            HStack(spacing:6) {
                ForEach(["system","light","dark"],id:\.self) { mode in
                    Button {
                        guard store.darkMode != mode else { return }
                        ThemeReveal.change(to:mode) { store.darkMode=mode }
                    } label: {
                        VStack(spacing:7) {
                            ThemePreview(mode:mode,selected:store.darkMode==mode)
                            Text(["system":"跟随系统","light":"浅色","dark":"深色"][mode] ?? mode)
                                .font(.system(size:11.7,weight:store.darkMode==mode ? .bold : .regular))
                                .foregroundStyle(store.darkMode==mode ? Ink.text : Ink.muted)
                        }.padding(.horizontal,5.6).padding(.top,5.6).padding(.bottom,6.6).frame(maxWidth:.infinity)
                            .background(store.darkMode==mode ? Ink.pill : .clear,in:RoundedRectangle(cornerRadius:13))
                            .overlay {
                                if store.darkMode==mode { RoundedRectangle(cornerRadius:13).strokeBorder(Ink.stroke,lineWidth:1) }
                            }
                    }.buttonStyle(.plain).accessibilityAddTraits(store.darkMode==mode ? .isSelected : [])
                }
            }.padding(9.4).dataSurface(radius:18.75)
        case .management:
            heading("管理")
            DataGroup {
                DataLink(icon:.cloud,title:"流水迁移与云备份") { section="迁移与备份" }
                DataLink(icon:.news,title:"新闻关注词",action:showNewsKeywords)
                DataLink(icon:.update,title:"增量更新",value:NativeUpdateService.installed.description,last:true) { open(.updates) }
            }
        }
    }
    func heading(_ text:String) -> some View {
        Text(text).font(.system(size:13,weight:.bold)).foregroundStyle(Ink.muted).padding(.leading,6).padding(.bottom,-4)
    }
    func shortcut(_ text:String,_ icon:DataGlyph,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            VStack(spacing:7) {
                DataRowGlyph(glyph:icon,size:21.6,color:icon == .advisor ? Ink.adaptive(0xe4e6eb,0x1f2328) : Ink.text)
                    .frame(width:45,height:45).dataSurface(radius:15,pill:true)
                Text(text).font(.system(size:11.7,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth:.infinity).padding(.horizontal,1.875).padding(.vertical,5.625).foregroundStyle(Ink.text)
        }.buttonStyle(.plain)
    }
}
// The footer marks use the same vector outlines as the Android data page.
private enum DataFooterLogo {
    private static func mark(_ path:String) -> Image {
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24"><path fill="white" d="\(path)"/></svg>
        """
        if let image=NSImage(data:Data(svg.utf8)) {
            image.isTemplate=true
            return Image(nsImage:image).renderingMode(.template)
        }
        return Image(systemName:"sparkle")
    }
    static let openAI = mark("M22.2819,9.8211a5.9847,5.9847 0,0 0,-0.5157 -4.9108a6.0462,6.0462 0,0 0,-6.5098 -2.9A6.0651,6.0651 0,0 0,4.9807 4.1818a5.9847,5.9847 0,0 0,-3.9977 2.9a6.0462,6.0462 0,0 0,0.7427 7.0966a5.98,5.98 0,0 0,0.511 4.9107a6.051,6.051 0,0 0,6.5146 2.9001A5.9847,5.9847 0,0 0,13.2599 24a6.0557,6.0557 0,0 0,5.7718 -4.2058a5.9894,5.9894 0,0 0,3.9977 -2.9001a6.0557,6.0557 0,0 0,-0.7475 -7.0729zM13.2599,22.4292a4.4755,4.4755 0,0 1,-2.8764 -1.0408l0.1419,-0.0804l4.7783,-2.7582a0.7948,0.7948 0,0 0,0.3927 -0.6813v-6.7369l2.02,1.1686a0.071,0.071 0,0 1,0.038 0.052v5.5826a4.504,4.504 0,0 1,-4.4945 4.4944zM3.5992,18.3038a4.4708,4.4708 0,0 1,-0.5346 -3.0137l0.142,0.0852l4.783,2.7582a0.7712,0.7712 0,0 0,0.7806 0l5.8428,-3.3685v2.3324a0.0804,0.0804 0,0 1,-0.0332 0.0615L9.74,19.9502a4.4992,4.4992 0,0 1,-6.1408 -1.6464zM2.3408,7.8956a4.485,4.485 0,0 1,2.3655 -1.9728V11.6a0.7664,0.7664 0,0 0,0.3879 0.6765l5.8144,3.3543l-2.0201,1.1685a0.0757,0.0757 0,0 1,-0.071 0l-4.8303,-2.7865A4.504,4.504 0,0 1,2.3408 7.872zM18.9371,11.7514L13.1038,8.364L15.1192,7.2a0.0757,0.0757 0,0 1,0.071 0l4.8303,2.7913a4.4944,4.4944 0,0 1,-0.6765 8.1042v-5.6772a0.79,0.79 0,0 0,-0.407 -0.667zM20.9478,8.7283l-0.142,-0.0852l-4.7735,-2.7818a0.7759,0.7759 0,0 0,-0.7854 0L9.409,9.2297V6.8974a0.0662,0.0662 0,0 1,0.0284 -0.0615l4.8303,-2.7866a4.4992,4.4992 0,0 1,6.6802 4.66zM8.3065,12.863l-2.02,-1.1638a0.0804,0.0804 0,0 1,-0.038 -0.0567V6.0742a4.4992,4.4992 0,0 1,7.3757 -3.4537l-0.142,0.0805L8.704,5.459a0.7948,0.7948 0,0 0,-0.3927 0.6813zM9.4041,10.4976l2.602,-1.4998l2.6069,1.4998v2.9994l-2.5974,1.4997l-2.6067,-1.4997Z")
    static let gemini = mark("M12,1C12,7.075 16.925,12 23,12C16.925,12 12,16.925 12,23C12,16.925 7.075,12 1,12C7.075,12 12,7.075 12,1Z")
}
// Matches the Android CONTROL container and LENS selection in the data page.
private struct DataMarketSelector:View {
    @Binding var selection:String
    private let markets=["美股","港股","沪深"]
    private let dp:CGFloat=0.9375
    var body:some View {
        HStack(spacing:0) {
            ForEach(markets,id:\.self) { market in
                let selected=selection==market
                Button {
                    guard !selected else { return }
                    selection=market
                } label: {
                    Text(market).font(.system(size:13.5*dp,weight:selected ? .bold : .regular))
                        .foregroundStyle(selected ? Ink.text : Ink.muted)
                        .frame(maxWidth:.infinity,minHeight:40*dp)
                        .background {
                            if selected {
                                let shape=RoundedRectangle(cornerRadius:12*dp)
                                shape.fill(LinearGradient(colors:[
                                    Ink.adaptive(0x55565a,0xffffff),
                                    Ink.adaptive(0x404146,0xf4f6fa)
                                ],startPoint:.top,endPoint:.bottom))
                                shape.strokeBorder(LinearGradient(colors:[
                                    Ink.adaptive(0x66676b,0xe1e1e1),
                                    Ink.adaptive(0x45464b,0xd6d8dd)
                                ],startPoint:.top,endPoint:.bottom),lineWidth:dp)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4*dp)
        .controlSurface(radius:16*dp)
    }
}

private struct DataSurface:ViewModifier {
    let radius:CGFloat
    var pill=false
    func body(content:Content) -> some View {
        let shape=RoundedRectangle(cornerRadius:radius)
        let top=pill ? Ink.adaptive(0x2c2e33,0xf0f2f6) : Ink.adaptive(0x232428,0xffffff)
        let bottom=pill ? Ink.adaptive(0x26282c,0xe9ecf2) : Ink.adaptive(0x1d1e22,0xf7f8fb)
        let edge=Ink.adaptive(0xffffff,0x000000)
        return content.background(shape.fill(LinearGradient(colors:[top,bottom],startPoint:.top,endPoint:.bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors:[edge.opacity(pill ? 0.125 : 0.133),
                edge.opacity(pill ? 0.04 : 0.055)],startPoint:.top,endPoint:.bottom),lineWidth:0.94))
    }
}
private extension View {
    func dataSurface(radius:CGFloat,pill:Bool=false) -> some View {
        modifier(DataSurface(radius:radius,pill:pill))
    }
}
private struct DataRowGlyph:View {
    let glyph:DataGlyph
    let size:CGFloat
    let color:Color
    var body:some View {
        Canvas { context,canvas in
            let path=glyph.path.applying(CGAffineTransform(scaleX:canvas.width/24,y:canvas.height/24))
            context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:canvas.width*1.85/24,lineCap:.round,lineJoin:.round))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
private struct DataRightGlyph:View {
    var back=false
    var size:CGFloat=14.1
    var body:some View {
        Canvas { context,size in
            var path=Path()
            path.move(to:CGPoint(x:size.width*(back ? 15 : 9)/24,y:size.height*5/24))
            path.addLine(to:CGPoint(x:size.width*(back ? 8 : 16)/24,y:size.height*12/24))
            path.addLine(to:CGPoint(x:size.width*(back ? 15 : 9)/24,y:size.height*19/24))
            context.stroke(path,with:.color(back ? Ink.text : Ink.muted),style:StrokeStyle(lineWidth:size.width*1.85/24,lineCap:.round,lineJoin:.round))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
struct DataGroup<Content:View>:View {
    @ViewBuilder var content:()->Content
    var body:some View { VStack(spacing:0,content:content).padding(.vertical,1.875).dataSurface(radius:20.625) }
}
struct DataLink:View {
    let icon:DataGlyph
    let title:String
    var value:String = ""
    var last=false
    let action:()->Void
    var body:some View {
        VStack(spacing:0) {
            Button(action:action) {
                HStack(spacing:0) {
                    DataRowGlyph(glyph:icon,size:16.875,color:Ink.adaptive(0xd1d3d8,0x3b3f47))
                        .frame(width:28.125,height:28.125).dataSurface(radius:9.375,pill:true)
                    Text(title).font(.system(size:14.06)).padding(.leading,11.25)
                    Spacer(minLength:5.625)
                    if !value.isEmpty {
                        Text(value).font(.system(size:12.19)).foregroundStyle(Ink.muted).padding(.trailing,5.625)
                    }
                    DataRightGlyph()
                }.foregroundStyle(Ink.text).padding(.leading,15).padding(.trailing,13.125)
                    .frame(minHeight:52.5).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !last { Rectangle().fill(Ink.adaptive(0x2d2d30,0xe4e6e9)).frame(height:1).padding(.leading,50).padding(.trailing,16) }
        }
    }
}

// The data-page entry opens the follow-word editor. Changes are committed on Done.
struct DataNewsKeywords:View {
    let close:()->Void
    var scrollHeight:CGFloat=420
    @EnvironmentObject private var store:PortfolioStore
    @AppStorage("newsPreferences") private var raw=""
    @State private var draft=NewsPreferences()
    @State private var input=""
    @State private var error:String?
    @State private var expanded:Set<String>=[]
    private var positions:[Position] {
        var order:[String:Int]=[:]
        for (index,entry) in store.data.entries.enumerated() where !entry.voided && entry.kind == .buy {
            let key=entry.currency.rawValue+":"+entry.symbol
            if order[key]==nil { order[key]=index }
        }
        return store.state.holdings.sorted {
            let a=order[$0.id] ?? Int.max, b=order[$1.id] ?? Int.max
            return a==b ? $0.symbol<$1.symbol : a<b
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,15)
            Text("新闻关注词").font(.system(size:20,weight:.bold)).padding(.bottom,12)
            HStack(spacing:8) {
                TextField("公司、代码或关键词",text:$input)
                    .textFieldStyle(.plain).font(.system(size:15))
                    .padding(.horizontal,13).frame(height:47)
                    .controlSurface(radius:14,pill:true)
                    .onSubmit { add() }
                    .onChange(of:input) { _,value in
                        if value.count>40 { input=String(value.prefix(40)) }
                        error=nil
                    }
                Button { add() } label: {
                    Text("添加").font(.system(size:14,weight:.bold))
                        .foregroundStyle(Ink.background)
                        .frame(width:64,height:47)
                        .background(Ink.text,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain)
            }
            if let error { Text(error).font(.caption).foregroundStyle(Ink.down).padding(.top,5) }
            if positions.count<=4 && expanded.isEmpty && draft.custom.isEmpty {
                keywordList.fixedSize(horizontal:false,vertical:true)
            } else {
                ScrollView { keywordList }.frame(height:scrollHeight)
            }
            HStack(spacing:10) {
                Button("取消",action:close)
                    .frame(maxWidth:.infinity,minHeight:47).controlSurface(radius:15,pill:true)
                Button {
                    if !input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !add() { return }
                    raw=draft.encode(); close()
                } label: {
                    Text("完成").foregroundStyle(Ink.background)
                        .frame(maxWidth:.infinity,minHeight:47)
                        .background(Ink.text,in:RoundedRectangle(cornerRadius:15))
                }
            }.font(.system(size:14.1,weight:.bold)).buttonStyle(.plain).padding(.top,12)
        }
        .padding(.horizontal,19).padding(.top,12).padding(.bottom,17)
        .frame(maxWidth:.infinity).foregroundStyle(Ink.text)
        .onAppear { draft=NewsPreferences.decode(raw) }
    }
    private var keywordList:some View {
        VStack(alignment:.leading,spacing:7) {
            sectionTitle("我的关注  \(draft.custom.count)")
            if draft.custom.isEmpty {
                Text("还没有手动添加的关注词").font(.system(size:12.2)).foregroundStyle(Ink.muted)
            } else {
                wordChips(draft.custom.sorted(),custom:true)
            }
            if !positions.isEmpty {
                HStack {
                    sectionTitle("持仓自动关注")
                    Spacer()
                    if !draft.suppressed.isEmpty {
                        Button("全部恢复") { draft.suppressed.removeAll() }
                            .font(.system(size:12.2)).buttonStyle(.plain)
                    }
                }.padding(.top,5)
                ForEach(positions) { position in
                    let words=NewsPreferences.words(position)
                    let open=expanded.contains(position.id)
                    Button {
                        if open { expanded.remove(position.id) } else { expanded.insert(position.id) }
                    } label: {
                        HStack {
                            Text(position.symbol).font(.system(size:14.1,weight:.bold)).foregroundStyle(Ink.text)
                            Spacer()
                            Text("\(words.filter {!draft.suppressed.contains(NewsPreferences.key($0))}.count) 个词    \(open ? "收起" : "展开")")
                                .font(.system(size:12.2)).foregroundStyle(Ink.muted)
                        }.frame(minHeight:45).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if open { wordChips(words,custom:false) }
                    Rectangle().fill(Ink.stroke).frame(height:1)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    @discardableResult private func add() -> Bool {
        let word=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (2...40).contains(word.count) else { error="请输入 2 至 40 个字符"; return false }
        let key=NewsPreferences.key(word)
        draft.custom=Set(draft.custom.filter { NewsPreferences.key($0) != key })
        draft.custom.insert(word); draft.suppressed.remove(key)
        input=""; error=nil
        return true
    }
    private func sectionTitle(_ title:String) -> some View {
        Text(title).font(.system(size:12.2,weight:.bold)).foregroundStyle(Ink.muted)
            .frame(minHeight:36,alignment:.leading)
    }
    private func wordChips(_ words:[String],custom:Bool) -> some View {
        DataWordFlow {
            ForEach(words,id:\.self) { word in
                let key=NewsPreferences.key(word)
                let on=custom || !draft.suppressed.contains(key)
                Button {
                    if on {
                        draft.custom=Set(draft.custom.filter { NewsPreferences.key($0) != key })
                        draft.suppressed.insert(key)
                    } else { draft.suppressed.remove(key) }
                } label: {
                    Text(word+(on ? "   ×" : "   ＋")).font(.system(size:13.1))
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(on ? Ink.text : Ink.muted)
                        .padding(.horizontal,12).frame(height:37.5)
                        .background(on ? Ink.primaryTile : Ink.cardLow,in:RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.stroke,lineWidth:0.8))
                }.buttonStyle(.plain).accessibilityLabel((on ? "移除 " : "恢复 ")+word)
            }
        }
    }
}

struct DataWordFlow:Layout {
    private func arrange(_ subviews:Subviews,width:CGFloat) -> (CGSize,[CGPoint]) {
        let gap:CGFloat=6.6
        var x:CGFloat=0, y:CGFloat=0, rowHeight:CGFloat=0
        var points:[CGPoint]=[]
        for view in subviews {
            let size=view.sizeThatFits(ProposedViewSize(width:width,height:nil))
            if x>0 && x+size.width>width { x=0; y+=rowHeight+gap; rowHeight=0 }
            points.append(CGPoint(x:x,y:y))
            x+=size.width+gap; rowHeight=max(rowHeight,size.height)
        }
        return (CGSize(width:width,height:y+rowHeight),points)
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        arrange(subviews,width:proposal.width ?? 500).0
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let points=arrange(subviews,width:bounds.width).1
        for (view,point) in zip(subviews,points) {
            view.place(at:CGPoint(x:bounds.minX+point.x,y:bounds.minY+point.y),anchor:.topLeading,
                       proposal:ProposedViewSize(width:bounds.width,height:nil))
        }
    }
}
struct ThemePreview:View {
    let mode:String
    let selected:Bool
    private func color(_ hex:UInt32) -> Color {
        Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
    private func skeleton(dark:Bool) -> some View {
        Canvas { context,size in
            let w=size.width, h=size.height, x=w*0.12
            let bg:UInt32=dark ? 0x0f1014 : 0xebeff6
            let card:UInt32=dark ? 0x24272e : 0xffffff
            let rim:UInt32=dark ? 0x3e424c : 0xd4dbe6
            let strong:UInt32=dark ? 0x8e94a0 : 0x6c7482
            let mid:UInt32=dark ? 0x5c6270 : 0x9ca5b4
            let soft:UInt32=dark ? 0x444954 : 0xc6ceda
            let pill:UInt32=dark ? 0xe0e4ec : 0x20242c
            func box(_ rect:CGRect,_ radius:CGFloat,_ fill:UInt32,_ border:UInt32?=nil) {
                let path=Path(roundedRect:rect,cornerRadius:radius)
                context.fill(path,with:.color(color(fill)))
                if let border { context.stroke(path,with:.color(color(border)),lineWidth:0.7) }
            }
            func bar(_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat,_ fill:UInt32) {
                box(CGRect(x:x,y:y,width:width,height:height),2,fill)
            }
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(color(bg)))
            bar(x,h*0.15,w*0.34,h*0.07,strong)
            context.fill(Path(ellipseIn:CGRect(x:w-x-5,y:h*0.185-2.5,width:5,height:5)),with:.color(color(mid)))
            box(CGRect(x:x,y:h*0.29,width:w-2*x,height:h*0.30),5,card,rim)
            bar(x+w*0.08,h*0.37,w*0.34,h*0.07,strong)
            bar(x+w*0.08,h*0.48,w*0.70,h*0.05,soft)
            box(CGRect(x:x,y:h*0.66,width:w-2*x,height:h*0.21),5,card,rim)
            context.fill(Path(ellipseIn:CGRect(x:x+w*0.11-3,y:h*0.765-3,width:6,height:6)),with:.color(color(mid)))
            bar(x+w*0.21,h*0.73,w*0.32,h*0.07,soft)
            bar(w-x-w*0.18,h*0.73,w*0.11,h*0.07,pill)
        }
    }
    var body:some View {
        GeometryReader { g in
            let inset:CGFloat=selected ? 1.6 : 1
            let w=min(114,max(1,g.size.width-2*inset)), h=max(1,g.size.height-2*inset)
            ZStack {
                skeleton(dark:mode=="dark")
                if mode=="system" {
                    skeleton(dark:true).mask {
                        LinearGradient(colors:[.clear,.black],startPoint:UnitPoint(x:0.18,y:0),endPoint:UnitPoint(x:0.82,y:0.35))
                    }
                }
            }.frame(width:w,height:h).clipShape(RoundedRectangle(cornerRadius:10))
                .overlay {
                    RoundedRectangle(cornerRadius:10).strokeBorder(selected ? Ink.text : Ink.stroke,lineWidth:selected ? 1.9 : 1)
                }
                .frame(width:g.size.width,height:g.size.height)
        }.frame(height:67.5)
    }
}
struct MigrationPage:View {
    @EnvironmentObject var store:PortfolioStore
    let back:()->Void
    var open:(LiteSheet)->Void
    var reviewImport:(LedgerImportReview)->Void
    @State private var importing=false
    @State private var exporting=false
    @State private var doc=CSVDocument()
    @AppStorage("shareAmounts") private var shareAmounts=false
    var body:some View {
        HStack(spacing:12) {
            Button(action:back) {
                DataRightGlyph(back:true,size:19.7)
                    .frame(width:39.4,height:39.4).dataSurface(radius:14.1,pill:true)
            }.buttonStyle(.plain).accessibilityLabel("返回数据")
            Text("迁移与备份").font(.system(size:19.7,weight:.bold))
        }.frame(minHeight:45)
        heading("云端与本地快照").padding(.bottom,-4)
        DataGroup {
            DataLink(icon:.cloud,title:"OneDrive 云备份",value:"手动同步") { open(.cloud) }
            DataLink(icon:.export,title:"本地全量备份",value:"加密全量") { open(.fullBackup) }
            DataLink(icon:.history,title:"本地安全快照",value:"一键回退",last:true) { open(.backup) }
        }.padding(.bottom,3)
        heading("CSV 账本文件").padding(.bottom,-4)
        DataGroup {
            DataLink(icon:.export,title:"导出全部流水",value:"CSV") {
                guard !store.data.entries.isEmpty else { store.error="暂无流水"; return }
                doc=CSVDocument(data:LedgerCSV.encode(store.data.entries)); exporting=true
            }
            DataLink(icon:.merge,title:"导入并合并流水",value:"CSV",last:true) { importing=true }
        }.padding(.bottom,3)
        heading("分享隐私").padding(.bottom,-4)
        DataGroup {
            Button { withAnimation(.easeInOut(duration:0.18)) { shareAmounts.toggle() } } label: {
                HStack(spacing:12) {
                    DataRowGlyph(glyph:.eye,size:16.875,color:Ink.adaptive(0xd1d3d8,0x3b3f47))
                        .frame(width:28.125,height:28.125).dataSurface(radius:9.375,pill:true)
                    Text("分享时显示金额").font(.system(size:14.1))
                    Spacer()
                    Toggle("",isOn:$shareAmounts).labelsHidden().toggleStyle(StatusSwitchStyle())
                        .allowsHitTesting(false).accessibilityHidden(true)
                }.foregroundStyle(Ink.text).padding(.horizontal,15).frame(minHeight:52.5)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("分享时显示金额")
                .accessibilityValue(shareAmounts ? "开" : "关")
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.commaSeparatedText,.plainText]) { result in
            do {
                let url=try result.get(), access=url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize
                guard let size, size<=50*1024*1024 else { throw LedgerError.format }
                let incoming=try LedgerCSV.decode(Data(contentsOf:url))
                reviewImport(try LedgerImportReview(base:store.data.entries,incoming:incoming))
            } catch {
                if (error as? CocoaError)?.code != .userCancelled && (error as? URLError)?.code != .cancelled {
                    store.error=error.localizedDescription
                }
            }
        }
        .fileExporter(isPresented:$exporting,document:doc,contentType:.commaSeparatedText,defaultFilename:"浪理财Lite-交易流水") { result in
            if case .failure(let error)=result,
               (error as? CocoaError)?.code != .userCancelled && (error as? URLError)?.code != .cancelled {
                store.error=error.localizedDescription
            }
        }
    }
    private func heading(_ title:String) -> some View {
        Text(title).font(.system(size:12.5,weight:.bold)).foregroundStyle(Ink.muted).padding(.leading,6)
    }
}

/// Reuse the decimal formatter across visible ledger rows and editor summaries.
private final class EntryTotalFormatter: @unchecked Sendable {
    private let lock=NSLock()
    private let formatter:NumberFormatter = {
        let f=NumberFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator=false
        f.minimumFractionDigits=0
        f.maximumFractionDigits=8
        f.roundingMode = .halfUp
        return f
    }()
    func string(_ value:Decimal) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from:NSDecimalNumber(decimal:value)) ?? "—"
    }
}

enum EntryInput {
    static func optionalText(_ value:String) -> String {
        value.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func currencyHint(symbol:String,currency:Currency) -> String? {
        let s=normalizeSymbol(symbol)
        guard validSymbol(s) else { return nil }
        let expected=currencyForSymbol(s)
        return expected==currency ? nil : "证券代码对应 \(expected.rawValue)，请检查币种"
    }
    // Android multiplies BigDecimal values and rejects products with precision > 40.
    // Build the unscaled product first so Decimal cannot silently round it.
    static func tradeTotal(shares:String,price:String) -> Decimal? {
        guard positiveDecimal(shares) != nil, positiveDecimal(price) != nil else { return nil }
        func parts(_ text:String) -> ([Int],Int) {
            let clean=text.trimmingCharacters(in:.whitespacesAndNewlines)
            let components=clean.split(separator:".")
            let scale=components.count == 2 ? components[1].count : 0
            let digits=components.joined().utf8.map { Int($0)-48 }
            return (Array(digits.reversed()),scale)
        }
        let (a,sa)=parts(shares), (b,sb)=parts(price)
        var product=Array(repeating:0,count:a.count+b.count)
        for i in a.indices {
            for j in b.indices { product[i+j] += a[i]*b[j] }
        }
        for i in 0..<(product.count-1) {
            product[i+1] += product[i]/10
            product[i] %= 10
        }
        while product.count>1 && product.last==0 { product.removeLast() }
        // BigDecimal precision includes trailing zeros in the unscaled product.
        guard product.count<=40 else { return nil }
        let scale=sa+sb
        var digits=Array(product.reversed()).map(String.init).joined()
        if scale>0 {
            if digits.count<=scale { digits=String(repeating:"0",count:scale-digits.count+1)+digits }
            digits.insert(".",at:digits.index(digits.endIndex,offsetBy:-scale))
        }
        func canonical(_ value:String) -> String {
            let p=value.split(separator:".",omittingEmptySubsequences:false)
            let integer=String(p[0].drop(while:{$0=="0"}))
            var fraction=p.count>1 ? String(p[1]) : ""
            while fraction.last=="0" { fraction.removeLast() }
            return (integer.isEmpty ? "0" : integer)+(fraction.isEmpty ? "" : "."+fraction)
        }
        guard let result=Decimal(string:digits,locale:Locale(identifier:"en_US_POSIX")),
              !result.isNaN, canonical(NSDecimalNumber(decimal:result).stringValue)==canonical(digits) else { return nil }
        return result
    }
    private static let totals=EntryTotalFormatter()
    static func displayTotal(_ value:Decimal) -> String { totals.string(value) }
    static func positiveDecimal(_ value:String) -> Decimal? {
        let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.count<=60, text.range(of:#"^[0-9]+([.][0-9]+)?$"#,options:.regularExpression) != nil,
              let n=Decimal(string:text), n>0 else { return nil }
        let parts=text.split(separator:".",omittingEmptySubsequences:false)
        guard (parts.count<2 || parts[1].count<=24), text.filter(\.isNumber).count<=32 else { return nil }
        return n
    }
}
/// Android limits standard dialogs to 560 dp, with 12 dp outer margins.
enum EntryPanelMetrics {
    static let scale:CGFloat=0.9375
    static let maxWidth:CGFloat=(560-2*12)*scale
    static let radius:CGFloat=26*scale
}
private struct EntryPanelSurface:ViewModifier {
    func body(content:Content) -> some View {
        let shape=RoundedRectangle(cornerRadius:EntryPanelMetrics.radius)
        content.background(shape.fill(LinearGradient(
            colors:[Ink.adaptive(0x212226,0xffffff,darkAlpha:0.96),Ink.adaptive(0x191a1e,0xf5f7fa,darkAlpha:0.97)],
            startPoint:.top,endPoint:.bottom)))
            .overlay(shape.strokeBorder(LinearGradient(
                colors:[Ink.adaptive(0xffffff,0x000000,darkAlpha:0.15,lightAlpha:0.11),
                        Ink.adaptive(0xffffff,0x000000,darkAlpha:0.05,lightAlpha:0.07)],
                startPoint:.top,endPoint:.bottom),lineWidth:1))
    }
}
struct EntryPanel<Content:View>:View {
    let close:()->Void
    var fitContent=false
    @ViewBuilder var content:()->Content
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture(perform:close)
                Group {
                    if fitContent {
                        // These panels already bound their own scrollable bodies.
                        // A ViewThatFits fallback with a fixed-height ScrollView
                        // introduces a large empty area above short action menus.
                        content().fixedSize(horizontal:false,vertical:true)
                    } else {
                        ViewThatFits(in:.vertical) {
                            content().fixedSize(horizontal:false,vertical:true)
                            ScrollView { content() }.frame(height:max(80,geo.size.height*0.90))
                        }
                    }
                }
                .frame(maxWidth:EntryPanelMetrics.maxWidth)
                .modifier(EntryPanelSurface())
                .padding(.horizontal,11).padding(.bottom,8)
                .frame(maxWidth:.infinity)
            }
        }
        .background { WindowPanelEscape(close:close) }
    }
}

private struct EntryFieldsHeight:PreferenceKey {
    static var defaultValue:CGFloat=0
    static func reduce(value:inout CGFloat,nextValue:()->CGFloat) { value=nextValue() }
}
struct EntryEditor: View {
    var existing:Entry? = nil
    var initialSymbol:String? = nil
    var maxBodyHeight:CGFloat? = nil
    var onSaved:(()->Void)? = nil
    var onCancel:(()->Void)? = nil
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    @State private var kind: EntryKind = .buy
    @State private var currency: Currency = .usd
    @State private var initialDate = Date()
    @State private var dateText = ""
    @State private var symbol = ""
    @State private var name = ""
    @State private var shares = ""
    @State private var price = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var error: String?
    @State private var loaded=false
    @State private var fieldsHeight:CGFloat=400
    private var tradeAmount: Decimal? { EntryInput.tradeTotal(shares:shares,price:price) }
    private var currencyHint:String? {
        kind.isTrade ? EntryInput.currencyHint(symbol:symbol,currency:currency) : nil
    }
    private static let currencies:[Currency]=[.usd,.hkd,.cny]
    private static func formatter() -> DateFormatter {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone = .current
        f.dateFormat="yyyy-MM-dd HH:mm"
        f.isLenient=false
        return f
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10*0.9375) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,6)
            Text(existing == nil ? "新增流水" : "编辑流水").font(.system(size:20*EntryPanelMetrics.scale,weight:.bold))
            Text("时间采用本机时区").font(.system(size:13)).foregroundStyle(Ink.muted)
                .padding(.bottom,2)
            if let maxBodyHeight {
                ScrollView {
                    formFields.fixedSize(horizontal:false,vertical:true)
                        .background(GeometryReader { geo in Color.clear.preference(key:EntryFieldsHeight.self,value:geo.size.height) })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height:min(fieldsHeight,maxBodyHeight))
                .onPreferenceChange(EntryFieldsHeight.self) { if $0>0 && abs(fieldsHeight-$0)>0.5 { fieldsHeight=$0 } }
            } else { formFields }
            if let error {
                Text(error).font(.system(size:12)).foregroundStyle(Ink.down)
                    .fixedSize(horizontal:false,vertical:true)
                    .accessibilityLabel("输入错误，"+error)
            }
            HStack(spacing:10) {
                Button { cancel() } label: {
                    Text("取消").font(.system(size:15*EntryPanelMetrics.scale,weight:.bold))
                        .frame(maxWidth:.infinity,minHeight:48*0.9375)
                        .background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
                }.keyboardShortcut(.cancelAction)
                Button { save() } label: {
                    Text("保存").font(.system(size:15*EntryPanelMetrics.scale,weight:.bold))
                        .foregroundStyle(Ink.adaptive(0x14161a,0xffffff))
                        .frame(maxWidth:.infinity,minHeight:48*0.9375)
                        .background(Ink.adaptive(0xe8ecf2,0x1a1e24),in:RoundedRectangle(cornerRadius:16))
                }.keyboardShortcut(.defaultAction)
            }.buttonStyle(.plain).padding(.top,8)
        }
        .padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
        .frame(maxWidth:.infinity,alignment:.leading)
        .foregroundStyle(Ink.text)
        .onAppear {
            guard !loaded else { return }
            loaded=true
            if let initialSymbol, existing==nil {
                symbol=initialSymbol; currency=currencyForSymbol(initialSymbol)
                name=SecuritySearch.aliases[initialSymbol]?.first ?? ""
            }
            if let e=existing {
                kind=e.kind; currency=e.currency; initialDate=e.date; symbol=e.symbol; name=e.name; note=e.note
                if e.kind.isTrade { shares=decimalText(e.shares); price=decimalText(e.price) }
                else { amount=decimalText(e.amount) }
            }
            dateText=Self.formatter().string(from:initialDate)
        }
        .onChange(of:kind) { _,_ in error=nil }
        .onChange(of:currency) { _,_ in error=nil }
    }
    private var formFields:some View {
        VStack(alignment:.leading,spacing:10*0.9375) {
            entrySegments(EntryKind.allCases,selection:$kind,label:{$0.title})
            entrySegments(Self.currencies,selection:$currency,label:{$0.rawValue})
            field("发生时间",hint:"yyyy-MM-dd HH:mm",value:$dateText)
            if kind.isTrade {
                HStack(alignment:.top,spacing:8) {
                    field("证券代码",hint:"如 AAPL",value:$symbol)
                    field("证券名称",hint:"选填",value:$name)
                }
                if let currencyHint {
                    Text(currencyHint).font(.system(size:12)).foregroundStyle(Ink.muted)
                        .fixedSize(horizontal:false,vertical:true)
                }
                HStack(alignment:.top,spacing:8) {
                    field("数量",hint:"股数",value:$shares)
                    field("成交价格",hint:"单价",value:$price)
                }
                Text("预估成交总额：" + (tradeAmount.map {
                    currency.rawValue+" "+EntryInput.displayTotal($0)
                } ?? "—"))
                    .font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.muted)
                    .padding(.horizontal,12).padding(.vertical,8)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(Ink.pill,in:RoundedRectangle(cornerRadius:10))
            } else {
                field("金额",hint:"请输入金额",value:$amount)
            }
            field("备注",hint:"选填",value:$note)
        }
    }
    private func entrySegments<T:Hashable>(_ options:[T],selection:Binding<T>,label:@escaping (T)->String) -> some View {
        HStack(spacing:0) {
            ForEach(options,id:\.self) { item in
                Button { selection.wrappedValue=item } label: {
                    Text(label(item)).font(.system(size:13*EntryPanelMetrics.scale,weight:selection.wrappedValue==item ? .bold : .regular))
                        .foregroundStyle(selection.wrappedValue==item ? Ink.text : Ink.muted)
                        .frame(maxWidth:.infinity,minHeight:36*0.9375)
                        .background(selection.wrappedValue==item ? Ink.adaptive(0x42444a,0xffffff) : .clear,in:RoundedRectangle(cornerRadius:9))
                        .overlay {
                            if selection.wrappedValue==item {
                                RoundedRectangle(cornerRadius:9).strokeBorder(Ink.stroke,lineWidth:0.8)
                            }
                        }
                }.buttonStyle(.plain)
            }
        }.padding(3).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Ink.stroke,lineWidth:0.7))
    }
    private func field(_ title:String,hint:String,value:Binding<String>) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.system(size:11.5)).foregroundStyle(Ink.muted)
            TextField("",text:value,prompt:Text(hint).foregroundStyle(Ink.muted)).textFieldStyle(.plain)
                .font(.system(size:15*EntryPanelMetrics.scale)).padding(.horizontal,13)
                .frame(maxWidth:.infinity,minHeight:52*0.9375)
                .dataSurface(radius:13.125,pill:true)
                .accessibilityLabel(title)
                .onChange(of:value.wrappedValue) { _,_ in error=nil }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func cancel() {
        if let onCancel { onCancel() } else if windowDismiss.isPresented { windowDismiss() } else { dismiss() }
    }
    func save() {
        let f=Self.formatter(), raw=dateText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let parsed=f.date(from:raw), f.string(from:parsed)==raw else {
            error="时间格式应为 yyyy-MM-dd HH:mm"; return
        }
        guard kind.isTrade ? EntryInput.positiveDecimal(shares) != nil && EntryInput.positiveDecimal(price) != nil
                          : EntryInput.positiveDecimal(amount) != nil else {
            error="请输入大于零的有效数字，最多 24 位小数"; return
        }
        let s=normalizeSymbol(symbol)
        if kind.isTrade {
            guard validSymbol(s) else { error="请输入有效的证券代码"; return }
            guard currencyForSymbol(s)==currency else {
                error="证券市场与币种不一致，请检查代码及币种"; return
            }
            guard tradeAmount != nil else {
                error="成交金额位数过多，请减少数量或价格的位数"; return
            }
        }
        var entry=Entry(kind:kind,currency:currency,symbol:kind.isTrade ? s : "",name:kind.isTrade ? EntryInput.optionalText(name) : "",
                        date:raw==f.string(from:initialDate) ? initialDate : parsed,
                        amount:kind.isTrade ? (tradeAmount ?? 0) : EntryInput.positiveDecimal(amount) ?? 0,
                        shares:kind.isTrade ? EntryInput.positiveDecimal(shares) ?? 0 : 0,price:kind.isTrade ? EntryInput.positiveDecimal(price) ?? 0 : 0,note:EntryInput.optionalText(note))
        if let existing {
            entry.id=existing.id; entry.voided=existing.voided
            if existing.kind==kind && existing.currency==currency && existing.symbol==entry.symbol {
                entry.marketVerified=existing.marketVerified
                entry.sourceMarket=existing.sourceMarket
            }
            if entry.date==existing.date { entry.sourceTimestamp=existing.sourceTimestamp }
            if existing.kind==kind && existing.shares==entry.shares && existing.price==entry.price && kind.isTrade {
                entry.amount=existing.amount
            }
        }
        do {
            if existing != nil { try store.updateEntry(entry) } else { try store.add(entry) }
            if let onCancel { onCancel() } else if windowDismiss.isPresented { windowDismiss() } else { dismiss() }
            onSaved?(); Task { await store.refresh() }
        } catch { self.error=error.localizedDescription }
    }
}
struct EntryStandalone:View {
    var existing:Entry? = nil
    var initialSymbol:String? = nil
    var body:some View {
        EntryEditor(existing:existing,initialSymbol:initialSymbol)
            .frame(maxWidth:520)
            .background(Ink.card)
    }
}
struct LedgerPage: View {
    @EnvironmentObject var store: PortfolioStore
    var back:(()->Void)? = nil
    var presentEntry:((Entry?)->Void)? = nil
    var manageEntry:((Entry)->Void)? = nil
    var wide=false
    @State private var pending:Entry?
    @State private var editing:Entry?
    @State private var creating=false
    @State private var operation:Entry?
    @State private var operationError:String?
    @State private var filter:LedgerFilter = .all
    @State private var visibleEntries:[Entry]=[]
    private func refreshEntries() {
        visibleEntries=LedgerPresentation.entries(store.data.entries,filter:filter)
    }
    var body:some View {
        Group {
            if back == nil { ScrollView { pageContent } } else { pageContent }
        }
        .onChange(of:store.data.entries,initial:true) { _,_ in refreshEntries() }
        .onAppear { filter=LedgerPresentation.lastFilter }
        .onChange(of:filter) { _,value in
            LedgerPresentation.lastFilter=value
            refreshEntries()
        }
    }
    private var pageContent:some View {
        return VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                if let back {
                    Button(action:back) {
                        DataRightGlyph(back:true,size:19.7)
                            .frame(width:39.4,height:39.4).dataSurface(radius:14.1,pill:true)
                    }.buttonStyle(.plain).accessibilityLabel("返回数据")
                }
                Text("交易流水 · \(store.data.entries.count) 条").font(NativeTypography.heading(19.7))
                Spacer(minLength:0)
            }.frame(minHeight:45).padding(.bottom,-4)
            HStack(spacing:0) {
                ForEach(LedgerFilter.allCases,id:\.self) { item in
                    Button {
                        guard filter != item else { return }
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
                        withAnimation(.easeInOut(duration:0.16)) { filter=item }
                    } label: {
                        Text(item.rawValue).font(.system(size:12.2,weight:filter==item ? .bold : .regular))
                            .foregroundStyle(filter==item ? Ink.text : Ink.muted)
                            .frame(maxWidth:.infinity,minHeight:35.625)
                            .background(filter==item ? Ink.adaptive(0x42444a,0xffffff) : .clear,in:RoundedRectangle(cornerRadius:10))
                            .overlay {
                                if filter==item { RoundedRectangle(cornerRadius:10).strokeBorder(Ink.stroke,lineWidth:0.8) }
                            }
                    }.buttonStyle(.plain).accessibilityAddTraits(filter==item ? [.isSelected] : [])
                }
            }.padding(4).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:1))
                .padding(.bottom,-6)
            if visibleEntries.isEmpty {
                Text(store.data.entries.isEmpty ? "暂无流水记录" : "该分类下暂无流水")
                    .font(.callout).foregroundStyle(Ink.muted).padding(24).frame(maxWidth:.infinity)
            } else {
                LazyVStack(spacing:0) {
                    ForEach(visibleEntries) { e in
                        Button { if let manageEntry { manageEntry(e) } else { pending=e } } label: {
                            HStack(spacing:0) {
                                if !e.symbol.isEmpty {
                                    if BadgeCache.shared.image(e.symbol,heatmap:true) != nil {
                                        StockBadge(symbol:e.symbol,size:33.75,androidArtwork:true)
                                    }
                                    else {
                                        Text(String(e.symbol.prefix(3))).font(.system(size:9.4,weight:.bold))
                                            .foregroundStyle(.black).frame(width:33.75,height:33.75)
                                            .background(.white,in:Circle())
                                            .overlay(Circle().strokeBorder(Ink.stroke,lineWidth:0.94))
                                    }
                                }
                                else {
                                    Text(e.kind.title).font(.system(size:10.3,weight:.bold)).foregroundStyle(kindColor(e))
                                        .frame(width:34,height:34).background(kindBackground(e),in:RoundedRectangle(cornerRadius:9.4))
                                }
                                VStack(alignment:.leading,spacing:2.8) {
                                    HStack(spacing:5.6) {
                                        Text(e.symbol.isEmpty ? e.kind.title : e.symbol+(e.name.isEmpty || e.name==e.symbol ? "" : "  "+e.name))
                                            .font(NativeTypography.heading(13.6)).lineLimit(1).truncationMode(.tail)
                                        if !e.symbol.isEmpty {
                                            Text(e.kind.title).font(NativeTypography.heading(9.85))
                                                .foregroundStyle(kindColor(e)).fixedSize()
                                                .padding(.horizontal,5.6).padding(.vertical,2)
                                                .background(kindBackground(e),in:RoundedRectangle(cornerRadius:5.6))
                                        }
                                        if e.voided {
                                            Text("已作废").font(NativeTypography.heading(9.85)).foregroundStyle(Ink.muted)
                                                .fixedSize().padding(.horizontal,5.6).padding(.vertical,2)
                                                .background(Ink.pill,in:RoundedRectangle(cornerRadius:5.6))
                                        }
                                    }
                                    Text(LedgerPresentation.timestamp(e.date)+(e.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "" : " · "+e.note))
                                        .font(NativeTypography.regular(10.8)).foregroundStyle(Ink.muted).lineLimit(1)
                                }.padding(.leading,9.375).padding(.trailing,7.5)
                                Spacer(minLength:0)
                                VStack(alignment:.trailing,spacing:2.8) {
                                    Text((e.kind == .deposit ? "+" : e.kind == .withdrawal ? "−" : "")+e.currency.rawValue+" "+EntryInput.displayTotal(e.amount)).font(NativeTypography.heading(13.6)).fixedSize()
                                    if e.kind.isTrade {
                                        Text(EntryInput.displayTotal(e.shares)+" 股 · "+EntryInput.displayTotal(e.price)).font(NativeTypography.regular(10.8)).foregroundStyle(Ink.muted).fixedSize()
                                    }
                                }
                            }.foregroundStyle(Ink.text).padding(.horizontal,14).padding(.vertical,11.75)
                                .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).opacity(e.voided ? 0.52 : 1)
                        }.buttonStyle(.plain)
                        .accessibilityHint("点击管理流水")
                        if e.id != visibleEntries.last?.id { Rectangle().fill(Ink.adaptive(0x2d2d30,0xe4e6e9)).frame(height:1).padding(.horizontal,14) }
                    }
                }.padding(.vertical,3.75).surface(radius:18.75)
            }
            Button { if let presentEntry { presentEntry(nil) } else { creating=true } } label: {
                Text("新增流水").font(.system(size:14.1,weight:.bold))
                    .frame(maxWidth:.infinity,minHeight:46.9).dataSurface(radius:14.1,pill:true)
            }.buttonStyle(.plain)
        }
        .padding(back == nil ? 22 : 0)
        .frame(maxWidth:back == nil ? 480 : .infinity,alignment:.leading)
        .frame(minHeight:back == nil ? 480 : nil,alignment:.topLeading)
        .windowSheet(item:$pending,width:440,height:300) { e in
            LedgerActionPanel(entry:e,confirming:false,edit:{
                pending=nil
                if let presentEntry { presentEntry(e) } else { editing=e }
            },proceed:{ pending=nil; operation=e },confirm:{},cancel:{ pending=nil })
        }
        .windowSheet(item:$operation,width:440,height:300) { e in
            LedgerActionPanel(entry:e,confirming:true,error:operationError,edit:{},proceed:{},confirm:{
                do { try store.setVoided(e.id,!e.voided); operation=nil; operationError=nil }
                catch { operationError=error.localizedDescription }
            },cancel:{ operation=nil; operationError=nil })
        }
        .windowSheet(item:$editing) { EntryStandalone(existing:$0).environmentObject(store) }
        .windowSheet(isPresented:$creating) { EntryStandalone().environmentObject(store) }
    }
    private func kindColor(_ e:Entry) -> Color {
        e.voided ? Ink.muted : e.kind == .buy || e.kind == .deposit ? Ink.up : Ink.down
    }
    private func kindBackground(_ e:Entry) -> Color {
        if e.voided { return Ink.pill }
        return e.kind == .buy || e.kind == .deposit
            ? Ink.adaptive(0x1f3a2e,0xe6f4ec) : Ink.adaptive(0x45282a,0xfbe9e8)
    }
}

enum LedgerFilter:String,CaseIterable {
    case all="全部", buy="买入", sell="卖出", cash="出入金"
    func includes(_ kind:EntryKind) -> Bool {
        switch self {
        case .all: return true
        case .buy: return kind == .buy
        case .sell: return kind == .sell
        case .cash: return kind == .deposit || kind == .withdrawal
        }
    }
}

enum LedgerPresentation {
    // Android keeps the selected filter while navigating within the activity.
    @MainActor static var lastFilter:LedgerFilter = .all
    static func entries(_ entries:[Entry],filter:LedgerFilter) -> [Entry] {
        entries.reversed().filter { filter.includes($0.kind) }
    }
    private static let formatter:DateFormatter = {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat="MM-dd HH:mm"
        return formatter
    }()
    static func timestamp(_ date:Date) -> String {
        return formatter.string(from:date)
    }
}
struct LedgerActionPanel:View {
    let entry:Entry
    let confirming:Bool
    var error:String?=nil
    let edit:()->Void
    let proceed:()->Void
    let confirm:()->Void
    let cancel:()->Void
    private var operation:String { entry.voided ? "恢复流水" : "作废流水" }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,15)
            Text(confirming ? operation : "管理流水").font(.system(size:20*EntryPanelMetrics.scale,weight:.bold))
                .padding(.bottom,11)
            if confirming {
                Text(entry.voided ? "恢复后重新计入账本。如果导致后续余额或持仓不足，操作将被拒绝。"
                                  : "作废后不再计入账本。如果导致后续余额或持仓不足，操作将被拒绝。")
                    .font(.system(size:13.1)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal:false,vertical:true)
                    .padding(.bottom,6)
                if let error {
                    Text(error).font(.system(size:12)).foregroundStyle(Ink.down).padding(.bottom,4)
                }
                HStack(spacing:10) {
                    action("取消",primary:false,run:cancel)
                    action(operation,primary:true,run:confirm)
                }.padding(.top,11)
            } else {
                VStack(spacing:7.5) {
                    action("编辑流水",primary:false,leading:true,run:edit)
                    action(operation,primary:false,leading:true,run:proceed)
                }
                action("取消",primary:false,run:cancel).padding(.top,19.5)
            }
        }.padding(.horizontal,18.75).padding(.top,11.25).padding(.bottom,16.9)
            .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(Ink.text)
    }
    private func action(_ title:String,primary:Bool,leading:Bool=false,run:@escaping ()->Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15*EntryPanelMetrics.scale,weight:leading ? .regular : .bold))
                .foregroundStyle(primary ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                .frame(maxWidth:.infinity,minHeight:(leading ? 54 : 50)*0.9375,alignment:leading ? .leading : .center)
                .padding(.horizontal,leading ? 14 : 0)
                .background(primary ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.pill,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:primary ? 0 : 0.8))
        }.buttonStyle(.plain)
    }
}
