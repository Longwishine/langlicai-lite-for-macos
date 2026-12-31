import SwiftUI

private struct FinancialPlotInput:Equatable {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    let rate:Double
    let stock:Bool
    func make() -> FinancialPlot {
        FinancialPlot(bars:bars,range:range,markets:markets,rate:rate,stock:stock)
    }
}
private struct CachedFinancialPlot {
    let input:FinancialPlotInput
    let plot:FinancialPlot
}

struct PortfolioFinancialChart:View {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    let rate:Double
    let cost:Double?
    let baseline:Double?
    @State private var selected:TrendBar?
    var body:some View {
        FinancialChart(bars:bars,range:range,markets:markets,rate:rate,cost:cost,
                       baseline:baseline,selected:$selected)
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
            let lo=plot.bars.map(\.low).min() ?? 0, hi=plot.bars.map(\.high).max() ?? 0
            let validBase=baseline.flatMap {$0.isFinite && $0>0 ? $0 : nil}
            lower=plot.range.candle ? lo : min(lo,validBase ?? lo)
            upper=plot.range.candle ? hi : max(hi,validBase ?? hi)
            rect=CGRect(x:plot.range.candle ? 0 : 4,y:plot.range.candle ? 7 : 4,
                        width:max(1,size.width-(plot.range.candle ? 0 : 8)),
                        height:max(1,size.height-(plot.range.candle ? 29 : 8)))
        } else {
            lower=plot.lower; upper=plot.upper
            let labels=(0...2).map { Self.number(plot.upper-(plot.upper-plot.lower)*Double($0)/2) }
            let axis=min(size.width*0.38,CGFloat(labels.map(\.count).max() ?? 8)*5.1+4)
            rect=CGRect(x:4.7,y:11,width:max(1,size.width-axis-9.7),height:max(1,size.height-37))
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

/// Draws the same fixed time slots, gutters, candles and cursor in compact and full layouts.
struct FinancialChart:View {
    let bars:[TrendBar]
    let range:FinancialRange
    let markets:Set<Currency>
    var rate:Double=1
    var cost:Double?=nil
    var baseline:Double?=nil
    var stock:Bool=false
    @Binding var selected:TrendBar?
    @Environment(\.colorScheme) private var scheme
    @State private var cached:CachedFinancialPlot?
    @State private var cursor=FinancialCursorState()

    private var sessionBaseline:Double? {
        guard range == .day, let baseline, baseline.isFinite, baseline>0 else { return nil }
        return baseline
    }
    private func tone(_ value:Double) -> Color {
        value>0 ? Ink.up : value<0 ? Ink.down : Ink.text
    }
    private func select(_ point:CGPoint,layout:FinancialLayout,plot:FinancialPlot) {
        guard layout.rect.contains(point), let i=plot.nearest(layout.fraction(point.x)) else { return }
        if selected?.date != plot.bars[i].date { selected=plot.bars[i] }
    }
    var body:some View {
        let input=FinancialPlotInput(bars:bars,range:range,markets:markets,rate:rate,stock:stock)
        let plot=cached?.input == input ? cached!.plot : input.make()
        GeometryReader { geo in
            let layout=FinancialLayout(size:geo.size,plot:plot,stock:stock,baseline:sessionBaseline)
            Canvas { context,size in
                guard !plot.bars.isEmpty else { return }
                draw(context:context,size:size,plot:plot,layout:layout)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    if !cursor.isPinned && !cursor.dragging { select(point,layout:layout,plot:plot) }
                case .ended:
                    if !cursor.isPinned && !cursor.dragging { selected=nil }
                }
            }
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                guard layout.rect.contains(tap.location),let i=plot.nearest(layout.fraction(tap.location.x)) else { return }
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
                text(FinancialLayout.number(n),at:CGPoint(x:size.width,y:y),anchor:.trailing,size:9.9)
            }
        }
        if stock && range.candle {
            if let first=plot.bars.first, let last=plot.bars.last {
                let pattern=range.minuteKey==nil ? "yyyy-MM-dd" : "MM-dd HH:mm"
                text(plot.label(first.date,pattern:pattern),at:CGPoint(x:0,y:size.height-2),anchor:.bottomLeading,size:9.4)
                if plot.bars.count>1 {
                    text(plot.label(last.date,pattern:pattern),at:CGPoint(x:size.width,y:size.height-2),anchor:.bottomTrailing,size:9.4)
                }
            }
        } else if !stock {
            let dates:[Date]
            if range.candle {
                dates=plot.slots
            } else if range == .fiveDays, let middle=plot.nearest(0.5) {
                // Five-day X positions compress closed sessions. Label the actual
                // observation at the midpoint of that projection.
                dates=[plot.start,plot.bars[middle].date,plot.end]
            } else {
                dates=[plot.start,plot.start.addingTimeInterval(plot.end.timeIntervalSince(plot.start)/2),plot.end]
            }
            let pattern=range == .minutes5 ? "HH:mm:ss" : range == .fiveDays ? "MM/dd HH:mm" :
                range == .monthly ? "yyyy-MM" : range.candle ? "MM/dd" : "HH:mm"
            if let first=dates.first, let last=dates.last {
                let y=size.height-6
                text(plot.label(first,pattern:pattern),at:CGPoint(x:0,y:y),anchor:.bottomLeading,size:9.8)
                if dates.count>1 {
                    text(plot.label(last,pattern:pattern),at:CGPoint(x:r.maxX,y:y),anchor:.bottomTrailing,size:9.8)
                }
                if dates.count>2 && r.width>210 {
                    let i=dates.count/2
                    let x=range.candle ? layout.x((Double(i)+0.5)/Double(dates.count)) : r.midX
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
            let step=r.width/CGFloat(max(1,plot.slots.count))
            let width=stock ? min(11.25,max(1,step*0.70)) : min(11.3,max(0.5,step*0.64))
            for (i,b) in plot.bars.enumerated() {
                let color=tone(b.close-b.open), xx=x(i)
                line(CGPoint(x:xx,y:y(b.high)),CGPoint(x:xx,y:y(b.low)),color,width:stock ? 0.7 : 0.9)
                let top=min(y(b.open),y(b.close)), bottom=max(y(b.open),y(b.close))
                let body=CGRect(x:xx-width/2,y:top,width:width,height:max(stock ? 0.5 : 1.3,bottom-top))
                context.fill(Path(roundedRect:body,cornerRadius:stock ? 0 : 0.5),with:.color(color))
            }
        } else {
            let color=tone((plot.bars.last?.close ?? 0)-(sessionBaseline ?? plot.bars.first?.open ?? 0))
            var segment=Path(), firstX:CGFloat=0, lastX:CGFloat=0
            func finish() {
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
                    segment=Path(); segment.move(to:p); firstX=p.x
                } else { segment.addLine(to:p) }
                lastX=p.x
            }
            finish()
            if let b=plot.bars.last {
                let p=CGPoint(x:x(plot.bars.count-1),y:y(b.close))
                if !stock { context.fill(Path(ellipseIn:CGRect(x:p.x-4.7,y:p.y-4.7,width:9.4,height:9.4)),with:.color(color.opacity(0.25))) }
                let radius:CGFloat=stock ? 2.8 : 2.5
                context.fill(Path(ellipseIn:CGRect(x:p.x-radius,y:p.y-radius,width:radius*2,height:radius*2)),with:.color(color))
            }
        }
        if let selected, let i=plot.nearest(to:selected.date) {
            let b=plot.bars[i], xx=x(i), yy=y(b.close)
            line(CGPoint(x:xx,y:r.minY),CGPoint(x:xx,y:r.maxY),Ink.muted,width:0.8)
            if stock && range.candle { line(CGPoint(x:r.minX,y:yy),CGPoint(x:r.maxX,y:yy),Ink.muted,width:0.8) }
            if !stock {
                let date=plot.label(b.date,pattern:range.candle ? "yyyy-MM-dd" : "MM/dd HH:mm")
                let value=range.candle ? "\(date)  收 \(FinancialLayout.number(b.close))" : "\(date)  \(FinancialLayout.number(b.close))"
                let carried=b.valuationInputs?.filter(\.carried).map(\.observedAt).min()
                let detail=range.candle ? "开 \(FinancialLayout.number(b.open))  高 \(FinancialLayout.number(b.high))  低 \(FinancialLayout.number(b.low))" :
                    carried.map {"继承来源最早 "+plot.label($0,pattern:"MM/dd HH:mm")}
                let labelWidth=min(size.width-8,max(110,CGFloat(max(value.count,detail?.count ?? 0))*5.8+18))
                let labelHeight:CGFloat=detail == nil ? 24 : 39
                let lx=min(max(4,xx-labelWidth/2),max(4,size.width-labelWidth-4))
                let ly=yy>r.midY ? r.minY : r.maxY-labelHeight
                let box=CGRect(x:lx,y:ly,width:labelWidth,height:labelHeight)
                context.fill(Path(roundedRect:box,cornerRadius:7),with:.color(Ink.text))
                text(value,at:CGPoint(x:lx+9,y:ly+6),anchor:.topLeading,color:scheme == .dark ? .black : .white,size:10.3)
                if let detail { text(detail,at:CGPoint(x:lx+9,y:ly+22),anchor:.topLeading,color:scheme == .dark ? .black : .white,size:9.8) }
            }
        }
    }
}
