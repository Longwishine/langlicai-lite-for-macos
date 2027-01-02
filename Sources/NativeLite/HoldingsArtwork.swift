import SwiftUI

struct HoldingShareRow:Identifiable {
    let position:Position
    let quote:Quote?
    let value:Decimal?
    let cost:Decimal?
    var referencePrice:Decimal? = nil
    var id:String { position.id }
    var name:String { SecuritySearch.resolvedName(position.symbol,position:position.name,quote:quote?.name) }
    var rate:Decimal? {
        guard let value, let cost, cost>0 else { return nil }
        return (value-cost)/cost*100
    }
    var nativeRate:Decimal? {
        guard let referencePrice, referencePrice>0, let quote, quote.price>0 else { return nil }
        return (quote.price-referencePrice)/referencePrice*100
    }
    var weight:Decimal? {
        guard rate != nil, let value, value>0 else { return nil }
        return value
    }
}
enum HoldingShareLayout {
    /// Coordinates in the 484-point ledger panel, matching the Android
    /// 1080-pixel artwork at half scale.
    struct SingleRow:Equatable {
        let nameWidth:CGFloat
        let weightX:CGFloat
        let barWidth:CGFloat
        let amountRight:CGFloat?
        let pillCenter:CGFloat=422
        let pillWidth:CGFloat=88
    }
    static func singleRow(amounts:Bool) -> SingleRow {
        SingleRow(nameWidth:amounts ? 160 : 195,weightX:amounts ? 227 : 267,
                  barWidth:amounts ? 57.5 : 75,amountRight:amounts ? 369 : nil)
    }
    // All holdings are rendered. Export resolution is bounded by the bitmap budget.
    static func visibleCount(_ count:Int) -> Int { max(0,count) }
    static func height(count:Int,hasStage:Bool,hasAmount:Bool) -> CGFloat {
        let n=max(0,count)
        let ledger:CGFloat = n<=6 ? CGFloat(n)*58+12 :
            CGFloat((n+1)/2)*48+CGFloat(max(0,(n+1)/2-1))*8+24
        return 191+(hasAmount ? 25 : 0)+(hasStage ? 210 : 8)+37+ledger+75+12
    }
    static func scale(height:CGFloat) -> CGFloat {
        guard height.isFinite, height>0 else { return 1 }
        return min(2,sqrt(16_000_000/(540*height)),16000/height)
    }
}
enum HoldingShareAnalysis {
    static func rows(_ positions:[Position],quotes:[String:Quote],fx:FX?,currency:Currency = .usd,
                     intraday:Bool=false) -> [HoldingShareRow] {
        func converted(_ value:Decimal,_ from:Currency) -> Decimal? {
            if from == currency || value == 0 { return value }
            return fx?.safeConvert(value,from:from,to:currency)
        }
        return positions.map { p in
            let q=quotes[p.symbol]
            let reference=intraday ? q?.previousClose.flatMap {$0>0 ? $0 : nil}
                : (p.shares>0 && p.cost>0 ? p.cost/p.shares : nil)
            let basis:Decimal? = intraday ? reference.map {p.shares*$0} : (p.cost>0 ? p.cost : nil)
            return HoldingShareRow(position:p,quote:q,value:q.flatMap {converted(p.shares*$0.price,p.currency)},
                                   cost:basis.flatMap {converted($0,p.currency)},referencePrice:reference)
        }.sorted {
            if $0.value == nil && $1.value != nil { return false }
            if $0.value != nil && $1.value == nil { return true }
            if $0.value == $1.value { return $0.position.symbol<$1.position.symbol }
            return ($0.value ?? 0) > ($1.value ?? 0)
        }
    }
    static func summary(_ rows:[HoldingShareRow]) -> (rate:Decimal?,pnl:Decimal?,missing:Int) {
        let valid=rows.filter {$0.value != nil && $0.cost != nil && ($0.cost ?? 0)>0}
        let cost=valid.reduce(Decimal.zero) {$0+($1.cost ?? 0)}
        let value=valid.reduce(Decimal.zero) {$0+($1.value ?? 0)}
        return (cost>0 ? (value-cost)/cost*100 : nil,cost>0 ? value-cost : nil,rows.count-valid.count)
    }
}
struct HoldingsSharePanel:View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("shareAmounts") private var showAmounts=false
    let positions:[Position]
    let quotes:[String:Quote]
    let fx:FX?
    let currency:Currency
    var sample=false
    var heldDays:Int?=nil
    var sessionLabel:String?=nil
    let close:()->Void
    let completed:(String)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text("选择分享收益口径").font(.system(size:20,weight:.bold))
            choice("总的未实现收益") { share(intraday:false) }
            choice("今日盘中未实现收益") { share(intraday:true) }
            Button("取消",action:close).buttonStyle(.plain).font(.system(size:15,weight:.bold))
                .frame(maxWidth:.infinity,minHeight:46).background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
    }
    private func choice(_ title:String,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(title).font(.system(size:15)).frame(maxWidth:.infinity,minHeight:48,alignment:.leading)
                .padding(.horizontal,14).background(Ink.pill,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
        }.buttonStyle(.plain)
    }
    private func share(intraday:Bool) {
        if positions.count == 1,
           let row=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:fx,currency:currency,intraday:intraday).first,
           let rate=row.nativeRate {
            let rateText=(rate>=0 ? "+" : "−")+String(format:"%.2f%%",NSDecimalNumber(decimal:absDecimal(rate)).doubleValue)
            let amount:Decimal? = showAmounts ? row.value.flatMap { value in row.cost.map { value-$0 } } : nil
            let displayAmount=amount.map {money($0,currency,signed:true)}
            let artwork=ReturnArtwork(title:row.name,rate:rateText,symbol:row.position.symbol,
                amount:displayAmount,cost:row.referencePrice.map {quoteMoney($0,row.position.currency)},
                price:row.quote.map {quoteMoney($0.price,row.position.currency)},
                rateTitle:heldDays.map {"已持仓 \($0) 天"} ?? "",amountLabel:"未实现盈亏",dark:scheme == .dark,sample:sample,
                footerLabel:"MyHoldings Watchlist",sessionLabel:sessionLabel)
            let copied=copyArtwork(artwork)
            close()
            completed(copied ? "已复制 · ⌘V" : "复制失败")
            return
        }
        let artwork=HoldingsArtwork(positions:positions,quotes:quotes,fx:fx,currency:currency,
                                    showAmounts:showAmounts,dark:scheme == .dark,sample:sample,intraday:intraday)
        let copied=copyArtwork(artwork,scale:artwork.exportScale)
        close()
        completed(copied ? "已复制 · ⌘V" : "复制失败")
    }
}
struct HoldingsArtwork:View {
    let positions:[Position]
    let quotes:[String:Quote]
    let fx:FX?
    let currency:Currency
    let showAmounts:Bool
    let dark:Bool
    var sample=false
    var intraday=false
    private let rows:[HoldingShareRow]
    private let summary:(rate:Decimal?,pnl:Decimal?,missing:Int)
    private let ranked:[HoldingShareRow]
    private let totalWeight:Decimal
    init(positions:[Position],quotes:[String:Quote],fx:FX?,currency:Currency,showAmounts:Bool,dark:Bool,
         sample:Bool=false,intraday:Bool=false) {
        self.positions=positions; self.quotes=quotes; self.fx=fx; self.currency=currency
        self.showAmounts=showAmounts; self.dark=dark; self.sample=sample; self.intraday=intraday
        let rows=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:fx,currency:currency,intraday:intraday)
        self.rows=rows
        self.summary=HoldingShareAnalysis.summary(rows)
        let ranked=rows.filter {$0.weight != nil}
        self.ranked=ranked
        self.totalWeight=ranked.reduce(0) {$0+($1.weight ?? 0)}
    }
    private var shownCount:Int { HoldingShareLayout.visibleCount(rows.count) }
    var exportScale:CGFloat {
        let h=HoldingShareLayout.height(count:shownCount,hasStage:!ranked.isEmpty,
                                        hasAmount:pnl != nil)
        return HoldingShareLayout.scale(height:h)
    }
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.58) }
    private var paper:Color { dark ? Color(white:0.065) : Color(red:0.98,green:0.97,blue:0.95) }
    private var card:Color { fg.opacity(0.065) }
    private func rate(_ n:Decimal?) -> String {
        guard let n else { return "—" }
        return (n>=0 ? "+" : "−")+String(format:"%.2f%%",NSDecimalNumber(decimal:absDecimal(n)).doubleValue)
    }
    private func color(_ n:Decimal?) -> Color { n.map {$0<0 ? loss : gain} ?? muted }
    private func pillBackground(_ n:Decimal?) -> Color {
        guard let n else { return card }
        return n<0 ? (dark ? Color(red:69/255,green:40/255,blue:42/255) : Color(red:251/255,green:233/255,blue:232/255))
            : (dark ? Color(red:31/255,green:58/255,blue:46/255) : Color(red:230/255,green:244/255,blue:236/255))
    }
    private struct Slice:Identifiable {
        let id:String
        let weight:Decimal
        let loss:Bool?
    }
    private var slices:[Slice] {
        ranked.compactMap { row in row.weight.map {Slice(id:row.id,weight:$0,loss:(row.rate ?? 0)<0)} }
    }
    private func share(_ row:HoldingShareRow) -> String {
        guard totalWeight>0, let weight=row.weight else { return "—" }
        return String(format:"%.2f%%",NSDecimalNumber(decimal:weight/totalWeight*100).doubleValue)
    }
    private var pnl:String? {
        guard showAmounts, let n=summary.pnl else { return nil }
        return money(n,currency,signed:true)
    }
    var body:some View {
        VStack(spacing:0) {
            masthead
            if !ranked.isEmpty { orbit } else { Color.clear.frame(height:8) }
            ribbon
            ledger
            footer
        }
        .frame(width:540)
        .foregroundStyle(fg)
        .background {
            GeometryReader { geo in
                ShareCanvas.canvas { c in
                    ShareCanvas.background(c,height:geo.size.height*2,dark:dark)
                }
            }
        }
    }
    private var masthead:some View {
        ZStack(alignment:.topLeading) {
            HStack(spacing:7) {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(sample ? "示例预览" : stamp()).font(.system(size:12)).foregroundStyle(muted)
            }.frame(width:468,height:28).position(x:270,y:44)
            rule.frame(width:468).position(x:270,y:89)
            Text(intraday ? "今日盘中未实现收益率" : "持仓组合未实现收益率")
                .font(.system(size:14,weight:.bold)).frame(width:468,alignment:.leading).position(x:270,y:110)
            HoldingSharePercent(value:rate(summary.rate),size:64)
                .lineLimit(1).minimumScaleFactor(0.55).foregroundStyle(fg)
                .frame(width:310,height:72,alignment:.leading).position(x:188,y:153)
            HStack(spacing:6) {
                Circle().fill(gain).frame(width:6,height:6)
                Text("\(ranked.filter {($0.rate ?? 0)>0}.count) 盈")
                Circle().fill(loss).frame(width:6,height:6)
                Text("\(ranked.filter {($0.rate ?? 0)<0}.count) 亏")
                Text("\(rows.count) 只").foregroundStyle(muted)
            }.font(.system(size:11.5,weight:.semibold)).padding(.horizontal,8).frame(width:144,height:29)
                .background(card,in:Capsule()).position(x:432,y:160.5)
            if let pnl {
                Text(pnl).font(.system(size:20,weight:.medium)).foregroundStyle(color(summary.rate))
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .frame(width:300,alignment:.leading).position(x:187,y:200)
            }
        }.frame(width:540,height:pnl == nil ? 191 : 216)
    }
    private var gain:Color { dark ? Color(red:137/255,green:213/255,blue:180/255) : Color(red:18/255,green:137/255,blue:79/255) }
    private var loss:Color { dark ? Color(red:255/255,green:147/255,blue:138/255) : Color(red:204/255,green:59/255,blue:53/255) }
    private struct CoinPlace {
        let x:CGFloat, y:CGFloat, diameter:CGFloat
    }
    private var coinPlaces:([CoinPlace],CoinPlace?) {
        let top=Array(ranked.prefix(5))
        guard let first=top.first, (first.weight ?? 0)>0 else { return ([],nil) }
        let maxWeight=NSDecimalNumber(decimal:first.weight ?? 0).doubleValue
        let diameters=top.map { row -> CGFloat in
            let ratio=max(0,min(1,NSDecimalNumber(decimal:row.weight ?? 0).doubleValue/maxWeight))
            return CGFloat((124+126*pow(ratio,0.75))/2)
        }
        let radii=diameters.map {$0/2}
        var xs=Array(repeating:CGFloat(270),count:top.count)
        if top.count>1 { xs[1]=270-(radii[0]+radii[1])*0.88 }
        if top.count>2 { xs[2]=270+(radii[0]+radii[2])*0.88 }
        if top.count>3 { xs[3]=xs[1]-(radii[1]+radii[3])*0.88 }
        if top.count>4 { xs[4]=xs[2]+(radii[2]+radii[4])*0.88 }
        let overflow=ranked.count>5
        let overflowD=min(diameters.last ?? 68,68)
        let overflowX=(xs.max() ?? 270)+((radii.last ?? 34)+overflowD/2)*0.88
        var left=zip(xs,radii).map {$0-$1}.min() ?? 0
        var right=zip(xs,radii).map {$0+$1}.max() ?? 540
        if overflow { left=min(left,overflowX-overflowD/2); right=max(right,overflowX+overflowD/2) }
        let scale=min(1,484/max(1,right-left)), shift=270-(left+right)/2
        func x(_ n:CGFloat) -> CGFloat { 270+(n+shift-270)*scale }
        let ys:[CGFloat]=[98,92,91,82,81]
        let places=top.indices.map { CoinPlace(x:x(xs[$0]),y:ys[$0],diameter:diameters[$0]*scale) }
        return (places,overflow ? CoinPlace(x:x(overflowX),y:81,diameter:overflowD*scale) : nil)
    }
    private var orbit:some View {
        let (places,overflow)=coinPlaces
        let top=Array(ranked.prefix(5))
        return ZStack(alignment:.topLeading) {
            RadialGradient(colors:[Color(red:0.65,green:0.52,blue:0.34).opacity(0.16),.clear],
                           center:.center,startRadius:0,endRadius:230).scaleEffect(y:0.45)
            Ellipse().stroke(Color(red:0.73,green:0.61,blue:0.42).opacity(0.6),
                             style:StrokeStyle(lineWidth:1.2,dash:[5,4]))
                .frame(width:420,height:96).rotationEffect(.degrees(-4)).position(x:270,y:103)
            if let overflow {
                Text("+\(ranked.count-5)").font(.system(size:overflow.diameter*0.25,weight:.bold))
                    .frame(width:overflow.diameter,height:overflow.diameter)
                    .background(card,in:Circle())
                    .overlay(Circle().strokeBorder(Color.orange.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[3,3])))
                    .position(x:overflow.x,y:overflow.y)
            }
            ForEach([3,4,1,2,0].filter {$0<places.count},id:\.self) { i in
                let place=places[i], row=top[i], d=place.diameter
                ShareCoin(symbol:row.position.symbol,diameter:d,tilt:[-4,-9,8,-14,13][i],dark:dark)
                    .position(x:place.x,y:place.y)
                Text(rate(row.rate)).font(.system(size:i==0 ? 13 : 11.5,weight:.medium))
                    .foregroundStyle(i==0 ? (dark ? Color(white:0.08) : .white) : color(row.rate))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .frame(width:i==0 ? max(66,18+CGFloat(rate(row.rate).count)*8) : max(56,14+CGFloat(rate(row.rate).count)*7),
                           height:i==0 ? 22 : 20)
                    .background(i==0 ? color(row.rate) : pillBackground(row.rate),in:Capsule())
                    .position(x:place.x,y:place.y+d/2+d*18/532+20)
            }
        }.frame(width:540,height:210)
    }
    private var ribbon:some View {
        VStack(spacing:7) {
            HStack {
                Text("仓位分布").font(.system(size:12,weight:.bold))
                Spacer()
                Text(summary.missing>0 ? "\(summary.missing) 只等待行情" : "按持仓市值").font(.system(size:11))
            }.foregroundStyle(muted)
            ribbonBar.frame(height:7)
        }.frame(width:468,height:37)
    }
    private func sliceColor(_ slice:Slice,index:Int) -> Color {
        if slice.loss == nil { return muted }
        if slice.loss == true { return loss }
        let alphas:[Double]=[1,210.0/255,168.0/255,133.0/255,115.0/255]
        return gain.opacity(alphas[min(index,4)])
    }
    private var ribbonBar:some View {
        GeometryReader { geo in
            let segments=slices
            let reserved:CGFloat=summary.missing>0 ? geo.size.width*0.06 : 0
            let gaps=max(0,segments.count-1)+(reserved>0 ? 1 : 0)
            let width:CGFloat=max(0,geo.size.width-reserved-CGFloat(gaps)*3)
            if totalWeight>0 {
                HStack(spacing:3) {
                    ForEach(Array(segments.enumerated()),id:\.element.id) { index,slice in
                        let fraction=NSDecimalNumber(decimal:slice.weight/totalWeight).doubleValue
                        Capsule().fill(sliceColor(slice,index:index)).frame(width:max(2,width*CGFloat(fraction)))
                    }
                    if reserved>0 {
                        Capsule().strokeBorder(muted.opacity(0.6),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                            .frame(width:reserved)
                    }
                }
            } else {
                Capsule().strokeBorder(muted.opacity(0.4),style:StrokeStyle(lineWidth:1,dash:[4,3]))
            }
        }
    }
    private var ledger:some View {
        let shown=Array(rows.prefix(shownCount))
        return VStack(spacing:7) {
            if rows.count<=6 {
                VStack(spacing:0) {
                    ForEach(shown) { row in
                        singleCell(row)
                            .overlay(alignment:.bottomTrailing) {
                                if row.id != shown.last?.id {
                                    Rectangle().fill(fg.opacity(0.10)).frame(width:406,height:0.75)
                                        .padding(.trailing,18)
                                }
                            }
                    }
                }.frame(width:484).padding(.vertical,6).shareSurface(dark:dark)
            } else {
                VStack(spacing:8) {
                    ForEach(Array(stride(from:0,to:shown.count,by:2)),id:\.self) { i in
                        HStack(spacing:8) {
                            gridCell(shown[i])
                            if i+1<shown.count { gridCell(shown[i+1]) }
                            else { Color.clear.frame(maxWidth:.infinity) }
                        }
                    }
                }.padding(12).shareSurface(dark:dark)

            }
        }.frame(width:484)
    }
    private var hasLedgerAmounts:Bool { showAmounts && !rows.isEmpty }
    private var shareWhite:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var shareMuted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var shareFaint:UInt32 { dark ? 0x6b717c : 0xa39c90 }
    private func shareTint(_ value:Decimal?) -> UInt32 {
        guard let value else { return shareMuted }
        return value<0 ? (dark ? 0xff938a : 0xcc3b35) : (dark ? 0x89d5b4 : 0x12894f)
    }
    private func sharePill(_ c:CGContext,rect:CGRect,value:Decimal?,compact:Bool) {
        let fill:UInt32 = value == nil ? (dark ? 0x2c2f37 : 0xf3ede3)
            : value!<0 ? (dark ? 0x45282a : 0xfbe9e8) : (dark ? 0x1f3a2e : 0xe6f4ec)
        c.setFillColor(ShareCanvas.color(fill))
        c.addPath(CGPath(roundedRect:rect,cornerWidth:rect.height/2,cornerHeight:rect.height/2,transform:nil))
        c.fillPath()
        if let value {
            ShareCanvas.number(c,rate(value),rect.midX,rect.midY+(compact ? 8 : 10),
                               compact ? 22 : 27,shareTint(value),align:0.5,maxWidth:rect.width-16)
        } else {
            ShareCanvas.text(c,compact ? "等待" : "等待行情",rect.midX,rect.midY+(compact ? 7 : 9),
                             compact ? 20 : 22,dark ? 0xe7bc96 : 0x8a653e,bold:true,align:0.5,maxWidth:rect.width-16)
        }
    }
    private func singleCell(_ row:HoldingShareRow) -> some View {
        let layout=HoldingShareLayout.singleRow(amounts:hasLedgerAmounts)
        return ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.text(c,displayName(row),120,50,29,shareWhite,bold:true,maxWidth:layout.nameWidth*2)
                let cost=row.referencePrice.map {money($0,row.position.currency)} ?? "—"
                let price=row.quote.map {money($0.price,row.position.currency)} ?? "—"
                ShareCanvas.number(c,"成本 "+cost+"  ·  现价 "+price,120,90,21,shareFaint,maxWidth:layout.nameWidth*2)
                ShareCanvas.number(c,share(row),layout.weightX*2,52,24,shareWhite,maxWidth:layout.barWidth*2)
                let bar=CGRect(x:layout.weightX*2,y:70,width:layout.barWidth*2,height:8)
                c.setFillColor(ShareCanvas.color(dark ? 0x2e323a : 0xefe9df))
                c.addPath(CGPath(roundedRect:bar,cornerWidth:4,cornerHeight:4,transform:nil)); c.fillPath()
                let maxWeight=ranked.first?.weight ?? 0
                if let weight=row.weight, weight>0, maxWeight>0 {
                    let ratio=NSDecimalNumber(decimal:weight/maxWeight).doubleValue
                    let fill=CGRect(x:bar.minX,y:bar.minY,width:min(bar.width,max(6,bar.width*CGFloat(ratio))),height:bar.height)
                    c.setFillColor(ShareCanvas.color(shareWhite,dark ? 190/255.0 : 210/255.0))
                    c.addPath(CGPath(roundedRect:fill,cornerWidth:4,cornerHeight:4,transform:nil)); c.fillPath()
                }
                if hasLedgerAmounts {
                    let amount=rowAmount(row)
                    ShareCanvas.number(c,amount.map {money($0,currency,signed:true)} ?? "—",738,67,25,
                                       shareTint(row.rate),align:1,maxWidth:150)
                }
                sharePill(c,rect:CGRect(x:756,y:32,width:176,height:52),value:row.rate,compact:false)
            }.frame(width:484,height:58)
            ShareMiniCoin(symbol:row.position.symbol,diameter:33,dark:dark).position(x:33,y:29)
        }.frame(width:484,height:58)
    }
    private func displayName(_ row:HoldingShareRow) -> String {
        row.name == row.position.symbol ? row.position.symbol : row.name+" ("+row.position.symbol+")"
    }
    private func rowAmount(_ row:HoldingShareRow) -> Decimal? {
        guard let value=row.value, let cost=row.cost else { return nil }
        return value-cost
    }
    private func gridCell(_ row:HoldingShareRow) -> some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                let rect=CGRect(x:0,y:0,width:452,height:96)
                c.setFillColor(ShareCanvas.color(dark ? 0x2c2f37 : 0xf3ede3,dark ? 130/255.0 : 140/255.0))
                c.addPath(CGPath(roundedRect:rect,cornerWidth:20,cornerHeight:20,transform:nil)); c.fillPath()
                ShareCanvas.text(c,displayName(row),80,42,25,shareWhite,bold:true,maxWidth:228)
                ShareCanvas.number(c,row.weight == nil ? row.name : "占比 "+share(row),80,73,19,shareMuted,maxWidth:228)
                sharePill(c,rect:CGRect(x:302,y:26,width:136,height:44),value:row.rate,compact:true)
            }.frame(width:226,height:48)
            ShareMiniCoin(symbol:row.position.symbol,diameter:24,dark:dark).position(x:21,y:24)
        }.frame(width:226,height:48)
    }
    private var footer:some View {
        VStack(spacing:14) {
            rule
            HStack {
            HStack(spacing:5) {
                ShareWatchlistBadge(kind:.holding,dark:dark).frame(width:14,height:14)
                watchlistTitle("MyHoldings Watchlist").font(.system(size:11,weight:.bold))
            }
                Spacer()
                Text("行情数据仅供参考").font(.system(size:11)).foregroundStyle(muted)
            }
        }.frame(width:468).padding(.top,20).padding(.bottom,27)
    }
    private var rule:some View { Rectangle().fill(fg.opacity(0.14)).frame(height:1) }
    private func stamp() -> String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}

