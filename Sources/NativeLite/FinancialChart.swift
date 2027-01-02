import SwiftUI
import AppKit

private struct FinancialPlotInput:Equatable {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    let rate:Double
    let stock:Bool
    let indexZone:TimeZone?
    func make() -> FinancialPlot {
        FinancialPlot(bars:bars,range:range,markets:markets,rate:rate,stock:stock,indexZone:indexZone)
    }
}
private struct CachedFinancialPlot {
    let input:FinancialPlotInput
    let plot:FinancialPlot
}

/// SwiftUI can send an active hover when a chart is inserted under a
/// stationary pointer. Wait for actual movement before showing a cursor.
final class FinancialHoverGate {
    private var origin:CGPoint?
    func moved(to point:CGPoint) -> Bool {
        guard let origin else { self.origin=point; return false }
        guard hypot(point.x-origin.x,point.y-origin.y)>=1 else { return false }
        self.origin=point
        return true
    }
    func reset() { origin=nil }
}

enum FinancialAxisDensity {
    static let fontSize:CGFloat=10.5*TokenMotion.displayScale
    private static let widths:NSCache<NSString,NSNumber>={
        let cache=NSCache<NSString,NSNumber>()
        cache.countLimit=512
        return cache
    }()
    static func middleTickFits(plotWidth:CGFloat,firstLabelWidth:CGFloat) -> Bool {
        firstLabelWidth*4+16*TokenMotion.displayScale < plotWidth
    }
    static func labelWidth(_ label:String) -> CGFloat {
        let key=label as NSString
        if let width=widths.object(forKey:key) { return CGFloat(width.doubleValue) }
        let width=key.size(withAttributes:[.font:NSFont.systemFont(ofSize:fontSize)]).width
        widths.setObject(NSNumber(value:Double(width)),forKey:key)
        return width
    }
    static func axisWidth(labels:[String],availableWidth:CGFloat) -> CGFloat {
        let measured=labels.map(labelWidth).max() ?? 0
        return min(max(0,availableWidth)*0.38,measured+10*TokenMotion.displayScale)
    }
    static func tickCenter(index:Int,count:Int,calendar:Bool,plotRect:CGRect) -> CGFloat {
        guard count>1 else { return plotRect.midX }
        return calendar
            ? plotRect.minX+(CGFloat(index)+0.5)*plotRect.width/CGFloat(count)
            : plotRect.midX
    }
}

struct PortfolioFinancialChart:View {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    let rate:Double
    let currency:Currency
    let cost:Double?
    let baseline:Double?
    @State private var selected:TrendBar?
    var body:some View {
        FinancialChart(bars:bars,range:range,markets:markets,rate:rate,cost:cost,
                       baseline:baseline,tooltipCurrency:currency,selected:$selected)
    }
}

private struct FinancialLayout {
    let rect:CGRect
    let lower:Double
    let upper:Double
    let stock:Bool
    init(size:CGSize, plot:FinancialPlot, stock:Bool, baseline:Double?) {
        self.stock=stock
        if stock {
            let lo=plot.priceLow, hi=plot.priceHigh
            let validBase=baseline.flatMap {$0.isFinite && $0>0 ? $0 : nil}
            lower=plot.range.candle ? lo : min(lo,validBase ?? lo)
            upper=plot.range.candle ? hi : max(hi,validBase ?? hi)
            rect=CGRect(x:plot.range.candle ? 0 : 4,y:plot.range.candle ? 7 : 4,
                        width:max(1,size.width-(plot.range.candle ? 0 : 8)),
                        height:max(1,size.height-(plot.range.candle ? 29 : 8)))
        } else {
            lower=plot.lower; upper=plot.upper
            let labels=(0...2).map { FinancialPlot.number(plot.upper-(plot.upper-plot.lower)*Double($0)/2) }
            let axis=FinancialAxisDensity.axisWidth(labels:labels,availableWidth:size.width)
            let scale=TokenMotion.displayScale
            rect=CGRect(x:5*scale,y:12*scale,width:max(1,size.width-axis-8*scale),height:max(1,size.height-40*scale))
        }
    }
    static func number(_ n:Double) -> String {
        guard n.isFinite else { return "—" }
        return FinancialPlot.number(n)
    }
    func y(_ v:Double) -> CGFloat {
        guard upper>lower else { return rect.midY }
        return rect.maxY-CGFloat((v-lower)/(upper-lower))*rect.height
    }
    func x(_ fraction:Double) -> CGFloat { rect.minX+CGFloat(fraction)*rect.width }
    func fraction(_ x:CGFloat) -> Double { Double((x-rect.minX)/max(1,rect.width)) }
}

