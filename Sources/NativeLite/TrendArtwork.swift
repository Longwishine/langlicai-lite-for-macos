import SwiftUI

struct TrendArtwork:View {
    let bars:[TrendBar]
    let range:String
    let rate:Double
    let currency:Currency
    let showAmounts:Bool
    let dark:Bool
    var sample:Bool=false
    private var first:Double { (bars.first?.open ?? 0)*rate }
    private var last:Double { (bars.last?.close ?? 0)*rate }
    private var relative:Decimal { first == 0 ? 0 : Decimal((last-first)/abs(first)*100) }
    private var tint:Color { last >= first ? Ink.up : Ink.down }
    private var paper:Color { dark ? Color(white:0.055) : Color(red:0.96,green:0.97,blue:0.99) }
    private var fg:Color { dark ? Color(white:0.96) : Color(white:0.09) }
    private var muted:Color { fg.opacity(0.55) }
    private var percentText:String {
        guard first != 0 else { return "—" }
        return (relative>0 ? "+" : "")+String(format:"%.2f%%",NSDecimalNumber(decimal:relative).doubleValue)
    }
    private var latestText:String {
        showAmounts ? money(Decimal(last),currency) : percentText
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(stamp(Date(),"yyyy.MM.dd  HH:mm")).font(.system(size:12,weight:.medium)).foregroundStyle(muted)
            }
            HStack(spacing:8) {
                Image(systemName:"chart.line.uptrend.xyaxis")
                Text(sample ? "持仓组合表现 · 示例" : "持仓组合表现")
            }.font(.system(size:18,weight:.bold)).padding(.top,26)
            Text(range).font(.system(size:13)).foregroundStyle(muted).padding(.top,12)
            Text(latestText).font(.system(size:48,weight:.bold)).foregroundStyle(showAmounts ? fg : tint)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top,12)
            if showAmounts {
                Text((last-first>=0 ? "+" : "")+money(Decimal(last-first),currency)+"  ("+percentText+")")
                    .font(.system(size:18,weight:.semibold)).foregroundStyle(tint).padding(.top,5)
            } else {
                Text("相对区间起点涨跌").font(.system(size:14)).foregroundStyle(muted).padding(.top,6)
            }
            Spacer(minLength:24)
            TrendArtworkPlot(bars:bars,rate:rate,candles:["日K","周K","月K"].contains(range),tint:tint,showAmounts:showAmounts)
                .frame(height:500)
            HStack {
                if let start=bars.first?.date, let end=bars.last?.date {
                    Text(stamp(start,["日K","周K","月K","5日"].contains(range) ? "MM/dd" : "HH:mm"))
                    Spacer()
                    Text(stamp(end,["日K","周K","月K","5日"].contains(range) ? "MM/dd" : "HH:mm"))
                }
            }.font(.system(size:13)).foregroundStyle(muted).padding(.top,10)
            Spacer(minLength:20)
            Rectangle().fill(fg.opacity(0.17)).frame(height:1)
            HStack {
                Text("浪理财 · 个人投资组合看板")
                Spacer()
                Text("当前持仓重算")
            }.font(.system(size:12)).foregroundStyle(muted).padding(.top,13)
        }.padding(36).frame(width:540,height:960,alignment:.leading).foregroundStyle(fg)
            .background(LinearGradient(colors:[paper,dark ? Color(white:0.025) : Color(white:0.94)],startPoint:.top,endPoint:.bottom))
    }
    private func stamp(_ date:Date,_ format:String) -> String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat=format
        return f.string(from:date)
    }
}

struct TrendArtworkPlot:View {
    let bars:[TrendBar]
    let rate:Double
    let candles:Bool
    let tint:Color
    let showAmounts:Bool
    var body:some View {
        Canvas { context,size in
            guard !bars.isEmpty, rate.isFinite, rate>0, size.width>0, size.height>0 else { return }
            let low=(bars.map(\.low).min() ?? 0)*rate
            let high=(bars.map(\.high).max() ?? 0)*rate
            let span=max(high-low,abs(high)*0.000002,0.00001)
            let floor=low-span*0.12, ceil=high+span*0.12
            func y(_ value:Double) -> CGFloat { size.height*(1-(value*rate-floor)/(ceil-floor)) }
            func x(_ i:Int) -> CGFloat { size.width*CGFloat(i)/CGFloat(max(1,bars.count-1)) }
            let baseline=y(bars[0].open)
            var base=Path()
            base.move(to:CGPoint(x:0,y:baseline)); base.addLine(to:CGPoint(x:size.width,y:baseline))
            context.stroke(base,with:.color(.gray.opacity(0.45)),style:StrokeStyle(lineWidth:1,dash:[5,5]))
            if candles {
                let width=max(2,min(9,size.width/CGFloat(bars.count)*0.58))
                for (i,b) in bars.enumerated() {
                    let color=b.close>=b.open ? Ink.up : Ink.down
                    var wick=Path()
                    wick.move(to:CGPoint(x:x(i),y:y(b.high))); wick.addLine(to:CGPoint(x:x(i),y:y(b.low)))
                    context.stroke(wick,with:.color(color),lineWidth:1.2)
                    let top=min(y(b.open),y(b.close)), bottom=max(y(b.open),y(b.close))
                    let rect=CGRect(x:x(i)-width/2,y:top,width:width,height:max(2,bottom-top))
                    context.fill(Path(roundedRect:rect,cornerRadius:1),with:.color(color))
                }
            } else {
                var path=Path()
                for (i,b) in bars.enumerated() {
                    let point=CGPoint(x:x(i),y:y(b.close))
                    if i==0 { path.move(to:point) } else { path.addLine(to:point) }
                }
                var fill=path
                fill.addLine(to:CGPoint(x:x(bars.count-1),y:size.height))
                fill.addLine(to:CGPoint(x:0,y:size.height)); fill.closeSubpath()
                context.fill(fill,with:.linearGradient(Gradient(colors:[tint.opacity(0.28),tint.opacity(0.01)]),
                                                       startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                context.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round))
                let point=CGPoint(x:x(bars.count-1),y:y(bars[bars.count-1].close))
                context.fill(Path(ellipseIn:CGRect(x:point.x-4,y:point.y-4,width:8,height:8)),with:.color(tint))
            }
        }
    }
}