private struct HoldingSharePercent:View {
    let value:String
    let size:CGFloat
    var body:some View {
        let sign=String(value.prefix {$0=="+" || $0=="−" || $0=="-"})
        let body=String(value.dropFirst(sign.count)).replacingOccurrences(of:"%",with:"")
        let pieces=body.split(separator:".",maxSplits:1)
        HStack(alignment:.firstTextBaseline,spacing:0) {
            Text(sign).font(.system(size:size*0.74,weight:.medium))
            Text(pieces.first.map(String.init) ?? "").font(.system(size:size,weight:.medium))
            if pieces.count>1 { Text("."+pieces[1]).font(.system(size:size*0.82,weight:.medium)) }
            if value.hasSuffix("%") { Text("%").font(.system(size:size*0.58,weight:.medium)).padding(.leading,size*0.05) }
        }
    }
}

/// The export badges use the same briefcase and index glyphs as the Android watchlist.
struct ShareWatchlistBadge:View {
    enum Kind { case holding,market }
    let kind:Kind
    let dark:Bool
    var body:some View {
        Canvas { c,size in
            let w=size.width,h=size.height
            let tile=Path(roundedRect:CGRect(x:0.6,y:0.6,width:max(0,w-1.2),height:max(0,h-1.2)),cornerRadius:w*0.30)
            let bg=dark ? Color(white:0.925) : Color(white:0.095)
            let fg=dark ? Color(white:0.08) : Color.white
            c.fill(tile,with:.color(bg))
            func p(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:w*x,y:h*y) }
            let stroke=StrokeStyle(lineWidth:max(0.75,w*0.055),lineCap:.round,lineJoin:.round)
            if kind == .holding {
                let box=Path(roundedRect:CGRect(x:w*0.22,y:h*0.38,width:w*0.56,height:h*0.36),cornerRadius:w*0.08)
                c.stroke(box,with:.color(fg),style:stroke)
                var handle=Path()
                handle.move(to:p(0.38,0.38)); handle.addQuadCurve(to:p(0.62,0.38),control:p(0.50,0.12))
                handle.move(to:p(0.24,0.54)); handle.addLine(to:p(0.76,0.54))
                c.stroke(handle,with:.color(fg),style:stroke)
                c.fill(Path(ellipseIn:CGRect(x:w*0.448,y:h*0.488,width:w*0.104,height:h*0.104)),with:.color(fg))
            } else {
                var line=Path()
                line.move(to:p(0.21,0.62)); line.addLine(to:p(0.38,0.48))
                line.addLine(to:p(0.52,0.57)); line.addLine(to:p(0.75,0.31))
                c.stroke(line,with:.color(fg),style:stroke)
                var base=Path(); base.move(to:p(0.21,0.71)); base.addLine(to:p(0.79,0.71))
                c.stroke(base,with:.color(fg.opacity(0.5)),style:stroke)
                c.fill(Path(ellipseIn:CGRect(x:w*0.682,y:h*0.242,width:w*0.136,height:h*0.136)),with:.color(fg))
            }
        }.accessibilityHidden(true)
    }
}
private extension View {
    func shareSurface(dark:Bool) -> some View {
        background {
            GeometryReader { geo in
                ShareCanvas.canvas { c in
                    ShareCanvas.card(c,CGRect(x:0.625,y:0.625,width:max(0,geo.size.width*2-1.25),
                        height:max(0,geo.size.height*2-1.25)),32,dark)
                }
            }
        }
    }
}