enum FinancialHoverGeometry {
    static func accepts(_ point:CGPoint,plotRect:CGRect,range:FinancialRange) -> Bool {
        // A line chart's axes and padding belong to the same interactive view.
        // The nearest-point lookup clamps to the first or last observation.
        range.candle ? plotRect.contains(point) : point.x.isFinite && point.y.isFinite
    }
}

/// Keeps a pinned cursor and an active horizontal drag mutually exclusive.
struct FinancialCursorState: Equatable {
    private(set) var pinnedDate:Date?
    private(set) var dragging=false
    var isPinned:Bool { pinnedDate != nil }

    mutating func tap(_ date:Date) -> Date? {
        if pinnedDate==date { pinnedDate=nil } else { pinnedDate=date }
        return pinnedDate
    }
    mutating func horizontalDrag() {
        pinnedDate=nil
        dragging=true
    }
    /// A vertical gesture never enters the drag state or clears a pin.
    mutating func endDrag() -> Bool {
        guard dragging else { return false }
        dragging=false
        return true
    }
    /// Pins expire when the exact observation leaves the current window.
    mutating func reconcile(_ plot:FinancialPlot) -> TrendBar? {
        guard let date=pinnedDate else { return nil }
        guard let index=plot.nearest(to:date), plot.bars[index].date==date else {
            pinnedDate=nil
            return nil
        }
        return plot.bars[index]
    }
}

/// The minimum portfolio candle body is centered on the open/close midpoint.
enum FinancialCandleGeometry {
    static func body(x:CGFloat,openY:CGFloat,closeY:CGFloat,width:CGFloat,stock:Bool) -> CGRect {
        if stock {
            // Android's stock candle keeps a one-point body below its top edge.
            let top=min(openY,closeY)
            return CGRect(x:x-width/2,y:top,width:width,height:max(1,abs(openY-closeY)))
        }
        let height=max(1.3,abs(openY-closeY))
        return CGRect(x:x-width/2,y:(openY+closeY-height)/2,width:width,height:height)
    }
    // Android's stock wick is capped at one density-independent point.
    static func wickWidth(stock:Bool) -> CGFloat { stock ? 1 : 0.9 }
}

/// Draws the same fixed time slots, gutters, candles and cursor in compact and full layouts.
struct FinancialChart:View {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    var rate:Double=1
    var cost:Double?=nil
    var baseline:Double?=nil
    var stock:Bool=false
    var indexZone:TimeZone?=nil
    var tooltipCurrency:Currency?=nil
    @Binding var selected:TrendBar?
    @Environment(\.colorScheme) private var scheme
    @State private var cached:CachedFinancialPlot?
    @State private var cursor=FinancialCursorState()
    @State private var hoverGate=FinancialHoverGate()

