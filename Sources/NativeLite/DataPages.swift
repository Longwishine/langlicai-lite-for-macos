import SwiftUI
import UniformTypeIdentifiers

struct DataPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Binding var section: String
    var open: (LiteSheet)->Void
    var edit:((Entry?)->Void)? = nil
    var manage:((Entry)->Void)? = nil
    var reviewImport:(LedgerImportReview)->Void = {_ in}
    @AppStorage("realizedGroup") private var realizedGroup = "按标的"
    @State private var newsSettings=false
    @AppStorage("shareAmounts") private var shareAmounts=false
    var body: some View {
        if section == "交易流水" {
            LedgerPage(back:{section="数据"},presentEntry:edit,manageEntry:manage)
        } else if section == "迁移与备份" {
            MigrationPage(back:{section="数据"},open:open,reviewImport:reviewImport)
        } else {
            Text("数据").font(NativeTypography.heading(24)).offset(y:-0.5)
                .frame(maxWidth:.infinity,minHeight:45,alignment:.leading).padding(.leading,4).padding(.bottom,-4)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:4),spacing:4) {
                shortcut("交易录入",.write) { open(.entry) }
                shortcut("数据状态",.status) { open(.status) }
                shortcut("交易流水",.book) { section="交易流水" }
                shortcut("理财师",.advisor) { section="理财师" }
            }.padding(.horizontal,8).padding(.vertical,10).surface(radius:22).padding(.bottom,-1)
            RealizedCard(group:$realizedGroup,openDetail:{ open(.realized($0)) })
            heading("行情模式")
            QuoteModePicker(advanced:$store.advanced) { Task { await store.refresh() } }
            heading("股票池市场")
            SegmentBar(options:["美股","港股","沪深"],selection:$store.poolMarket,label:{$0},expanded:true)
            heading("外观")
            HStack(spacing:6) {
                ForEach(["system","light","dark"],id:\.self) { mode in
                    Button { withAnimation(.easeInOut(duration:0.25)) { store.darkMode=mode } } label: {
                        VStack(spacing:7) {
                            ThemePreview(mode:mode,selected:store.darkMode==mode)
                            Text(["system":"跟随系统","light":"浅色","dark":"深色"][mode] ?? mode)
                                .font(.system(size:12,weight:store.darkMode==mode ? .bold : .regular))
                                .foregroundStyle(store.darkMode==mode ? Ink.text : Ink.muted)
                        }.padding(8).frame(maxWidth:.infinity)
                            .background(store.darkMode==mode ? Ink.primaryTile : Ink.card,in:RoundedRectangle(cornerRadius:15))
                    }.buttonStyle(.plain)
                }
            }.padding(8).surface(radius:20)
            heading("管理")
            DataGroup {
                DataLink(icon:.cloud,title:"流水迁移与云备份") { section="迁移与备份" }
                DataLink(icon:.news,title:"新闻关注词") { newsSettings=true }
                DataLink(icon:.update,title:"增量更新",value:NativeUpdateService.installed.description,last:true) { open(.updates) }
            }
            VStack(spacing:4) {
                Text("Co-Engineered with OpenAI and Gemini")
                Text("Langlicai Finance Terminal 2026–2027 ©")
            }.font(.system(size:10)).foregroundStyle(Ink.muted).frame(maxWidth:.infinity).padding(.vertical,10)
                .sheet(isPresented:$newsSettings) { NewsSettings().environmentObject(store) }
        }
    }
    func heading(_ text:String) -> some View {
        Text(text).font(.system(size:13,weight:.bold)).foregroundStyle(Ink.muted).padding(.leading,6).padding(.bottom,-4)
    }
    func shortcut(_ text:String,_ icon:DataGlyph,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            VStack(spacing:7) {
                DataGlyphView(glyph:icon).frame(width:45,height:45)
                    .controlSurface(radius:16,pill:true)
                Text(text).font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth:.infinity).padding(.vertical,5.625).foregroundStyle(Ink.text)
        }.buttonStyle(.plain)
    }
}
struct DataGroup<Content:View>:View {
    @ViewBuilder var content:()->Content
    var body:some View { VStack(spacing:0,content:content).padding(.vertical,2).surface(radius:22) }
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
                HStack(spacing:12) {
                    DataGlyphView(glyph:icon,size:17).frame(width:28,height:28)
                        .controlSurface(radius:10,pill:true)
                    Text(title).font(.system(size:14.1))
                    Spacer()
                    if !value.isEmpty { Text(value).font(.system(size:13)).foregroundStyle(Ink.muted) }
                    Image(systemName:"chevron.right").font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.muted)
                }.foregroundStyle(Ink.text).padding(.horizontal,15).frame(minHeight:52.5).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !last { Rectangle().fill(.white.opacity(0.10)).frame(height:0.5).padding(.leading,50).padding(.trailing,16) }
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
                        LinearGradient(colors:[.clear,.black],startPoint:.leading,endPoint:.trailing)
                    }
                }
            }.frame(width:w,height:h).clipShape(RoundedRectangle(cornerRadius:10))
                .overlay {
                    RoundedRectangle(cornerRadius:10).strokeBorder(selected ? Ink.text : Ink.stroke,lineWidth:selected ? 1.9 : 1)
                }
                .frame(width:g.size.width,height:g.size.height)
        }.frame(height:64)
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
                Image(systemName:"chevron.left").font(.system(size:17,weight:.semibold))
                    .frame(width:40,height:40).controlSurface(radius:15,pill:true)
            }.buttonStyle(.plain).accessibilityLabel("返回数据")
            Text("迁移与备份").font(.system(size:21,weight:.bold))
        }.frame(minHeight:45)
        heading("云端与本地快照").padding(.bottom,-4)
        DataGroup {
            DataLink(icon:.cloud,title:"OneDrive 云备份",value:"云端同步") { open(.cloud) }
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
        HStack(spacing:12) {
            DataGlyphView(glyph:.eye,size:17).frame(width:28,height:28)
                .controlSurface(radius:10,pill:true)
            Text("分享时显示金额").font(.system(size:14.1))
            Spacer()
            Toggle("",isOn:$shareAmounts).labelsHidden().toggleStyle(StatusSwitchStyle())
                .accessibilityLabel("分享时显示金额")
        }.padding(.horizontal,15).frame(minHeight:56).controlSurface(radius:22)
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

enum EntryInput {
    static func displayTotal(_ value:Decimal) -> String {
        let formatter=NumberFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator=false
        formatter.minimumFractionDigits=0
        formatter.maximumFractionDigits=8
        formatter.roundingMode = .halfUp
        return formatter.string(from:NSDecimalNumber(decimal:value)) ?? "—"
    }
    static func positiveDecimal(_ value:String) -> Decimal? {
        let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
        guard text.count<=60, text.range(of:#"^[0-9]+([.][0-9]+)?$"#,options:.regularExpression) != nil,
              let n=Decimal(string:text), n>0 else { return nil }
        let parts=text.split(separator:".",omittingEmptySubsequences:false)
        guard (parts.count<2 || parts[1].count<=24), text.filter(\.isNumber).count<=32 else { return nil }
        return n
    }
}
struct EntryPanel<Content:View>:View {
    let close:()->Void
    @ViewBuilder var content:()->Content
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.bottom) {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture(perform:close)
                ViewThatFits(in:.vertical) {
                    content().fixedSize(horizontal:false,vertical:true)
                    ScrollView { content() }.frame(height:max(80,geo.size.height*0.90))
                }
                .frame(maxWidth:520)
                .background(Ink.card,in:RoundedRectangle(cornerRadius:22))
                .overlay(RoundedRectangle(cornerRadius:22).strokeBorder(Ink.stroke,lineWidth:1))
                .padding(.horizontal,11).padding(.bottom,8)
                .frame(maxWidth:.infinity)
            }
        }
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
    private var tradeAmount: Decimal { (EntryInput.positiveDecimal(shares) ?? 0) * (EntryInput.positiveDecimal(price) ?? 0) }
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
                .frame(maxWidth:.infinity).padding(.bottom,2)
            Text(existing == nil ? "新增流水" : "编辑流水").font(.system(size:20,weight:.bold))
            Text("时间采用本机时区").font(.system(size:13)).foregroundStyle(Ink.muted)
                .padding(.bottom,2)
            if let maxBodyHeight, kind.isTrade {
                ScrollView {
                    formFields.fixedSize(horizontal:false,vertical:true)
                        .background(GeometryReader { geo in Color.clear.preference(key:EntryFieldsHeight.self,value:geo.size.height) })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height:min(fieldsHeight,maxBodyHeight))
                .onPreferenceChange(EntryFieldsHeight.self) { if $0>0 && abs(fieldsHeight-$0)>0.5 { fieldsHeight=$0 } }
            } else { formFields }
            HStack(spacing:10) {
                Button { cancel() } label: {
                    Text("取消").font(.system(size:15,weight:.bold))
                        .frame(maxWidth:.infinity,minHeight:48*0.9375)
                        .background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
                        .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
                }.keyboardShortcut(.cancelAction)
                Button { save() } label: {
                    Text("保存").font(.system(size:15,weight:.bold))
                        .foregroundStyle(Color(white:0.12))
                        .frame(maxWidth:.infinity,minHeight:48*0.9375)
                        .background(Color(white:0.92),in:RoundedRectangle(cornerRadius:16))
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
        .onChange(of:symbol) { _,new in
            let s=normalizeSymbol(new)
            if validSymbol(s), MarketService.code(s) != nil { currency=currencyForSymbol(s) }
        }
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
                HStack(alignment:.top,spacing:8) {
                    field("数量",hint:"股数",value:$shares)
                    field("成交价格",hint:"单价",value:$price)
                }
                Text("预估成交总额：" + (tradeAmount>0
                     ? currency.rawValue+" "+EntryInput.displayTotal(tradeAmount) : "—"))
                    .font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.muted)
                    .padding(.horizontal,12).padding(.vertical,8)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(Ink.pill,in:RoundedRectangle(cornerRadius:10))
            } else {
                field("金额",hint:"请输入金额",value:$amount)
            }
            field("备注",hint:"选填",value:$note)
            if let error { Text(error).font(.caption).foregroundStyle(Ink.down) }
        }
    }
    private func entrySegments<T:Hashable>(_ options:[T],selection:Binding<T>,label:@escaping (T)->String) -> some View {
        HStack(spacing:0) {
            ForEach(options,id:\.self) { item in
                Button { selection.wrappedValue=item } label: {
                    Text(label(item)).font(.system(size:13,weight:selection.wrappedValue==item ? .bold : .regular))
                        .foregroundStyle(selection.wrappedValue==item ? Ink.text : Ink.muted)
                        .frame(maxWidth:.infinity,minHeight:36*0.9375)
                        .background(selection.wrappedValue==item ? Ink.primaryTile : .clear,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
        }.padding(3).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Ink.stroke,lineWidth:0.7))
    }
    private func field(_ title:String,hint:String,value:Binding<String>) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.system(size:11.5)).foregroundStyle(Ink.muted)
            TextField("",text:value,prompt:Text(hint).foregroundStyle(Ink.muted)).textFieldStyle(.plain)
                .font(.system(size:15)).padding(.horizontal,13)
                .frame(maxWidth:.infinity,minHeight:48*0.9375)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:0.8))
                .accessibilityLabel(title)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func cancel() {
        if let onCancel { onCancel() } else { dismiss() }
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
        var entry=Entry(kind:kind,currency:currency,symbol:kind.isTrade ? s : "",name:kind.isTrade ? (name.isEmpty ? s : name) : "",
                        date:raw==f.string(from:initialDate) ? initialDate : parsed,
                        amount:kind.isTrade ? tradeAmount : EntryInput.positiveDecimal(amount) ?? 0,
                        shares:kind.isTrade ? EntryInput.positiveDecimal(shares) ?? 0 : 0,price:kind.isTrade ? EntryInput.positiveDecimal(price) ?? 0 : 0,note:note)
        if let existing {
            entry.id=existing.id; entry.voided=existing.voided
            if existing.kind==kind && existing.shares==entry.shares && existing.price==entry.price && kind.isTrade {
                entry.amount=existing.amount
            }
        }
        do {
            if existing != nil { try store.updateEntry(entry) } else { try store.add(entry) }
            if let onCancel { onCancel() } else { dismiss() }
            onSaved?(); Task { await store.refresh() }
        } catch { self.error=error.localizedDescription }
    }
}
struct EntryStandalone:View {
    var existing:Entry? = nil
    var initialSymbol:String? = nil
    var body:some View {
        EntryEditor(existing:existing,initialSymbol:initialSymbol)
            .frame(width:341)
            .background(Ink.card)
    }
}
struct LedgerPage: View {
    @EnvironmentObject var store: PortfolioStore
    var back:(()->Void)? = nil
    var presentEntry:((Entry?)->Void)? = nil
    var manageEntry:((Entry)->Void)? = nil
    @State private var pending:Entry?
    @State private var editing:Entry?
    @State private var creating=false
    @State private var operation:Entry?
    @State private var filter="全部"
    private var entries:[Entry] {
        store.data.entries.reversed().filter { e in
            switch filter {
            case "买入": return e.kind == .buy
            case "卖出": return e.kind == .sell
            case "出入金": return !e.kind.isTrade
            default: return true
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                if let back {
                    Button(action:back) {
                        Image(systemName:"chevron.left").font(.system(size:17,weight:.semibold))
                            .frame(width:40,height:40).surface(radius:15)
                    }.buttonStyle(.plain)
                }
                Text("交易流水 · \(store.data.entries.count) 条").font(.system(size:21,weight:.bold))
            }.frame(minHeight:45)
            HStack(spacing:0) {
                ForEach(["全部","买入","卖出","出入金"],id:\.self) { item in
                    Button { withAnimation(.easeInOut(duration:0.16)) { filter=item } } label: {
                        Text(item).font(.system(size:12.2,weight:filter==item ? .bold : .regular))
                            .foregroundStyle(filter==item ? Ink.text : Ink.muted)
                            .frame(maxWidth:.infinity,minHeight:36)
                            .background(filter==item ? Ink.primaryTile : .clear,in:RoundedRectangle(cornerRadius:10))
                    }.buttonStyle(.plain)
                }
            }.padding(4).background(Ink.pill,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:1))
            if entries.isEmpty {
                Text(store.data.entries.isEmpty ? "暂无流水记录" : "该分类下暂无流水")
                    .font(.callout).foregroundStyle(Ink.muted).padding(24).frame(maxWidth:.infinity)
            } else {
                DataGroup {
                    ForEach(entries) { e in
                        Button { if let manageEntry { manageEntry(e) } else { pending=e } } label: {
                            HStack(spacing:10) {
                                if !e.symbol.isEmpty { StockBadge(symbol:e.symbol,size:34) }
                                else {
                                    Text(e.kind.title).font(.caption.weight(.bold)).foregroundStyle(e.voided ? Ink.muted : e.kind == .deposit ? Ink.up : Ink.down)
                                        .frame(width:34,height:34).background((e.voided ? Ink.muted : e.kind == .deposit ? Ink.up : Ink.down).opacity(0.17),in:RoundedRectangle(cornerRadius:10))
                                }
                                VStack(alignment:.leading,spacing:4) {
                                    HStack(spacing:5) {
                                        Text(e.symbol.isEmpty ? e.kind.title : e.symbol+(e.name.isEmpty || e.name==e.symbol ? "" : "  "+e.name))
                                            .font(.system(size:14,weight:.bold)).lineLimit(1)
                                        if !e.symbol.isEmpty {
                                            Text(e.kind.title).font(.system(size:10,weight:.bold))
                                                .foregroundStyle(e.voided ? Ink.muted : e.kind == .buy ? Ink.up : Ink.down)
                                                .padding(.horizontal,5).padding(.vertical,3).background(Ink.pill,in:RoundedRectangle(cornerRadius:6))
                                        }
                                        if e.voided { Text("已作废").font(.caption2).foregroundStyle(Ink.muted) }
                                    }
                                    Text(LedgerPresentation.timestamp(e.date)+(e.note.isEmpty ? "" : " · "+e.note))
                                        .font(.system(size:11)).foregroundStyle(Ink.muted).lineLimit(1)
                                }
                                Spacer(minLength:4)
                                VStack(alignment:.trailing,spacing:4) {
                                    Text((e.kind == .deposit ? "+" : e.kind == .withdrawal ? "−" : "")+e.currency.rawValue+" "+EntryInput.displayTotal(e.amount)).font(.system(size:14,weight:.bold)).monospacedDigit()
                                    if e.kind.isTrade {
                                        Text(EntryInput.displayTotal(e.shares)+" 股 · "+EntryInput.displayTotal(e.price)).font(.system(size:11)).foregroundStyle(Ink.muted)
                                    }
                                }
                            }.foregroundStyle(Ink.text).padding(.horizontal,14).padding(.vertical,11)
                                .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).opacity(e.voided ? 0.52 : 1)
                        }.buttonStyle(.plain)
                        Divider().padding(.horizontal,14)
                    }
                }
            }
            Button { if let presentEntry { presentEntry(nil) } else { creating=true } } label: {
                Label("新增流水",systemImage:"plus").font(.system(size:15,weight:.semibold))
                    .frame(maxWidth:.infinity,minHeight:44).background(Ink.primaryTile,in:RoundedRectangle(cornerRadius:14))
            }.buttonStyle(.plain)
        }
        .padding(back == nil ? 22 : 0)
        .frame(width:back == nil ? 480 : nil,alignment:.leading)
        .frame(minHeight:back == nil ? 480 : nil,alignment:.topLeading)
        .confirmationDialog("管理流水",isPresented:Binding(get:{pending != nil},set:{if !$0 { pending=nil }}),presenting:pending) { e in
            Button("编辑流水") {
                pending=nil
                if let presentEntry { presentEntry(e) } else { editing=e }
            }
            Button(e.voided ? "恢复流水" : "作废流水") {
                operation=e
                pending=nil
            }
            Button("取消",role:.cancel) { pending=nil }
        } message:{ e in Text(e.voided ? "恢复后将重新计入账本。" : "作废后不再计入账本。后续卖出持仓不足时操作会被拒绝。") }
        .confirmationDialog(operation?.voided == true ? "恢复这条流水？" : "作废这条流水？",
                            isPresented:Binding(get:{operation != nil},set:{if !$0 { operation=nil }}),presenting:operation) { e in
            Button("确认",role:e.voided ? nil : .destructive) {
                do { try store.setVoided(e.id,!e.voided) } catch { store.error=error.localizedDescription }
                operation=nil
            }
            Button("取消",role:.cancel) { operation=nil }
        } message:{ e in Text(e.voided ? "恢复后将重新计入账本。" : "作废后不再计入账本。后续卖出持仓不足时操作会被拒绝。") }
        .sheet(item:$editing) { EntryStandalone(existing:$0).environmentObject(store) }
        .sheet(isPresented:$creating) { EntryStandalone().environmentObject(store) }
    }
}

