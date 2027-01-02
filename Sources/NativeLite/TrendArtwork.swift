import SwiftUI
import AppKit

struct TrendArtwork:View {
    let range:String
    let currency:Currency
    let showAmounts:Bool
    let dark:Bool
    var sample:Bool=false
    var baseline:Double?=nil
    var cost:Double?=nil
    private var period:FinancialRange { FinancialRange(range) }
    private var sourceCaption:String {
        if sample { return "示例数据 · 数据仅供参考" }
        let backfill=plot.bars.contains {$0.valuationInputs?.contains(where:{$0.backfilled}) == true}
            ? " · 含首期回填估值" : ""
        if period.candle {
            return PortfolioCoverage.candleSource(plot.bars)+backfill+" · 数据仅供参考"
        }
        return "盘中分时加权"+backfill+" · 数据仅供参考"
    }
    private let plot:FinancialPlot
    init(bars:[TrendBar],range:String,rate:Double,currency:Currency,showAmounts:Bool,dark:Bool,
         sample:Bool=false,markets:Set<Currency>=[.usd],baseline:Double?=nil,cost:Double?=nil) {
        self.range=range; self.currency=currency
        self.showAmounts=showAmounts; self.dark=dark; self.sample=sample
        self.baseline=baseline; self.cost=cost
        self.plot=FinancialPlot(bars:bars,range:FinancialRange(range),markets:markets,rate:rate)
    }
    private var first:Double { baseline.flatMap {$0.isFinite && $0>0 ? $0 : nil} ?? plot.bars.first?.open ?? 0 }
    private var hasBaseline:Bool { baseline.map {$0.isFinite && $0>0} ?? false }
    private var last:Double { plot.bars.last?.close ?? 0 }
    private var relative:Double { first != 0 ? (last-first)/abs(first)*100 : 0 }
    private var tint:Color { relative>0 ? shareGain : relative<0 ? shareLoss : neutral }
    private var neutral:Color { dark ? Color(red:180/255,green:184/255,blue:192/255) : Color(red:92/255,green:98/255,blue:110/255) }
    private var faint:Color { dark ? Color(red:72/255,green:76/255,blue:84/255) : Color(red:130/255,green:138/255,blue:150/255) }
    private var fg:Color { dark ? Color(red:0.965,green:0.969,blue:0.976) : Color(red:0.08,green:0.09,blue:0.11) }
    private var muted:Color { dark ? Color(red:0.54,green:0.56,blue:0.60) : Color(red:0.39,green:0.42,blue:0.48) }
    private var shareGain:Color { dark ? Color(red:78/255,green:212/255,blue:138/255) : Color(red:17/255,green:138/255,blue:80/255) }
    private var shareLoss:Color { dark ? Color(red:244/255,green:102/255,blue:98/255) : Color(red:206/255,green:58/255,blue:53/255) }
    private func percent(_ value:Double) -> String {
        guard first != 0 else { return "—" }
        let v=(value-first)/abs(first)*100
        return (v>0 ? "+" : v<0 ? "−" : "")+String(format:"%.2f%%",abs(v))
    }
    private func stamp(_ date:Date,_ pattern:String) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat=pattern
        return f.string(from:date)
    }
    private func row<V:View>(_ view:V,y:CGFloat,height:CGFloat=30) -> some View {
        view.frame(width:468,height:height,alignment:.leading).position(x:270,y:y)
    }
    private var background:some View {
        ShareCanvas.canvas { c in
            let rect=CGRect(x:0,y:0,width:1080,height:1920)
            let colors: [CGColor] = dark
                ? [ShareCanvas.color(0x0c0d10),ShareCanvas.color(0x08090b),ShareCanvas.color(0x060709)]
                : [ShareCanvas.color(0xfafbfd),ShareCanvas.color(0xf4f6fa),ShareCanvas.color(0xeff2f7)]
            if let g=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,0.55,1]) {
                c.saveGState(); c.clip(to:rect)
                c.drawLinearGradient(g,start:.zero,end:CGPoint(x:0,y:1920),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
                c.restoreGState()
            }
            c.saveGState(); c.clip(to:CGRect(x:0,y:400,width:1080,height:1120))
            let glow=NSColor(tint).usingColorSpace(.deviceRGB)?.withAlphaComponent(dark ? 22/255.0 : 20/255.0).cgColor
                ?? ShareCanvas.color(0x888888,0.08)
            ShareCanvas.radial(c,CGPoint(x:702,y:1020),680,[glow,ShareCanvas.color(0x000000,0)])
            c.restoreGState()
        }
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            background
            row(HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(sample ? "示例预览" : stamp(Date(),"yyyy.MM.dd  HH:mm"))
                    .font(.system(size:12,weight:.medium)).foregroundStyle(muted)
            },y:59,height:30)
            row(Text("持仓组合表现").font(NativeTypography.heading(15)).foregroundStyle(fg),y:106,height:22)
            row(Text(["5分钟":"5分钟","1小时":"1小时","全天":"全天","5日":"5日","日K":"日 K","周K":"周 K","月K":"月 K"][range] ?? range)
                .font(.system(size:12)).foregroundStyle(muted),y:132,height:20)
            row(Text(showAmounts ? money(Decimal(last),currency) : percent(last))
                .font(.system(size:58,weight:.medium)).foregroundStyle(showAmounts ? fg : tint)
                .lineLimit(1).minimumScaleFactor(0.4),y:183,height:70)
            if showAmounts {
                let change=last-first
                row(Text((change>0 ? "+" : change<0 ? "−" : "")+money(Decimal(abs(change)),currency)+"   ("+percent(last)+")")
                    .font(.system(size:17,weight:.medium)).foregroundStyle(tint),y:227,height:24)
            } else {
                row(Text(hasBaseline ? "相对昨收涨跌" : "相对区间起点涨跌")
                    .font(.system(size:12)).foregroundStyle(muted),y:227,height:22)
            }
            if !plot.bars.isEmpty {
                ShareCanvas.canvas { c in
                    let color:UInt32=dark ? 0x8a8e98 : 0x646c7a
                    func label(_ value:Double) -> String {
                        showAmounts ? money(Decimal(value),currency) : percent(value)
                    }
                    ShareCanvas.number(c,label(plot.priceHigh),1008,570,22,color,align:1,maxWidth:300)
                    ShareCanvas.number(c,label(plot.priceLow),1008,1668,22,color,align:1,maxWidth:300)
                }.frame(width:540,height:960).allowsHitTesting(false)
            }
            // The Android share uses an open plot with time labels below it.
            // Keep the chart geometry and series unchanged.
            TrendArtworkPlot(plot:plot,candles:period.candle,tint:tint,showAmounts:showAmounts,
                             baseline:baseline,cost:cost,dark:dark)
                .frame(width:468,height:521).position(x:270,y:554.5)
            if let firstBar=plot.bars.first, let lastBar=plot.bars.last {
                let pattern=period.candle ? (period == .monthly ? "yyyy-MM" : "MM/dd") :
                    period == .minutes5 ? "HH:mm:ss" : period == .fiveDays ? "MM/dd" : "HH:mm"
                let a=period.candle ? plot.label(firstBar.date,pattern:pattern) : stamp(firstBar.date,pattern)
                let b=period.candle ? plot.label(lastBar.date,pattern:pattern) : stamp(lastBar.date,pattern)
                Text(a).font(.system(size:11)).foregroundStyle(faint)
                    .frame(width:100,height:20,alignment:.leading).position(x:86,y:830)
                if a != b {
                    Text(b).font(.system(size:11)).foregroundStyle(faint)
                        .frame(width:100,height:20,alignment:.leading).position(x:186,y:830)
                }
            }
            Rectangle().fill(fg.opacity(0.18)).frame(width:468,height:0.75).position(x:270,y:866)
            HStack(spacing:5) {
                ShareWatchlistBadge(kind:.holding,dark:dark).frame(width:14,height:14)
                watchlistTitle("MyHoldings Watchlist")
            }.font(.system(size:11,weight:.semibold)).foregroundStyle(muted)
                .frame(width:250,alignment:.leading).position(x:161,y:884)
            Text(sourceCaption).font(.system(size:11)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.65)
                .frame(width:260,alignment:.trailing).position(x:374,y:898)
        }
        .frame(width:540,height:960).clipped()
        .environment(\.colorScheme,dark ? .dark : .light)
    }
}

