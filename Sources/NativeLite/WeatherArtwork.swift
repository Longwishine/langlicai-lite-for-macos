import SwiftUI

struct WeatherArtwork:View {
    let title:String
    let score:WeatherScore
    let holdings:Bool
    let positive:Int
    let worst:Double
    let dispersion:Double
    let dark:Bool
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.10) }
    private var muted:Color { fg.opacity(0.55) }
    private var paper:Color { dark ? Color(white:0.055) : Color(red:0.96,green:0.97,blue:0.99) }
    private var card:Color { fg.opacity(0.065) }
    private func pct(_ x:Double) -> String { String(format:"%+.2f%%",x) }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(stamp).font(.system(size:12,weight:.medium)).foregroundStyle(muted)
            }
            line.padding(.top,18)
            Text(title).font(.system(size:34,weight:.bold)).padding(.top,28)
            Text((holdings ? "市值加权" : "等权")+" · \(score.count) 个样本")
                .font(.system(size:15)).foregroundStyle(muted).padding(.top,5)
            Spacer(minLength:12)
            ZStack {
                Circle().fill(RadialGradient(colors:[fg.opacity(0.13),.clear],center:.center,startRadius:10,endRadius:142))
                    .frame(width:275,height:275)
                WeatherGlyph(temperature:score.temperature).frame(width:132,height:132)
            }.frame(maxWidth:.infinity).frame(height:215)
            VStack(spacing:5) {
                Text("\(score.temperature)°").font(.system(size:68,weight:.bold))
                Text(score.title).font(.system(size:22,weight:.semibold)).foregroundStyle(muted)
            }.frame(maxWidth:.infinity)
            Spacer(minLength:20)
            let negative=max(0,score.count-positive)
            HStack {
                Text("上涨或持平  \(positive)").foregroundStyle(Ink.up)
                Spacer()
                Text("下跌  \(negative)").foregroundStyle(negative>0 ? Ink.down : muted)
            }.font(.system(size:14,weight:.bold))
            GeometryReader { geo in
                HStack(spacing:2) {
                    if positive>0 { Ink.up.frame(width:max(0,(geo.size.width-2)*CGFloat(positive)/CGFloat(max(1,score.count)))) }
                    if negative>0 { Ink.down }
                }.clipShape(Capsule())
            }.frame(height:7).padding(.top,9)
            VStack(spacing:10) {
                HStack(spacing:10) {
                    tile(holdings ? "市值加权" : "等权平均",pct(score.average),score.average>=0 ? Ink.up : Ink.down)
                    tile(holdings ? "最弱样本" : "最弱指数",pct(worst),worst>=0 ? Ink.up : Ink.down)
                }
                HStack(spacing:10) {
                    tile("上涨 / 总数","\(positive) / \(score.count)",fg)
                    tile("走势分化",String(format:"%.2f",dispersion),fg)
                }
            }.padding(.top,20)
            Spacer(minLength:20)
            line
            HStack {
                Text("浪理财 · 个人投资组合看板")
                Spacer()
                Text("按当前可用行情计算")
            }.font(.system(size:11)).foregroundStyle(muted).padding(.top,14)
        }.padding(36).frame(width:540,height:960,alignment:.leading).foregroundStyle(fg)
            .background(LinearGradient(colors:[paper,dark ? Color(white:0.025) : Color(white:0.94)],startPoint:.top,endPoint:.bottom))
    }
    private var line:some View { Rectangle().fill(fg.opacity(0.15)).frame(height:1) }
    private func tile(_ name:String,_ value:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(name).font(.system(size:14)).foregroundStyle(muted)
            Text(value).font(.system(size:26,weight:.bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(card,in:RoundedRectangle(cornerRadius:14))
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