    private var sessionBaseline:Double? {
        guard range == .day, let baseline, baseline.isFinite, baseline>0 else { return nil }
        return baseline
    }
    private func select(_ point:CGPoint,layout:FinancialLayout,plot:FinancialPlot) {
        guard FinancialHoverGeometry.accepts(point,plotRect:layout.rect,range:plot.range),
              let i=plot.nearest(layout.fraction(point.x)) else { return }
        if selected?.date != plot.bars[i].date { selected=plot.bars[i] }
    }
    var body:some View {
        let input=FinancialPlotInput(bars:bars,range:range,markets:markets,rate:rate,stock:stock,indexZone:indexZone)
        let plot=cached?.input == input ? cached!.plot : input.make()
        GeometryReader { geo in
            let layout=FinancialLayout(size:geo.size,plot:plot,stock:stock,baseline:sessionBaseline)
            ZStack {
                FinancialStaticLayer(input:input,plot:plot,layout:layout,size:geo.size,
                    cost:cost,baseline:sessionBaseline,scheme:scheme)
                    .equatable()
                FinancialCursorLayer(plot:plot,layout:layout,size:geo.size,selected:selected,
                    range:range,stock:stock,baseline:sessionBaseline,currency:tooltipCurrency,scheme:scheme)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    if hoverGate.moved(to:point) && !cursor.isPinned && !cursor.dragging {
                        select(point,layout:layout,plot:plot)
                    }
                case .ended:
                    hoverGate.reset()
                    if !cursor.isPinned && !cursor.dragging { selected=nil }
                }
            }
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                guard FinancialHoverGeometry.accepts(tap.location,plotRect:layout.rect,range:range),
                      let i=plot.nearest(layout.fraction(tap.location.x)) else { return }
                let bar=plot.bars[i]
                selected=cursor.tap(bar.date)==nil ? nil : bar
            })
            .simultaneousGesture(DragGesture(minimumDistance:6)
                .onChanged {
                    guard cursor.dragging || abs($0.translation.width)>abs($0.translation.height) else { return }
                    cursor.horizontalDrag()
                    select($0.location,layout:layout,plot:plot)
                }
                .onEnded { _ in
                    if cursor.endDrag() { selected=nil }
                })
        }
        .accessibilityLabel(range.candle ? "K 线图" : "分时走势")
        .accessibilityValue("\(plot.bars.count) 个数据点")
        .onChange(of:input,initial:true) { _,value in
            let refreshed=value.make()
            cached=CachedFinancialPlot(input:value,plot:refreshed)
            if cursor.isPinned { selected=cursor.reconcile(refreshed) }
            else if let date=selected?.date {
                selected=refreshed.nearest(to:date).flatMap { refreshed.bars[$0].date==date ? refreshed.bars[$0] : nil }
            }
        }
    }
}
/// The static layer ignores cursor changes. Its Canvas is rebuilt only when
/// chart data, geometry, appearance or reference lines change.
private struct FinancialStaticLayer:View, Equatable {
    let input:FinancialPlotInput
    let plot:FinancialPlot
    let layout:FinancialLayout
    let size:CGSize
    let cost:Double?
    let baseline:Double?
    let scheme:ColorScheme
    private var range:FinancialRange { input.range }
    private var stock:Bool { input.stock }
    private var sessionBaseline:Double? { baseline }
    private func label(_ date:Date,pattern:String) -> String {
        if let zone=input.indexZone { return FinancialDateLabels.shared.string(date,zone:zone,pattern:pattern) }
        return plot.label(date,pattern:pattern)
    }

