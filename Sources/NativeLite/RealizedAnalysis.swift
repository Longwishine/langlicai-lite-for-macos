import SwiftUI

struct RealizedGroup:Identifiable {
    let symbol:String
    let name:String
    let currency:Currency
    let sales:[Sale]
    var id:String { currency.rawValue+":"+symbol }
    var pnl:Decimal { sales.reduce(0) {$0+$1.pnl} }
    var shares:Decimal { sales.reduce(0) {$0+$1.shares} }
}
enum RealizedAnalysis {
    static func groups(_ sales:[Sale],fx:FX?,currency:Currency) -> [RealizedGroup] {
        let grouped=Dictionary(grouping:sales,by:{$0.currency.rawValue+":"+$0.symbol})
        let values=grouped.values.compactMap { items -> RealizedGroup? in
            guard let first=items.first else { return nil }
            let name=items.map(\.name).first {!$0.isEmpty && $0 != first.symbol}
                ?? SecuritySearch.aliases[first.symbol]?.first ?? first.symbol
            return RealizedGroup(symbol:first.symbol,name:name,currency:first.currency,sales:items)
        }
        func converted(_ g:RealizedGroup) -> Decimal? {
            g.currency==currency ? g.pnl : fx?.convert(g.pnl,from:g.currency,to:currency)
        }
        let complete=values.allSatisfy {converted($0) != nil}
        return values.sorted {
            if complete, let a=converted($0), let b=converted($1), a != b { return a>b }
            if !complete && $0.currency != $1.currency { return $0.currency.rawValue<$1.currency.rawValue }
            if $0.pnl != $1.pnl { return $0.pnl>$1.pnl }
            return $0.symbol<$1.symbol
        }
    }
    static func sorted(_ sales:[Sale],fx:FX?,currency:Currency) -> [Sale] {
        func converted(_ s:Sale) -> Decimal? { s.currency==currency ? s.pnl : fx?.convert(s.pnl,from:s.currency,to:currency) }
        let complete=sales.allSatisfy {converted($0) != nil}
        return sales.sorted {
            if complete, let a=converted($0), let b=converted($1), a != b { return a>b }
            if !complete && $0.currency != $1.currency { return $0.currency.rawValue<$1.currency.rawValue }
            if $0.pnl != $1.pnl { return $0.pnl>$1.pnl }
            return $0.date>$1.date
        }
    }
}