enum LedgerPresentation {
    static func timestamp(_ date:Date) -> String {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="MM-dd HH:mm"
        return formatter.string(from:date)
    }
}
struct LedgerActionPanel:View {
    let entry:Entry
    let confirming:Bool
    let edit:()->Void
    let proceed:()->Void
    let confirm:()->Void
    let cancel:()->Void
    private var operation:String { entry.voided ? "恢复流水" : "作废流水" }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4)
                .frame(maxWidth:.infinity)
            Text(confirming ? operation : "管理流水").font(.system(size:20,weight:.bold))
                .padding(.vertical,3)
            if confirming {
                Text(entry.voided ? "恢复后重新计入账本。如果导致后续余额或持仓不足，操作将被拒绝。"
                                  : "作废后不再计入账本。如果导致后续余额或持仓不足，操作将被拒绝。")
                    .font(.system(size:14)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal:false,vertical:true)
                HStack(spacing:10) {
                    action("取消",primary:false,run:cancel)
                    action(operation,primary:true,run:confirm)
                }.padding(.top,6)
            } else {
                action("编辑流水",primary:false,leading:true,run:edit)
                action(operation,primary:false,leading:true,run:proceed)
                action("取消",primary:false,run:cancel).padding(.top,4)
            }
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
            .frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(Ink.text)
    }
    private func action(_ title:String,primary:Bool,leading:Bool=false,run:@escaping ()->Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15,weight:leading ? .regular : .bold))
                .foregroundStyle(primary ? Color(white:0.12) : Ink.text)
                .frame(maxWidth:.infinity,minHeight:50*0.9375,alignment:leading ? .leading : .center)
                .padding(.horizontal,leading ? 14 : 0)
                .background(primary ? Color(white:0.92) : Ink.pill,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:primary ? 0 : 0.8))
        }.buttonStyle(.plain)
    }
}
