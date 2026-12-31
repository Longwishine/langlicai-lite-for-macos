import SwiftUI

struct ReturnArtwork:View {
    let title:String
    let rate:String
    var symbol:String?=nil
    var amount:String?=nil
    var cost:String?=nil
    var price:String?=nil
    var rateTitle:String="收益率"
    var amountLabel:String="变动金额"
    var account=false
    var dark=true
    var sample=false
    private var fg:Color { dark ? Color(white:0.95) : Color(red:0.13,green:0.11,blue:0.09) }
    private var muted:Color { fg.opacity(0.58) }
    private var line:some View { Rectangle().fill(fg.opacity(0.17)).frame(height:1) }
    private var tint:Color {
        let t=rate.trimmingCharacters(in:.whitespacesAndNewlines)
        return t.hasPrefix("-") || t.hasPrefix("−") ? Ink.down : Ink.up
    }
    private var background:some View {
        ZStack {
            LinearGradient(colors:dark ? [Color(white:0.05),Color(white:0.035)] :
                [Color(red:0.98,green:0.97,blue:0.95),Color(red:0.93,green:0.90,blue:0.87)],
                startPoint:.top,endPoint:.bottom)
            RadialGradient(colors:[Color(red:0.72,green:0.52,blue:0.30).opacity(dark ? 0.20 : 0.27),.clear],
                           center:UnitPoint(x:0.5,y:0.42),startRadius:10,endRadius:360)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                ArtworkBrandTitle(foreground:fg,secondary:muted)
                Spacer()
                Text(sample ? "示例预览" : stamp).font(.system(size:12)).foregroundStyle(muted)
            }
            line.padding(.top,18)
            Text(symbol ?? title).font(.system(size:account ? 38 : 45,weight:.bold)).padding(.top,30)
            if let symbol, title != symbol { Text(title).font(.system(size:18)).foregroundStyle(muted).padding(.top,5) }
            if account { Text("浪理财 · 个人投资组合看板").font(.system(size:15)).foregroundStyle(muted).padding(.top,5) }
            Spacer(minLength:10)
            GeometryReader { geo in
                ZStack {
                    ForEach(0..<7) { i in
                        Ellipse().stroke(Color(red:0.72,green:0.55,blue:0.34).opacity(0.23),
                                         style:StrokeStyle(lineWidth:1,dash:[5,4]))
                            .frame(width:geo.size.width*CGFloat(0.70+Double(i)*0.045),height:CGFloat(38+i*10))
                            .rotationEffect(.degrees(-12+Double(i)*3))
                    }
                    if let symbol {
                        StockBadge(symbol:symbol,size:240)
                            .overlay(Circle().strokeBorder(Color(red:0.72,green:0.57,blue:0.36).opacity(0.8),lineWidth:2))
                            .shadow(color:.black.opacity(0.28),radius:22,y:12)
                    } else {
                        ArtworkBrandMark(size:180)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(height:315)
            Spacer(minLength:12)
            Text(rateTitle).font(.system(size:16,weight:.semibold)).foregroundStyle(muted)
            Text(rate).font(.system(size:66,weight:.bold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top,5)
            line.padding(.top,15)
            if let amount {
                HStack {
                    Text(amountLabel).foregroundStyle(muted)
                    Spacer()
                    Text(amount).font(.system(size:24,weight:.bold))
                }.font(.system(size:15)).padding(.vertical,12)
                line
            }
            if let cost, let price {
                HStack {
                    priceColumn("持仓均价",cost)
                    Spacer()
                    priceColumn("现价",price)
                }.padding(.vertical,13)
                line
            }
            HStack {
                Text("浪理财 · 个人投资组合看板")
                Spacer()
                Text("行情数据仅供参考")
            }.font(.system(size:11)).foregroundStyle(muted).padding(.top,14)
        }.padding(40).frame(width:540,height:960,alignment:.leading).foregroundStyle(fg).background(background)
    }
    private func priceColumn(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.system(size:14)).foregroundStyle(muted)
            Text(value).font(.system(size:22,weight:.bold))
        }
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