    static func == (lhs:Self,rhs:Self) -> Bool {
        lhs.input==rhs.input && lhs.size==rhs.size && lhs.cost==rhs.cost &&
            lhs.baseline==rhs.baseline && lhs.scheme==rhs.scheme
    }
    var body:some View {
        Canvas { context,_ in
            guard !plot.bars.isEmpty else { return }
            draw(context:context,size:size,plot:plot,layout:layout)
        }
    }
    private func tone(_ value:Double) -> Color {
        value>0 ? Ink.up : value<0 ? Ink.down : Ink.text
    }
    private func draw(context:GraphicsContext,size:CGSize,plot:FinancialPlot,layout:FinancialLayout) {
        let r=layout.rect
        func line(_ a:CGPoint,_ b:CGPoint,_ color:Color,width:CGFloat=1,dash:[CGFloat]=[]) {
            var p=Path(); p.move(to:a); p.addLine(to:b)
            context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,dash:dash))
        }
        func text(_ value:String,at point:CGPoint,anchor:UnitPoint,color:Color=Ink.muted,size:CGFloat=10) {
            context.draw(Text(value).font(.system(size:size)).foregroundColor(color),at:point,anchor:anchor)
        }
        if stock {
            if range.candle {
                for i in 0...3 {
                    let y=r.minY+r.height*CGFloat(i)/3
                    line(CGPoint(x:r.minX,y:y),CGPoint(x:r.maxX,y:y),Ink.stroke,width:0.65)
                }
            }
        } else {
            for i in 0...2 {
                let y=r.minY+r.height*CGFloat(i)/2
                line(CGPoint(x:r.minX,y:y),CGPoint(x:r.maxX,y:y),Ink.stroke,width:0.5)
                let n=layout.upper-(layout.upper-layout.lower)*Double(i)/2
                let label=FinancialLayout.number(n)
                let available=max(1,size.width-r.maxX-2*TokenMotion.displayScale)
                let scale=min(1,available/max(1,FinancialAxisDensity.labelWidth(label)))
                var axisContext=context
                axisContext.translateBy(x:size.width,y:y)
                axisContext.scaleBy(x:scale,y:1)
                axisContext.draw(Text(label).font(.system(size:FinancialAxisDensity.fontSize))
                    .foregroundColor(Ink.muted),at:.zero,anchor:.trailing)
            }
        }
        if stock && range.candle {
            if let first=plot.bars.first, let last=plot.bars.last {
                let pattern=range.minuteKey==nil ? "yyyy-MM-dd" : "MM-dd HH:mm"
                text(label(first.date,pattern:pattern),at:CGPoint(x:0,y:size.height-2),anchor:.bottomLeading,size:9.4)
                if plot.bars.count>1 {
                    text(label(last.date,pattern:pattern),at:CGPoint(x:size.width,y:size.height-2),anchor:.bottomTrailing,size:9.4)
                }
            }
        } else if !stock {
            let dates:[Date]
            if range.candle {
                dates=plot.slots
            } else {
                dates=[plot.start,plot.start.addingTimeInterval(plot.end.timeIntervalSince(plot.start)/2),plot.end]
            }
            let pattern=range == .minutes5 ? "HH:mm:ss" : range == .fiveDays ? "MM/dd HH:mm" :
                range == .monthly ? "yyyy-MM" : range.candle ? "MM/dd" : "HH:mm"
            if let first=dates.first, let last=dates.last {
                let y=size.height-6
                if dates.count==1 {
                    text(plot.label(first,pattern:pattern),at:CGPoint(x:r.midX,y:y),anchor:.bottom,size:9.8)
                } else {
                    text(plot.label(first,pattern:pattern),at:CGPoint(x:0,y:y),anchor:.bottomLeading,size:9.8)
                    text(plot.label(last,pattern:pattern),at:CGPoint(x:r.maxX,y:y),anchor:.bottomTrailing,size:9.8)
                }
                if dates.count>2 && FinancialAxisDensity.middleTickFits(plotWidth:r.width,
                    firstLabelWidth:FinancialAxisDensity.labelWidth(plot.label(first,pattern:pattern))) {
                    let i=dates.count/2
                    let x=FinancialAxisDensity.tickCenter(index:i,count:dates.count,calendar:range.candle,plotRect:r)
                    text(plot.label(dates[i],pattern:pattern),at:CGPoint(x:x,y:y),anchor:.bottom,size:9.8)
                }
            }
        }
        func y(_ value:Double) -> CGFloat { layout.y(value) }
        func x(_ i:Int) -> CGFloat { layout.x(plot.fraction(i)) }
        if let cost, cost.isFinite, cost>=layout.lower, cost<=layout.upper {
            let cy=y(cost), color=scheme == .dark ? Color(red:0.85,green:0.70,blue:0.53) : Color(red:0.61,green:0.46,blue:0.28)
            line(CGPoint(x:r.minX,y:cy),CGPoint(x:r.maxX,y:cy),color.opacity(0.75),width:1,dash:[5,4])
            text("成本",at:CGPoint(x:r.minX+3,y:max(r.minY+10,cy-3)),anchor:.bottomLeading,color:color,size:9)
        }
        if stock && range == .day, let baseline=sessionBaseline, baseline>=layout.lower, baseline<=layout.upper {
            line(CGPoint(x:r.minX,y:y(baseline)),CGPoint(x:r.maxX,y:y(baseline)),Ink.muted,width:0.8,dash:[4,4])
        }
        if range.candle {
            let width=plot.candleBodyWidth(plotWidth:r.width)
            for (i,b) in plot.bars.enumerated() {
                let color=tone(b.close-b.open), xx=x(i)
                line(CGPoint(x:xx,y:y(b.high)),CGPoint(x:xx,y:y(b.low)),color,
                     width:FinancialCandleGeometry.wickWidth(stock:stock))
                let body=FinancialCandleGeometry.body(x:xx,openY:y(b.open),closeY:y(b.close),width:width,stock:stock)
                context.fill(Path(body),with:.color(color))
            }
        } else {
            let color=tone((plot.bars.last?.close ?? 0)-(sessionBaseline ?? plot.bars.first?.open ?? 0))
            var segment=Path(), firstX:CGFloat=0, lastX:CGFloat=0, lastPoint=CGPoint.zero, count=0
            func finish() {
                if count==1 {
                    let radius:CGFloat=stock ? 1.9 : 1.9*TokenMotion.displayScale
                    context.fill(Path(ellipseIn:CGRect(x:lastPoint.x-radius,y:lastPoint.y-radius,width:radius*2,height:radius*2)),with:.color(color))
                    return
                }
                var fill=segment
                fill.addLine(to:CGPoint(x:lastX,y:r.maxY))
                fill.addLine(to:CGPoint(x:firstX,y:r.maxY)); fill.closeSubpath()
                context.fill(fill,with:.linearGradient(Gradient(colors:[color.opacity(scheme == .dark ? 0.24 : 0.15),color.opacity(0)]),
                    startPoint:CGPoint(x:0,y:r.minY),endPoint:CGPoint(x:0,y:r.maxY)))
                context.stroke(segment,with:.color(color),style:StrokeStyle(lineWidth:stock ? 1.5 : 1.7,lineCap:.round,lineJoin:.round))
            }
            for (i,b) in plot.bars.enumerated() {
                let p=CGPoint(x:x(i),y:y(b.close))
                if plot.startsSegment(i) {
                    if i>0 { finish() }
                    segment=Path(); segment.move(to:p); firstX=p.x;count=1
                } else { segment.addLine(to:p);count+=1 }
                lastX=p.x;lastPoint=p
            }
            finish()
            if let b=plot.bars.last {
                let p=CGPoint(x:x(plot.bars.count-1),y:y(b.close))
                if !stock { context.fill(Path(ellipseIn:CGRect(x:p.x-4.7,y:p.y-4.7,width:9.4,height:9.4)),with:.color(color.opacity(0.25))) }
                let radius:CGFloat=stock ? 2.8 : 2.5
                context.fill(Path(ellipseIn:CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)),with:.color(color))
            }
        }
    }
}