struct RealizedCard:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @Binding var group:String
    let openDetail:(Bool)->Void
    @AppStorage("shareAmounts") private var shareAmounts=false
    private var sales:[Sale] { Array(store.state.sales.reversed()) }
    private var groups:[RealizedGroup] { RealizedAnalysis.groups(sales,fx:store.data.fx,currency:store.currency) }
    private func convert(_ value:Decimal,_ currency:Currency) -> Decimal? {
        currency==store.currency ? value : store.data.fx?.convert(value,from:currency,to:store.currency)
    }
    var body:some View {
        let values:[(Decimal,Currency)] = group=="按标的" ? groups.map {($0.pnl,$0.currency)} : sales.map {($0.pnl,$0.currency)}
        let converted=values.compactMap {convert($0.0,$0.1)}
        let complete=converted.count==values.count
        let wins=values.filter {$0.0>0}.count, losses=values.filter {$0.0<0}.count
        let gain=converted.filter {$0>0}.reduce(Decimal.zero,+), loss=converted.filter {$0<0}.reduce(Decimal.zero,+)
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("已实现收益").font(NativeTypography.heading(14.5)).offset(y:-1)
                Spacer()
                if !sales.isEmpty {
                    RealizedGroupPicker(selection:$group) { openDetail(group=="按标的") }
                    if complete {
                        CopyImageButton {
                            RealizedArtwork(title:"已实现收益",currency:store.currency,net:gain+loss,gain:gain,loss:loss,
                                            wins:wins,losses:losses,showAmounts:shareAmounts,dark:scheme == .dark,
                                            top:groups.prefix(4).map { RealizedShareRow(symbol:$0.symbol,pnl:$0.pnl,currency:$0.currency) })
                        }
                    }
                } else { Text("暂无卖出").font(.caption).foregroundStyle(Ink.muted) }
            }.frame(minHeight:32)
            if !sales.isEmpty {
                Button { openDetail(group=="按标的") } label: {
                    VStack(alignment:.leading,spacing:10) {
                        HStack {
                            Text("累计净盈亏 · "+store.currency.rawValue).foregroundStyle(Ink.muted)
                            if wins+losses>0 {
                                Text("胜率 \((wins*100+(wins+losses)/2)/(wins+losses))%")
                                    .foregroundStyle(wins>=losses ? Ink.up : Ink.muted)
                                    .padding(.horizontal,7).padding(.vertical,2)
                                    .background(wins>=losses ? Ink.up.opacity(0.15) : Ink.pill,in:Capsule())
                            }
                        }.font(.system(size:11.5))
                        HStack {
                            Text(complete ? money(gain+loss,store.currency,signed:true) : "—")
                                .font(.custom("HelveticaNeue-Bold",size:25.75)).foregroundStyle(complete ? Ink.movement(gain+loss) : Ink.muted)
                            Spacer()
                            Text("\(values.count) \(group=="按标的" ? "只" : "笔")明细 ›")
                                .font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)
                                .padding(8).background(Ink.pill,in:Capsule())
                        }.padding(.top,4)
                        if complete && gain-loss>0 {
                            GeometryReader { geo in
                                let ratio=NSDecimalNumber(decimal:gain/(gain-loss)).doubleValue
                                HStack(spacing:2) {
                                    Capsule().fill(Ink.up).frame(width:max(0,(geo.size.width-2)*ratio))
                                    Capsule().fill(Ink.down)
                                }
                            }.frame(height:5).padding(2).padding(.top,21)
                        }
                        HStack(spacing:10) {
                            metric("盈利 · \(wins)\(group=="按标的" ? "只" : "笔")",gain,Ink.up,complete)
                            metric("亏损 · \(losses)\(group=="按标的" ? "只" : "笔")",loss,Ink.down,complete)
                        }
                        if !complete { Text("汇率待更新").font(.caption).foregroundStyle(Ink.muted) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal,15).padding(.top,13.125).padding(.bottom,15)
            .frame(maxWidth:.infinity,alignment:.leading).surface(radius:21)
    }
    private func metric(_ title:String,_ value:Decimal,_ color:Color,_ complete:Bool) -> some View {
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:6) {
                Circle().fill(color).frame(width:6,height:6)
                Text(title).font(.system(size:11.5)).foregroundStyle(Ink.muted)
            }
            Text(complete ? money(value,store.currency,signed:true) : "—")
                .font(.custom("HelveticaNeue-Bold",size:15)).foregroundStyle(color)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,11.25).padding(.top,10).padding(.bottom,20)
            .background(Ink.pill,in:RoundedRectangle(cornerRadius:13))
            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.stroke,lineWidth:1))
    }
}

private struct RealizedGroupPicker:View {
    @Binding var selection:String
    let showDetails:()->Void
    var body:some View {
        HStack(spacing:0) {
            ForEach(["按标的","逐笔"],id:\.self) { item in
                let active=selection==item
                Button {
                    if active { showDetails() }
                    else { withAnimation(.easeInOut(duration:0.18)) { selection=item } }
                } label: {
                    Text(item).font(.system(size:10.8,weight:active ? .bold : .regular))
                        .foregroundStyle(active ? Ink.text : Ink.muted)
                        .frame(width:50.6,height:26.25)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius:8).fill(LinearGradient(
                                    colors:[Ink.adaptive(0x686a6d,0xffffff),Ink.adaptive(0x505153,0xe0e4e9)],
                                    startPoint:.topLeading,endPoint:.bottomTrailing))
                                    .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Ink.adaptive(0x77797d,0xd3d8df),lineWidth:0.75))
                            }
                        }
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(1.875).background(Ink.pill,in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Ink.stroke,lineWidth:0.75))
    }
}

