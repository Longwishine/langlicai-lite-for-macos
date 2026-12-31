import SwiftUI

struct IndexShareArtwork:View {
    let index:MarketIndex
    let bars:[TrendBar]
    let period:String
    let dark:Bool
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.57) }
    private var change:Double { Double(index.change) ?? 0 }
    private var tint:Color { change>=0 ? Ink.up : Ink.down }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(stamp).font(.system(size:12)).foregroundStyle(muted)
            }
            Rectangle().fill(fg.opacity(0.15)).frame(height:1)
            HStack(spacing:9) {
                IndexFlag(code:IndexPresentation.flag(index.id))
                Text(index.name).font(.system(size:30,weight:.bold))
            }
            Text(IndexPresentation.value(index.value)).font(.system(size:48,weight:.bold))
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(IndexPresentation.change(index.change)).font(.system(size:24,weight:.bold)).foregroundStyle(tint)
            Text(["today":"全天","five":"5日","day":"日K","week":"周K","month":"月K"][period] ?? period)
                .font(.system(size:15)).foregroundStyle(muted)
            if !bars.isEmpty {
                TrendArtworkPlot(bars:bars,rate:1,candles:["day","week","month"].contains(period),tint:tint,showAmounts:true)
                    .frame(height:330)
            }
            WorldMap(indices:[index]).frame(height:175)
            Spacer(minLength:0)
            Rectangle().fill(fg.opacity(0.15)).frame(height:1)
            Text("浪理财 · 行情数据仅供参考").font(.system(size:12)).foregroundStyle(muted)
        }.padding(36).frame(width:540,height:960,alignment:.leading).foregroundStyle(fg)
            .background(dark ? Color(white:0.055) : Color(red:0.96,green:0.97,blue:0.99))
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
