import SwiftUI

// Proposed native-specific layout. No matching standalone Android index-detail
// export was found. Keep the map and chart from the existing native feature.
struct IndexShareArtwork:View {
    let index:MarketIndex
    let bars:[TrendBar]
    let period:String
    let dark:Bool
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.57) }
    private var change:Double { Double(index.change) ?? 0 }
    private var tint:Color { change>0 ? Ink.up : change<0 ? Ink.down : muted }
    var body:some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in ShareCanvas.background(c,dark:dark) }
                .frame(width:540,height:960)
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(ShareCanvas.stamp()).font(.system(size:12)).foregroundStyle(muted)
            }.frame(width:468,height:30).position(x:270,y:59)
            Rectangle().fill(muted.opacity(0.3)).frame(width:468,height:0.75).position(x:270,y:89)
            HStack(spacing:8) {
                IndexFlag(code:IndexPresentation.flag(index.id))
                Text(index.name).font(.system(size:22,weight:.bold)).foregroundStyle(fg)
                Spacer()
            }.frame(width:468,height:30).position(x:270,y:116)
            Text(IndexPresentation.value(index.value)).font(.system(size:58,weight:.medium))
                .foregroundStyle(fg).lineLimit(1).minimumScaleFactor(0.5)
                .frame(width:468,height:70,alignment:.leading).position(x:270,y:182)
            HStack {
                Text(IndexPresentation.change(index.change)).font(.system(size:22,weight:.medium)).foregroundStyle(tint)
                Spacer()
                Text(["today":"全天","five":"5日","day":"日 K","week":"周 K","month":"月 K"][period] ?? period)
                    .font(.system(size:12)).foregroundStyle(muted)
            }.frame(width:468,height:26).position(x:270,y:230)
            if !bars.isEmpty {
                let range:FinancialRange=period=="day" ? .daily : period=="week" ? .weekly : period=="month" ? .monthly : period=="five" ? .fiveDays : .day
                let plot=FinancialPlot(bars:bars,range:range,markets:[.usd])
                TrendArtworkPlot(plot:plot,candles:range.candle,tint:tint,showAmounts:true,dark:dark)
                    .frame(width:468,height:460).position(x:270,y:492)
            }
            WorldMap(indices:[index]).frame(width:468,height:160).position(x:270,y:802)
            Rectangle().fill(muted.opacity(0.3)).frame(width:468,height:0.75).position(x:270,y:866)
            Text("浪理财 · 个人投资组合看板").font(.system(size:11)).foregroundStyle(muted)
                .frame(width:468,alignment:.leading).position(x:270,y:898)
            Text("行情数据仅供参考").font(.system(size:11)).foregroundStyle(muted)
                .frame(width:468,alignment:.trailing).position(x:270,y:898)
        }.frame(width:540,height:960).clipped()
    }
}