/// The share card uses the same padding in the displayed coordinate space.
/// Prices passed to this scale are already in the display currency.
struct TrendArtworkScale {
    let base:Double
    let relative:Bool
    let lower:Double
    let upper:Double

    init(low:Double,high:Double,baseline:Double?,firstOpen:Double,showAmounts:Bool) {
        let reference=baseline.flatMap {$0.isFinite && $0>0 ? $0 : nil} ?? firstOpen
        let useRelative = !showAmounts && reference.isFinite && reference>0
        base=reference
        relative=useRelative
        func value(_ price:Double) -> Double {
            useRelative ? (price-reference)/abs(reference)*100 : price
        }
        let lo=value(low), hi=value(high)
        let span=max(hi-lo,abs(hi)*0.000002,useRelative ? 0.00001 : 0.04)
        lower=lo-span*0.12
        upper=hi+span*0.12
    }

    func value(_ price:Double) -> Double {
        relative ? (price-base)/abs(base)*100 : price
    }
    func fractionFromTop(_ price:Double) -> Double {
        guard upper>lower else { return 0.5 }
        return 1-(value(price)-lower)/(upper-lower)
    }
    func contains(_ price:Double) -> Bool {
        price.isFinite && value(price)>=lower && value(price)<=upper
    }
    func visibleCost(_ cost:Double?) -> Double? {
        guard !relative, let cost, contains(cost) else { return nil }
        return cost
    }
}

