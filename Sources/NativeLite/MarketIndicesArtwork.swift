import SwiftUI

enum MarketShareData {
    static func scopeLabel(_ scope:String) -> String { scope=="其他" ? "澳洲" : scope }
    static func weatherItems(_ indices:[MarketIndex],liveOnly:Bool,fetched:Date?,now:Date) -> [MarketIndex] {
        guard liveOnly else { return indices }
        return indices.filter {
            guard let date=$0.fetchedAt ?? fetched else { return false }
            let age=now.timeIntervalSince(date)
            return age>=0 && age<=120 && $0.status.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()=="open"
        }
    }
    static func sign(_ change:String) -> Int? {
        guard let n=Double(change), n.isFinite else { return nil }
        return n>0 ? 1 : n<0 ? -1 : 0
    }
    static func scale(count:Int) -> CGFloat {
        let rows=(max(0,count)+2)/3
        let height=CGFloat(450+rows*114)
        return min(2,sqrt(16_000_000/(600*height)),16000/height)
    }
}

struct MarketIndicesArtwork:View {
    let items:[MarketIndex]
    let dark:Bool
    var fetched:Date? = nil
    var favorites:Set<String> = []
    var bars:[String:[TrendBar]] = [:]
    var scope="全部"
    var liveOnly=false
    var allIndices:[MarketIndex]?=nil
    var generated=Date()
    var exportScale:CGFloat { MarketShareData.scale(count:items.count) }
    private var fg:Color { dark ? Color(red:0.957,green:0.953,blue:0.941) : Color(red:0.078,green:0.090,blue:0.114) }
    private var muted:Color { dark ? Color(white:0.67) : Color(red:0.39,green:0.42,blue:0.48) }
    private var up:Color { dark ? Color(red:0.44,green:0.81,blue:0.60) : Color(red:0.07,green:0.54,blue:0.31) }
    private var down:Color { dark ? Color(red:0.93,green:0.48,blue:0.45) : Color(red:0.81,green:0.23,blue:0.21) }
    private var flat:Color { dark ? Color(white:0.45) : Color(white:0.58) }
    private var card:Color { dark ? Color(red:0.125,green:0.125,blue:0.133) : .white }
    private func sparkline(_ item:MarketIndex) -> some View {
        Canvas { c,size in
            let values=(bars[item.id] ?? []).map(\.close).filter(\.isFinite)
            let tint=sign(item)>0 ? up : sign(item)<0 ? down : muted
            let low=values.min() ?? 0, high=values.max() ?? 0
            let span=high-low>0.000001 ? high-low : max(1,low*0.002)
            if values.count>1 {
                var path=Path(), end=CGPoint.zero
                for (i,v) in values.enumerated() {
                    end=CGPoint(x:CGFloat(i)/CGFloat(values.count-1)*max(0,size.width-3),
                                y:2+CGFloat((high-v)/span)*max(0,size.height-4))
                    if i==0 { path.move(to:end) } else { path.addLine(to:end) }
                }
                var area=path
                area.addLine(to:CGPoint(x:end.x,y:size.height)); area.addLine(to:CGPoint(x:0,y:size.height)); area.closeSubpath()
                c.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.24),tint.opacity(0.01)]),
                                                startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                c.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:1.3,lineCap:.round,lineJoin:.round))
                c.fill(Path(ellipseIn:CGRect(x:end.x-2,y:end.y-2,width:4,height:4)),with:.color(tint))
            } else {
                var line=Path()
                line.move(to:CGPoint(x:0,y:size.height*0.5)); line.addLine(to:CGPoint(x:size.width,y:size.height*0.5))
                c.stroke(line,with:.color(muted.opacity(0.3)),style:StrokeStyle(lineWidth:0.7,dash:[3,3]))
            }
        }
    }
    private static func date(_ d:Date) -> String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="MM-dd HH:mm"
        return f.string(from:d)
    }
    private func sign(_ i:MarketIndex) -> Int {
        MarketShareData.sign(i.change) ?? 0
    }
    private func surface(_ radius:CGFloat) -> some ViewModifier { MarketShareSurface(dark:dark,radius:radius) }
    private var weather:WeatherScore? {
        let source=MarketShareData.weatherItems(allIndices ?? items,liveOnly:liveOnly,fetched:fetched,now:generated)
        let values=source.compactMap { i in Double(i.change).map { ($0,1.0) } }
        return WeatherScore.calculate(values,holdings:false)
    }
    private var header:some View {
        HStack(spacing:10) {
            ArtworkBrandMark(size:32)
            VStack(alignment:.leading,spacing:1) {
                Text("环球市场").font(.system(size:17,weight:.bold))
                let scopeName=MarketShareData.scopeLabel(scope)
                let basis=liveOnly ? "交易中" : "最近交易日"
                let time=fetched.map { Self.date($0) } ?? "等待刷新"
                Text(scopeName+"  ·  "+basis+"  ·  "+time)
                    .font(.system(size:10)).foregroundStyle(muted)
            }
            Spacer(minLength:0)
            weatherCard
        }.padding(.top,24)
    }
    private var weatherCard:some View {
        Group {
            if let weather {
                HStack(spacing:6) {
                    WeatherGlyph(temperature:weather.temperature).frame(width:26,height:26)
                    Text("\(weather.temperature)°").font(.system(size:20,weight:.medium))
                    VStack(alignment:.trailing,spacing:1) {
                        Text(weather.title).font(.system(size:10,weight:.bold))
                        Text("全球 · \(weather.count) 指数").font(.system(size:8)).foregroundStyle(muted)
                    }
                }
            } else { Text("全球天气 · 暂无样本").font(.system(size:9.5)).foregroundStyle(muted) }
        }.frame(width:170,height:41).modifier(surface(10))
    }
    private var breadth:some View {
        let upCount=items.filter {sign($0)>0}.count
        let flatCount=items.filter {MarketShareData.sign($0.change)==0}.count
        let downCount=items.filter {sign($0)<0}.count
        let total=max(1,upCount+flatCount+downCount)
        return VStack(alignment:.leading,spacing:8) {
            GeometryReader { g in
                HStack(spacing:2) {
                    ForEach(Array([(upCount,up),(flatCount,flat),(downCount,down)].enumerated()),id:\.offset) { _,pair in
                        if pair.0>0 {
                            let width=max(2,g.size.width*CGFloat(pair.0)/CGFloat(total)-2)
                            Capsule().fill(pair.1).frame(width:width)
                        }
                    }
                }
            }.frame(height:5).padding(.top,18)
            HStack(spacing:14) {
                Text("上涨 \(upCount)").foregroundStyle(up)
                Text("持平 \(flatCount)").foregroundStyle(muted)
                Text("下跌 \(downCount)").foregroundStyle(down)
                Spacer()
                Text("共 \(items.count) 个指数").foregroundStyle(muted)
            }.font(.system(size:10,weight:.semibold))
        }
    }
    private func tile(_ item:MarketIndex) -> some View {
        let direction=sign(item)
        let moveColor=direction>0 ? up : direction<0 ? down : muted
        let location=item.location ?? IndexPresentation.location(item.id)
        let status=IndexPresentation.status(item.status,fetched:item.fetchedAt ?? fetched,now:generated)
        let subtitle=[location,status].filter {!$0.isEmpty}.joined(separator:" · ")
        return VStack(alignment:.leading,spacing:4) {
            HStack(spacing:4) {
                if !IndexPresentation.flag(item.id).isEmpty {
                    IndexFlag(code:IndexPresentation.flag(item.id),width:15)
                }
                Text(item.name).font(.system(size:10.5,weight:.semibold)).lineLimit(1)
                Spacer(minLength:0)
                if favorites.contains(item.id) { Text("★").font(.system(size:10)).foregroundStyle(.orange) }
            }
            HStack(spacing:3) {
                Text(IndexPresentation.value(item.value)).font(.system(size:13,weight:.medium))
                    .lineLimit(1).minimumScaleFactor(0.55)
                Spacer(minLength:0)
                Text(IndexPresentation.change(item.change)).font(.system(size:8,weight:.medium))
                    .foregroundStyle(moveColor).padding(.horizontal,4).padding(.vertical,2)
                    .background(moveColor.opacity(0.12),in:RoundedRectangle(cornerRadius:4))
            }
            sparkline(item).frame(height:24).padding(.top,12)
            Text(subtitle).font(.system(size:8)).foregroundStyle(muted).lineLimit(1)
        }.padding(11).frame(maxWidth:.infinity,minHeight:106,alignment:.topLeading).modifier(surface(10))
    }
    private var grid:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) {
            ForEach(items,id:\.id) { item in tile(item) }
        }
    }
    private var footer:some View {
        VStack(spacing:0) {
            Rectangle().fill(muted.opacity(0.18)).frame(height:1).padding(.top,20)
            HStack {
                HStack(spacing:5) {
                    ShareWatchlistBadge(kind:.market,dark:dark).frame(width:13,height:13)
                    watchlistTitle("MarketIndex Watchlist").font(.system(size:10,weight:.bold))
                }
                Spacer()
                Text("行情数据仅供参考 · 可能存在延迟")
            }.font(.system(size:10)).foregroundStyle(muted).padding(.vertical,20)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            header
            breadth.padding(.top,0)
            WorldMap(indices:items,height:174).padding(8).modifier(surface(12)).padding(.top,12)
            grid.padding(.top,17)
            footer
        }.padding(.horizontal,24).frame(width:600,alignment:.leading).foregroundStyle(fg)
            .background(LinearGradient(colors:dark ? [Color(red:0.05,green:0.055,blue:0.06),Color(white:0.045)] :
                [Color(red:0.98,green:0.984,blue:0.992),Color(red:0.93,green:0.945,blue:0.965)],startPoint:.top,endPoint:.bottom))
    }
}
private struct MarketShareSurface:ViewModifier {
    let dark:Bool
    let radius:CGFloat
    func body(content:Content) -> some View {
        content.background(card,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(dark ? Color.white.opacity(0.17) : Color.gray.opacity(0.23),lineWidth:0.65))
    }
    private var card:Color { dark ? Color(white:0.125) : .white }
}