struct RealizedDetail:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shareAmounts") private var shareAmounts=false
    let bySymbol:Bool
    let maxHeight:CGFloat
    let close:()->Void
    @State private var selectedGroup:RealizedGroup?
    @State private var selectedSale:Sale?
    @State private var showSales:Bool
    @State private var shareMessage:String?
    init(bySymbol:Bool,maxHeight:CGFloat,close:@escaping ()->Void) {
        self.bySymbol=bySymbol; self.maxHeight=maxHeight; self.close=close
        _showSales=State(initialValue:!bySymbol)
    }
    private var sales:[Sale] { Array(store.state.sales.reversed()) }
    private var groups:[RealizedGroup] { RealizedAnalysis.groups(sales,fx:store.data.fx,currency:store.currency) }
    private var visibleSales:[Sale] { RealizedAnalysis.sorted(selectedGroup?.sales ?? sales,fx:store.data.fx,currency:store.currency) }
    private var caption:String {
        if let g=selectedGroup {
            return [
                "卖出金额  "+money(g.sales.reduce(0) {$0+$1.proceeds},g.currency),
                "对应买入成本  "+money(g.sales.reduce(0) {$0+$1.releasedCost},g.currency),
                "已实现盈亏  "+money(g.pnl,g.currency,signed:true)
            ].joined(separator:"\n")
        }
        let currencies=Set(sales.map(\.currency))
        return currencies.count<=1 ? "成交原币 · 盈亏从高到低" :
            store.data.fx == nil ? "成交原币 · 汇率待更新" : "显示成交原币 · 按 "+store.currency.rawValue+" 盈亏降序"
    }
    private var title:String {
        if let sale=selectedSale { return saleName(sale) }
        if let group=selectedGroup { return group.name+" · "+group.symbol }
        return showSales ? "卖出明细" : "按标的汇总"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Capsule().fill(Ink.muted.opacity(0.55)).frame(width:36,height:4)
                .frame(maxWidth:.infinity).padding(.bottom,15)
            Text(title).font(NativeTypography.heading(18.75)).padding(.bottom,11.25)
            if let sale=selectedSale {
                settlement(sale)
            } else {
                Text(caption).font(.system(size:13.1)).foregroundStyle(Ink.muted)
                    .fixedSize(horizontal:false,vertical:true).padding(.bottom,10)
                let count=showSales ? visibleSales.count : groups.count
                ScrollView {
                    VStack(spacing:7.5) {
                        if showSales {
                            ForEach(visibleSales) { sale in
                                Button { selectedSale=sale } label: {
                                    row(name:saleName(sale),subtitle:sale.symbol+" · "+stamp(sale.date),
                                        detail:decimalText(sale.shares)+" 股  ·  "+quoteMoney(sale.price,sale.currency)+"  ›",
                                        pnl:sale.pnl,currency:sale.currency,cost:sale.releasedCost)
                                }.buttonStyle(.plain)
                            }
                        } else {
                            ForEach(groups) { group in
                                Button { selectedGroup=group; showSales=true } label: {
                                    row(name:group.name,subtitle:"\(group.symbol) · \(group.currency.rawValue) · \(group.sales.count) 笔",
                                        detail:decimalText(group.shares)+" 股  ›",pnl:group.pnl,currency:group.currency,
                                        cost:group.sales.reduce(0) {$0+$1.releasedCost})
                                }.buttonStyle(.plain)
                            }
                        }
                    }
            }.scrollIndicators(.hidden)
                    .frame(height:min(maxHeight,max(0,CGFloat(count)*95-7.5)))
                    .padding(.bottom,7.5)
            }
            HStack(spacing:9.375) {
                action("关闭",primary:false,action:close)
                if selectedSale != nil {
                    action("返回明细",primary:true) { selectedSale=nil }
                } else if selectedGroup != nil {
                    action("按标的汇总",primary:true) { selectedGroup=nil; showSales=false }
                } else if showSales {
                    action("按标的汇总",primary:true) { showSales=false }
                } else {
                    action("逐笔查看",primary:true) { showSales=true }
                }
            }.padding(.top,11.25)
        }.padding(.horizontal,18.75).padding(.top,11.25).padding(.bottom,16.875)
    }
    private func saleName(_ sale:Sale) -> String {
        sale.name.isEmpty || sale.name==sale.symbol ? SecuritySearch.aliases[sale.symbol]?.first ?? sale.symbol : sale.name
    }
    private func stamp(_ date:Date) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="yyyy-MM-dd HH:mm"
        return f.string(from:date)
    }
    private func row(name:String,subtitle:String,detail:String,pnl:Decimal,currency:Currency,cost:Decimal) -> some View {
        VStack(alignment:.leading,spacing:9.375) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:2.8) {
                    Text(name).font(NativeTypography.heading(14.1)).foregroundStyle(Ink.text)
                    Text(subtitle).font(.system(size:10.3)).foregroundStyle(Ink.muted)
                }
                Spacer(minLength:4)
                VStack(alignment:.trailing,spacing:2.8) {
                    Text(money(pnl,currency,signed:true)).font(.system(size:15.9,weight:.bold))
                    Text(percent(pnl,cost)).font(.system(size:10.3))
                }.foregroundStyle(Ink.movement(pnl))
            }
            Text(detail).font(.system(size:11.25)).foregroundStyle(Ink.muted)
        }.padding(.horizontal,13.125).padding(.vertical,12.2)
            .frame(maxWidth:.infinity,minHeight:87.5,alignment:.leading)
            .background(Ink.overviewTile,in:RoundedRectangle(cornerRadius:13.125))
            .contentShape(Rectangle())
    }
    private func action(_ title:String,primary:Bool,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(title).font(.system(size:14.1,weight:.bold))
                .foregroundStyle(primary ? Ink.background : Ink.text)
                .frame(maxWidth:.infinity,minHeight:46.875)
                .background(primary ? Ink.text : Ink.pill,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:0.75))
        }.buttonStyle(.plain)
    }
    private func settlement(_ sale:Sale) -> some View {
        VStack(alignment:.leading,spacing:7) {
            Text(sale.symbol+" · "+stamp(sale.date)).font(.system(size:11.25)).foregroundStyle(Ink.muted)
            VStack(alignment:.leading,spacing:4) {
                Text("已实现盈亏").font(.system(size:11.25)).foregroundStyle(Ink.muted)
                Text(money(sale.pnl,sale.currency,signed:true)).font(.system(size:22.5,weight:.bold))
                    .foregroundStyle(Ink.movement(sale.pnl))
                Text(percent(sale.pnl,sale.releasedCost)).font(.system(size:12.2)).foregroundStyle(Ink.movement(sale.pnl))
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                .background(Ink.overviewTile,in:RoundedRectangle(cornerRadius:13))
            line("卖出数量",decimalText(sale.shares)+" 股")
            line("买入均价",quoteMoney(sale.averageCost,sale.currency))
            line("卖出价",quoteMoney(sale.price,sale.currency))
            line("每股差价",money(sale.price-sale.averageCost,sale.currency,signed:true))
            line("卖出金额",money(sale.proceeds,sale.currency))
            line("对应买入成本",money(sale.releasedCost,sale.currency))
            if sale.releasedCost>0 {
                Button {
                    let copied=copyArtwork(RealizedArtwork(title:saleName(sale)+" · "+sale.symbol,currency:sale.currency,net:sale.pnl,
                        gain:sale.averageCost,loss:sale.price,wins:0,losses:0,showAmounts:shareAmounts,
                        dark:scheme == .dark,settlement:sale))
                    shareMessage=copied ? "已复制 · ⌘V" : "复制失败"
                } label: {
                    Text("分享交割单").font(.system(size:12.7,weight:.bold))
                        .frame(maxWidth:.infinity,minHeight:39.4).controlSurface(radius:12,pill:true)
                }.buttonStyle(.plain)
                .popover(isPresented:Binding(get:{shareMessage != nil},set:{if !$0 { shareMessage=nil }})) {
                    Text(shareMessage ?? "").padding(10)
                }
            }
        }.font(.system(size:12.2)).padding(.bottom,2)
    }
    private func line(_ title:String,_ value:String) -> some View {
        HStack { Text(title).foregroundStyle(Ink.muted); Spacer(); Text(value).fontWeight(.semibold) }
    }
}