struct TrendArtworkPlot:View {
    let plot:FinancialPlot
    let candles:Bool
    let tint:Color
    let showAmounts:Bool
    var baseline:Double? = nil
    var cost:Double? = nil
    var dark:Bool = true
    var body:some View {
        Canvas { context,size in
            guard !plot.bars.isEmpty, size.width>0, size.height>0 else { return }
            let lo=plot.priceLow, hi=plot.priceHigh
            let scale=TrendArtworkScale(low:lo,high:hi,baseline:baseline,
                                        firstOpen:plot.bars.first?.open ?? 0,showAmounts:showAmounts)
            func y(_ value:Double) -> CGFloat { size.height*CGFloat(scale.fractionFromTop(value)) }
            func x(_ i:Int) -> CGFloat { size.width*CGFloat(plot.fraction(i)) }
            func line(_ value:Double,_ color:Color,dash:[CGFloat]) {
                guard scale.contains(value) else { return }
                var p=Path(); p.move(to:CGPoint(x:0,y:y(value)));p.addLine(to:CGPoint(x:size.width,y:y(value)))
                context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:0.8,dash:dash))
            }
            line(scale.base,dark ? Color.white.opacity(65/255.0) : Color(red:140/255,green:150/255,blue:165/255).opacity(90/255.0),dash:[5,5])
            if showAmounts, let cost=scale.visibleCost(cost) {
                let color=dark ? Color(red:226/255,green:185/255,blue:138/255) : Color(red:156/255,green:118/255,blue:72/255)
                line(cost,color,dash:[6,4])
                context.draw(Text("成本").font(.system(size:10.5,weight:.bold)).foregroundColor(color),
                             at:CGPoint(x:0,y:max(11,y(cost)-4)),anchor:.bottomLeading)
            }
            let up=dark ? Color(red:78/255,green:212/255,blue:138/255) : Color(red:17/255,green:138/255,blue:80/255)
            let down=dark ? Color(red:244/255,green:102/255,blue:98/255) : Color(red:206/255,green:58/255,blue:53/255)
            if candles {
                let width=min(9,max(2.5,size.width/CGFloat(max(1,plot.slots.count))*0.58))
                let neutral=dark ? Color(red:180/255,green:184/255,blue:192/255) : Color(red:92/255,green:98/255,blue:110/255)
                for (i,b) in plot.bars.enumerated() {
                    let color=b.close > b.open ? up : b.close < b.open ? down : neutral
                    var wick=Path();wick.move(to:CGPoint(x:x(i),y:y(b.high)));wick.addLine(to:CGPoint(x:x(i),y:y(b.low)))
                    context.stroke(wick,with:.color(color),lineWidth:1.2)
                    let top=min(y(b.open),y(b.close)), bottom=max(y(b.open),y(b.close))
                    let body=CGRect(x:x(i)-width/2,y:top,width:width,height:max(2.5,bottom-top))
                    context.fill(Path(roundedRect:body,cornerRadius:1.5),with:.color(color))
                }
            } else {
                var path=Path(), firstX:CGFloat=0, lastX:CGFloat=0, lastPoint=CGPoint.zero, count=0
                func finish() {
                    if count==1 {
                        context.fill(Path(ellipseIn:CGRect(x:lastPoint.x-2.25,y:lastPoint.y-2.25,width:4.5,height:4.5)),with:.color(tint))
                        return
                    }
                    var fill=path
                    fill.addLine(to:CGPoint(x:lastX,y:size.height));fill.addLine(to:CGPoint(x:firstX,y:size.height));fill.closeSubpath()
                    context.fill(fill,with:.linearGradient(Gradient(colors:[tint.opacity(dark ? 0.28 : 0.18),tint.opacity(0)]),
                        startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                    context.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round))
                }
                for (i,b) in plot.bars.enumerated() {
                    let p=CGPoint(x:x(i),y:y(b.close))
                    if plot.startsSegment(i) {
                        if i>0 { finish() }
                        path=Path();path.move(to:p);firstX=p.x;count=1
                    } else { path.addLine(to:p);count+=1 }
                    lastX=p.x;lastPoint=p
                }
                finish()
                if let b=plot.bars.last {
                    let p=CGPoint(x:x(plot.bars.count-1),y:y(b.close))
                    context.fill(Path(ellipseIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20)),with:.color(tint.opacity(0.27)))
                    context.fill(Path(ellipseIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8)),with:.color(tint))
                }
            }
        }
    }
}
