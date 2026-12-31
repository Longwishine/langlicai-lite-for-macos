import SwiftUI

struct HoldingShareRow:Identifiable {
    let position:Position
    let quote:Quote?
    let valueUSD:Decimal?
    let costUSD:Decimal?
    var referencePrice:Decimal? = nil
    var id:String { position.id }
    var rate:Decimal? {
        guard let valueUSD, let costUSD, costUSD>0 else { return nil }
        return (valueUSD-costUSD)/costUSD*100
    }
    var weight:Decimal { valueUSD ?? 0 }
}
enum HoldingShareLayout {
    // Android caps the virtual artwork at 8000 px and the bitmap at 16 MP.
    static func visibleCount(_ count:Int) -> Int { min(max(0,count),120) }
    static func height(count:Int,hasStage:Bool,hasAmount:Bool,hasTail:Bool) -> CGFloat {
        let n=max(0,count)
        let ledger:CGFloat = n<=6 ? CGFloat(n)*58+12 :
            CGFloat((n+1)/2)*48+CGFloat(max(0,(n+1)/2-1))*8+24
        return 191+(hasAmount ? 25 : 0)+(hasStage ? 210 : 8)+37+ledger+75+(hasTail ? 64 : 0)+12
    }
    static func scale(height:CGFloat) -> CGFloat {
        guard height.isFinite, height>0 else { return 1 }
        return min(2,sqrt(16_000_000/(540*height)),16000/height)
    }
}
enum HoldingShareAnalysis {
    static func rows(_ positions:[Position],quotes:[String:Quote],fx:FX?,intraday:Bool=false) -> [HoldingShareRow] {
        func usd(_ value:Decimal,_ currency:Currency) -> Decimal? {
            currency == .usd ? value : fx?.convert(value,from:currency,to:.usd)
        }
        return positions.map { p in
            let q=quotes[p.symbol]
            let reference=intraday ? q?.previousClose.flatMap {$0>0 ? $0 : nil} : (p.shares>0 ? p.cost/p.shares : nil)
            return HoldingShareRow(position:p,quote:q,valueUSD:q.flatMap {usd(p.shares*$0.price,p.currency)},
                                   costUSD:reference.flatMap {usd(p.shares*$0,p.currency)},referencePrice:reference)
        }.sorted {
            if $0.valueUSD == nil && $1.valueUSD != nil { return false }
            if $0.valueUSD != nil && $1.valueUSD == nil { return true }
            return $0.weight == $1.weight ? $0.position.symbol<$1.position.symbol : $0.weight>$1.weight
        }
    }
    static func summary(_ rows:[HoldingShareRow]) -> (rate:Decimal?,pnlUSD:Decimal?,missing:Int) {
        let valid=rows.filter {$0.valueUSD != nil && $0.costUSD != nil && ($0.costUSD ?? 0)>0}
        let cost=valid.reduce(Decimal.zero) {$0+($1.costUSD ?? 0)}
        let value=valid.reduce(Decimal.zero) {$0+($1.valueUSD ?? 0)}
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
           let row=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:fx,intraday:intraday).first,
           let rate=row.rate {
            let rateText=(rate>=0 ? "+" : "−")+String(format:"%.2f%%",NSDecimalNumber(decimal:absDecimal(rate)).doubleValue)
            let amount:Decimal? = showAmounts ? row.valueUSD.flatMap { value in row.costUSD.map { value-$0 } } : nil
            let displayAmount=amount.flatMap { n -> String? in
                if currency == .usd { return money(n,.usd,signed:true) }
                return fx.map { money($0.convert(n,from:.usd,to:currency),currency,signed:true) }
            }
            let artwork=ReturnArtwork(title:row.position.name,rate:rateText,symbol:row.position.symbol,
                amount:displayAmount,cost:showAmounts ? row.referencePrice.map {money($0,row.position.currency)} : nil,
                price:showAmounts ? row.quote.map {quoteMoney($0.price,row.position.currency)} : nil,
                rateTitle:"",amountLabel:"未实现盈亏",dark:scheme == .dark,sample:sample,
                footerLabel:"MyHoldings Watchlist")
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
    private let summary:(rate:Decimal?,pnlUSD:Decimal?,missing:Int)
    private let ranked:[HoldingShareRow]
    private let totalWeight:Decimal
    init(positions:[Position],quotes:[String:Quote],fx:FX?,currency:Currency,showAmounts:Bool,dark:Bool,
         sample:Bool=false,intraday:Bool=false) {
        self.positions=positions; self.quotes=quotes; self.fx=fx; self.currency=currency
        self.showAmounts=showAmounts; self.dark=dark; self.sample=sample; self.intraday=intraday
        let rows=HoldingShareAnalysis.rows(positions,quotes:quotes,fx:fx,intraday:intraday)
        self.rows=rows
        self.summary=HoldingShareAnalysis.summary(rows)
        let ranked=rows.filter {$0.weight>0 && $0.rate != nil}
        self.ranked=ranked
        self.totalWeight=ranked.reduce(0) {$0+$1.weight}
    }
    private var shownCount:Int { HoldingShareLayout.visibleCount(rows.count) }
    var exportScale:CGFloat {
        let h=HoldingShareLayout.height(count:shownCount,hasStage:!ranked.isEmpty,
                                        hasAmount:pnl != nil,hasTail:shownCount<rows.count)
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
    private func color(_ n:Decimal?) -> Color { n.map {Ink.movement($0)} ?? muted }
    private struct Slice:Identifiable {
        let id:String
        let weight:Decimal
        let loss:Bool?
    }
    private var slices:[Slice] {
        ranked.map {Slice(id:$0.id,weight:$0.weight,loss:($0.rate ?? 0)<0)}
    }
    private func share(_ row:HoldingShareRow) -> String {
        guard totalWeight>0 else { return "—" }
        return String(format:"%.1f%%",NSDecimalNumber(decimal:row.weight/totalWeight*100).doubleValue)
    }
    private var pnl:String? {
        guard showAmounts, let n=summary.pnlUSD else { return nil }
        if currency == .usd { return money(n,.usd,signed:true) }
        guard let fx else { return nil }
        return money(fx.convert(n,from:.usd,to:currency),currency,signed:true)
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
            }.font(.system(size:11,weight:.semibold)).padding(.horizontal,10).frame(height:29)
                .background(card,in:Capsule()).position(x:426,y:160)
            if let pnl {
                Text(pnl).font(.system(size:20,weight:.medium)).foregroundStyle(color(summary.rate))
                    .frame(width:300,alignment:.leading).position(x:187,y:208)
            }
        }.frame(width:540,height:pnl == nil ? 191 : 216)
    }
    private var gain:Color { dark ? Color(red:125/255,green:205/255,blue:158/255) : Color(red:20/255,green:142/255,blue:82/255) }
    private var loss:Color { dark ? Color(red:232/255,green:128/255,blue:122/255) : Color(red:206/255,green:62/255,blue:56/255) }
    private struct CoinPlace {
        let x:CGFloat, y:CGFloat, diameter:CGFloat
    }
    private var coinPlaces:([CoinPlace],CoinPlace?) {
        let top=Array(ranked.prefix(5))
        guard let first=top.first, first.weight>0 else { return ([],nil) }
        let maxWeight=NSDecimalNumber(decimal:first.weight).doubleValue
        let diameters=top.map { row -> CGFloat in
            let ratio=max(0,min(1,NSDecimalNumber(decimal:row.weight).doubleValue/maxWeight))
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
                ShareCoin(symbol:row.position.symbol,diameter:d,tilt:[-4,-9,8,-14,13][i])
                    .position(x:place.x,y:place.y)
                Text(rate(row.rate)).font(.system(size:i==0 ? 13 : 11,weight:.semibold))
                    .foregroundStyle(i==0 ? (dark ? Color(white:0.08) : .white) : color(row.rate))
                    .padding(.horizontal,8).frame(height:22)
                    .background(i==0 ? color(row.rate) : card,in:Capsule())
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
        let long=rows.count>shownCount
        let shown=Array(rows.prefix(shownCount))
        return VStack(spacing:7) {
            if rows.count<=6 {
                VStack(spacing:0) {
                    ForEach(shown) { row in
                        HStack(spacing:10) {
                            ShareCoin(symbol:row.position.symbol,diameter:33,tilt:0)
                            VStack(alignment:.leading,spacing:3) {
                                Text(displayName(row)).font(.system(size:14.5,weight:.bold)).lineLimit(1)
                                Text(priceLine(row)).font(.system(size:10.5)).foregroundStyle(muted).lineLimit(1)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            VStack(alignment:.leading,spacing:3) {
                                Text(share(row)).font(.system(size:11))
                                weightBar(row).frame(width:65,height:4)
                            }.frame(width:65,alignment:.leading)
                            if showAmounts, let amount=rowAmount(row) {
                                Text(money(amount,currency,signed:true)).font(.system(size:11)).foregroundStyle(color(amount))
                            }
                            ratePill(row.rate)
                        }.frame(height:58)
                        if row.id != shown.last?.id { rule }
                    }
                }.padding(.horizontal,12).padding(.vertical,6).shareSurface(dark:dark)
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
                if long {
                    let tail=Array(rows.dropFirst(shownCount))
                    let valid=tail.filter {$0.rate != nil}
                    let cost=valid.reduce(Decimal.zero) {$0+($1.costUSD ?? 0)}
                    let amount=valid.reduce(Decimal.zero) {$0+($1.valueUSD ?? 0)-($1.costUSD ?? 0)}
                    let r=cost>0 ? amount/cost*100 : nil
                    HStack {
                        VStack(alignment:.leading,spacing:3) {
                            Text("其余 \(tail.count) 只长尾持仓").font(.system(size:13,weight:.bold))
                            Text("盈 \(valid.filter {($0.rate ?? 0)>0}.count) / 亏 \(valid.filter {($0.rate ?? 0)<0}.count)")
                                .font(.system(size:10)).foregroundStyle(muted)
                        }
                        Spacer()
                        ratePill(r)
                    }.padding(12).shareSurface(dark:dark)
                }
            }
        }.frame(width:484)
    }
    private func displayName(_ row:HoldingShareRow) -> String {
        row.position.name == row.position.symbol ? row.position.symbol : row.position.name+" ("+row.position.symbol+")"
    }
    private func priceLine(_ row:HoldingShareRow) -> String {
        let cost=row.referencePrice.map {money($0,row.position.currency)} ?? "—"
        let price=row.quote.map {quoteMoney($0.price,row.position.currency)} ?? "—"
        return "成本 "+cost+"  ·  现价 "+price
    }
    private func rowAmount(_ row:HoldingShareRow) -> Decimal? {
        guard let value=row.valueUSD, let cost=row.costUSD else { return nil }
        return currency == .usd ? value-cost : fx?.convert(value-cost,from:.usd,to:currency)
    }
    private func ratePill(_ value:Decimal?) -> some View {
        Text(value == nil ? "等待行情" : rate(value)).font(.system(size:11,weight:.semibold))
            .foregroundStyle(color(value)).frame(width:76,height:24)
            .background(color(value).opacity(0.16),in:Capsule())
    }
    private func weightBar(_ row:HoldingShareRow) -> some View {
        GeometryReader { g in
            let ratio=NSDecimalNumber(decimal:row.weight/max(ranked.first?.weight ?? 1,1)).doubleValue
            ZStack(alignment:.leading) {
                Capsule().fill(muted.opacity(0.2))
                Capsule().fill(fg.opacity(0.75)).frame(width:g.size.width*min(1,ratio))
            }
        }
    }
    private func gridCell(_ row:HoldingShareRow) -> some View {
        HStack(spacing:6) {
            ShareCoin(symbol:row.position.symbol,diameter:24,tilt:0)
            VStack(alignment:.leading,spacing:3) {
                Text(displayName(row)).font(.system(size:12,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                Text(row.rate == nil ? displayName(row) : "占比 "+share(row))
                    .font(.system(size:10)).foregroundStyle(muted).lineLimit(1)
            }.frame(maxWidth:.infinity,alignment:.leading)
            Text(row.rate == nil ? "等待" : rate(row.rate)).font(.system(size:10,weight:.semibold))
                .foregroundStyle(color(row.rate)).frame(width:68,height:22)
                .background(color(row.rate).opacity(0.16),in:Capsule())
        }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:48)
            .background(card,in:RoundedRectangle(cornerRadius:10))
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
        let shape=RoundedRectangle(cornerRadius:16)
        return background(shape.fill(LinearGradient(colors:dark
            ? [Color(white:0.125),Color(white:0.09)]
            : [Color.white,Color(red:0.96,green:0.97,blue:0.98)],startPoint:.topLeading,endPoint:.bottomTrailing)))
            .overlay(shape.strokeBorder(dark ? Color.white.opacity(0.16) : Color.black.opacity(0.1),lineWidth:1))
    }
}