struct RealizedShareRow {
    let symbol:String
    let pnl:Decimal
    let currency:Currency
}
struct RealizedArtwork:View {
    let title:String
    let currency:Currency
    let net:Decimal
    let gain:Decimal
    let loss:Decimal
    let wins:Int
    let losses:Int
    let showAmounts:Bool
    let dark:Bool
    var top:[RealizedShareRow]=[]
    var settlement:Sale?=nil
    private var fg:Color { dark ? Color(white:0.94) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.58) }
    private var card:Color { fg.opacity(dark ? 0.07 : 0.045) }
    private var line:some View { Rectangle().fill(fg.opacity(0.16)).frame(height:1) }
    private var rate:String {
        guard let sale=settlement else { return "" }
        return (sale.pnl>=0 ? "+" : "")+percent(sale.pnl,sale.releasedCost)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(stamp).font(.system(size:13,weight:.medium)).foregroundStyle(muted)
            }
            line
            if let sale=settlement {
                Text(sale.symbol).font(.system(size:45,weight:.bold))
                Text(title).font(.system(size:17)).foregroundStyle(muted)
                Spacer()
                Text("已实现收益率").font(.system(size:16,weight:.semibold)).foregroundStyle(muted)
                Text(rate).font(.system(size:62,weight:.bold)).foregroundStyle(net>=0 ? Ink.up : Ink.down)
                line
                HStack {
                    Text("已实现盈亏").foregroundStyle(muted)
                    Spacer()
                    Text(showAmounts ? money(net,currency,signed:true) : "••••").font(.system(size:24,weight:.bold))
                }
                line
                HStack {
                    priceColumn("买入均价",sale.averageCost)
                    Spacer()
                    priceColumn("卖出价",sale.price)
                }
            } else {
                Text("累计已实现收益").font(.system(size:29,weight:.bold))
                Text("按卖出流水结转统计").font(.system(size:14)).foregroundStyle(muted)
                VStack(alignment:.leading,spacing:12) {
                    Text("累计净盈亏").font(.system(size:14)).foregroundStyle(muted)
                    Text(showAmounts ? money(net,currency,signed:true) : (net>0 ? "盈利" : net<0 ? "亏损" : "持平"))
                        .font(.system(size:38,weight:.bold)).foregroundStyle(net>=0 ? Ink.up : Ink.down)
                    Text("胜率 "+percent(Decimal(wins),Decimal(wins+losses))+"  (\(wins) 盈 / \(losses) 亏)")
                        .font(.system(size:14)).foregroundStyle(muted)
                }.padding(20).frame(maxWidth:.infinity,alignment:.leading).background(card,in:RoundedRectangle(cornerRadius:18))
                HStack(spacing:12) {
                    tile("盈利总计 · \(wins) 笔",gain,Ink.up)
                    tile("亏损总计 · \(losses) 笔",loss,Ink.down)
                }
                if !top.isEmpty {
                    Text("主要已结转标的").font(.system(size:15,weight:.semibold)).foregroundStyle(muted)
                    ForEach(Array(top.prefix(4).enumerated()),id:\.offset) { _,row in
                        HStack {
                            StockBadge(symbol:row.symbol,size:38)
                            Text(row.symbol).font(.system(size:18,weight:.bold))
                            Spacer()
                            Text(showAmounts ? money(row.pnl,row.currency,signed:true) : (row.pnl>0 ? "盈利" : row.pnl<0 ? "亏损" : "持平"))
                                .font(.system(size:19,weight:.semibold)).foregroundStyle(Ink.movement(row.pnl))
                        }.padding(12).background(card,in:RoundedRectangle(cornerRadius:14))
                    }
                }
                Spacer(minLength:0)
            }
            line
            HStack {
                Text("浪理财 · 个人投资组合看板")
                Spacer()
                Text("按卖出流水结转计算")
            }.font(.system(size:11)).foregroundStyle(muted)
        }.padding(36).frame(width:540,height:960,alignment:.leading).foregroundStyle(fg)
            .background(LinearGradient(colors:dark ? [Color(red:0.10,green:0.13,blue:0.17),Color(white:0.06)] :
                [Color(white:1),Color(red:0.91,green:0.94,blue:0.97)],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
    private func priceColumn(_ title:String,_ amount:Decimal) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:14)).foregroundStyle(muted)
            Text(money(amount,currency)).font(.system(size:22,weight:.bold))
        }
    }
    private func tile(_ title:String,_ value:Decimal,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.system(size:13)).foregroundStyle(muted)
            Text(showAmounts ? money(value,currency,signed:true) : (value==0 ? "—" : "••••"))
                .font(.system(size:21,weight:.bold)).foregroundStyle(color)
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(card,in:RoundedRectangle(cornerRadius:15))
    }
}