/// Cursor-only rendering keeps hover and drag from rebuilding price paths
/// or formatting axis ticks.
private struct FinancialCursorLayer:View {
    let plot:FinancialPlot
    let layout:FinancialLayout
    let size:CGSize
    let selected:TrendBar?
    let range:FinancialRange
    let stock:Bool
    let baseline:Double?
    let currency:Currency?
    let scheme:ColorScheme
    var body:some View {
        ZStack(alignment:.topLeading) {
            if let selected, let i=plot.nearest(to:selected.date) {
                let bar=plot.bars[i]
                let point=CGPoint(x:layout.x(plot.fraction(i)),y:layout.y(bar.close))
                Canvas { context,_ in
                    func line(_ a:CGPoint,_ b:CGPoint) {
                        var p=Path(); p.move(to:a); p.addLine(to:b)
                        let tint:Color = stock && range.candle
                            ? (scheme == .dark ? .white.opacity(0.8) : .black.opacity(0.66))
                            : stock ? Ink.movement(Decimal((plot.bars.last?.close ?? 0)-(baseline ?? plot.bars.first?.open ?? 0))) : Ink.muted
                        context.stroke(p,with:.color(tint),style:StrokeStyle(lineWidth:stock ? 1 : 0.8,lineCap:.butt))
                    }
                    line(CGPoint(x:point.x,y:stock ? 0 : layout.rect.minY),
                         CGPoint(x:point.x,y:layout.rect.maxY+(stock ? (range.candle ? 4 : 8) : 0)))
                    if stock && range.candle {
                        line(CGPoint(x:layout.rect.minX,y:point.y),CGPoint(x:layout.rect.maxX,y:point.y))
                    }
                    if !(stock && range.candle) {
                        let tint=stock ? Ink.movement(Decimal((plot.bars.last?.close ?? 0)-(baseline ?? plot.bars.first?.open ?? 0))) : Ink.muted
                        context.fill(Path(ellipseIn:CGRect(x:point.x-3,y:point.y-3,width:6,height:6)),with:.color(tint))
                    }
                }
                if !stock {
                    let content=FinancialTooltipContent(bar:bar,plot:plot,range:range,currency:currency)
                    let placement=FinancialTooltipPlacement(plotRect:layout.rect,cursor:point,
                        candle:range.candle,hasNote:content.note != nil)
                    FinancialTooltipView(content:content,columns:placement.columns,scheme:scheme)
                        .frame(width:placement.rect.width,height:placement.rect.height,alignment:.topLeading)
                        .position(x:placement.rect.midX,y:placement.rect.midY)
                }
            }
        }
        .frame(width:size.width,height:size.height,alignment:.topLeading)
    }
}

/// The portfolio value is a total in the chart's display currency. Keep the
/// label explicit and leave currency selection to the surrounding chart.
struct FinancialTooltipContent {
    let date:String
    let title:String
    let value:String
    let details:[(String,String)]
    let note:String?
    init(bar:TrendBar,plot:FinancialPlot,range:FinancialRange,currency:Currency?=nil) {
        let pattern=range == .monthly ? "yyyy-MM" :
            range == .weekly || range == .daily ? "yyyy-MM-dd" :
            range.candle ? "yyyy-MM-dd HH:mm" : range == .minutes5 ? "HH:mm:ss" :
            range == .hour || range == .day ? "HH:mm" : "MM/dd HH:mm"
        let stamp=plot.label(bar.date,pattern:pattern)
        date=range == .weekly ? "周起 "+stamp : stamp
        title=range.candle ? "收盘估值" : "组合估值"
        value=(currency?.mark ?? "")+FinancialPlot.number(bar.close)
        let prefix=currency?.mark ?? ""
        details=range.candle ? [("开",prefix+FinancialPlot.number(bar.open)),("高",prefix+FinancialPlot.number(bar.high)),
                                ("低",prefix+FinancialPlot.number(bar.low))] : []
        if bar.source?.contains("部分估值")==true { note="部分持仓估值" }
        else if bar.valuationInputs?.contains(where:{$0.carried})==true { note="含沿用报价" }
        else { note=nil }
    }
}

/// Constrain the tooltip to the plot and prefer the side away from the cursor.
struct FinancialTooltipPlacement {
    let rect:CGRect
    let columns:Int
    init(plotRect:CGRect,cursor:CGPoint,candle:Bool,hasNote:Bool) {
        let inset:CGFloat=4
        let availableWidth=max(1,plotRect.width-2*inset)
        let width=min(availableWidth,candle ? 246 : 184)
        columns=width>=220 ? 3 : width>=145 ? 2 : 1
        let detailRows=candle ? (3+columns-1)/columns : 0
        let height=min(max(1,plotRect.height-2*inset),52+CGFloat(detailRows)*29+(hasNote ? 15 : 0))
        let left=plotRect.minX+inset, right=plotRect.maxX-inset
        let top=plotRect.minY+inset, bottom=plotRect.maxY-inset
        var x=min(max(left,cursor.x-width/2),max(left,right-width))
        let y=cursor.y>plotRect.midY ? top : max(top,bottom-height)
        // A tall tooltip can cross the midpoint. Keep the cursor visible when possible.
        if cursor.y>=y && cursor.y<=y+height {
            if cursor.x+8+width<=right { x=cursor.x+8 }
            else if cursor.x-8-width>=left { x=cursor.x-8-width }
        }
        rect=CGRect(x:x,y:y,width:width,height:height)
    }
}

private struct FinancialTooltipView:View {
    let content:FinancialTooltipContent
    let columns:Int
    let scheme:ColorScheme
    private var foreground:Color { scheme == .dark ? Color(white:0.94) : Color(white:0.12) }
    private var surface:Color { scheme == .dark ? Color(red:0.19,green:0.20,blue:0.22) : .white }
    var body:some View {
        VStack(alignment:.leading,spacing:3) {
            Text(content.date).font(.system(size:10,weight:.medium)).opacity(0.78)
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(content.title).font(.system(size:10,weight:.medium)).opacity(0.85)
                Spacer(minLength:0)
                Text(content.value).font(.system(size:15,weight:.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.55)
            }
            if !content.details.isEmpty {
                let rows=(content.details.count+columns-1)/columns
                ForEach(0..<rows,id:\.self) { row in
                    HStack(alignment:.top,spacing:4) {
                        ForEach(0..<columns,id:\.self) { col in
                            let index=row*columns+col
                            if index<content.details.count {
                                VStack(alignment:.leading,spacing:0) {
                                    Text(content.details[index].0).font(.system(size:9)).opacity(0.75)
                                    Text(content.details[index].1).font(.system(size:10,weight:.medium).monospacedDigit())
                                        .lineLimit(1).minimumScaleFactor(0.5)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            } else { Color.clear.frame(maxWidth:.infinity) }
                        }
                    }
                }
            }
            if let note=content.note { Text(note).font(.system(size:9)).opacity(0.78) }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal,9).padding(.vertical,7)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(surface,in:RoundedRectangle(cornerRadius:8))
        .overlay(RoundedRectangle(cornerRadius:8)
            .strokeBorder(scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.14),lineWidth:0.8))
        .shadow(color:.black.opacity(scheme == .dark ? 0.28 : 0.12),radius:4,y:2)
        .accessibilityElement(children:.combine)
    }
}
