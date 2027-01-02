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
        let height=CGFloat(800+rows*212+max(0,rows-1)*16)/2
        return min(2,sqrt(16_000_000/(600*height)),16000/height)
    }
}


struct MarketIndicesArtwork:View {
    let items:[MarketIndex]
    let dark:Bool
    var fetched:Date? = nil
    var favorites:Set<String> = []
    var bars:[String:[TrendBar]] = [:]
    var previous:[String:Double] = [:]
    var scope="全部"
    var liveOnly=false
    var allIndices:[MarketIndex]?=nil
    var generated=Date()

    private let width:CGFloat=1200
    private let tileW:CGFloat=(1104-32)/3
    private var rows:Int { (items.count+2)/3 }
    private var gridBottom:CGFloat { 692+CGFloat(rows)*212+CGFloat(max(0,rows-1))*16 }
    private var height:CGFloat { gridBottom+108 }
    var exportScale:CGFloat { MarketShareData.scale(count:items.count) }
    private var white:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var muted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var up:UInt32 { dark ? 0x70ce98 : 0x138a50 }
    private var down:UInt32 { dark ? 0xec7a74 : 0xce3a35 }
    private var flat:UInt32 { dark ? 0x6e727c : 0x8e96a2 }
    private var weather:WeatherScore? {
        let source=MarketShareData.weatherItems(allIndices ?? items,liveOnly:liveOnly,fetched:fetched,now:generated)
        return WeatherScore.calculate(source.compactMap { i in Double(i.change).map { ($0,1.0) } },holdings:false)
    }
    private func sign(_ i:MarketIndex) -> Int { MarketShareData.sign(i.change) ?? 0 }
    private func tint(_ i:MarketIndex) -> UInt32 { sign(i)>0 ? up : sign(i)<0 ? down : muted }
    private func tile(_ i:Int) -> CGRect {
        CGRect(x:48+CGFloat(i%3)*(tileW+16),y:692+CGFloat(i/3)*228,width:tileW,height:212)
    }
    private static func date(_ d:Date) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"zh_CN"); f.dateFormat="MM-dd HH:mm"
        return f.string(from:d)
    }
    private func spark(_ c:CGContext,_ item:MarketIndex,_ rect:CGRect) {
        let values=(bars[item.id] ?? []).map(\.close).filter(\.isFinite)
        guard values.count>1 else {
            c.saveGState(); c.setStrokeColor(ShareCanvas.color(dark ? 0xffffff : 0x000000,dark ? 0.133 : 0.10))
            c.setLineWidth(1.4); c.setLineDash(phase:0,lengths:[6,6])
            c.move(to:CGPoint(x:rect.minX,y:rect.midY)); c.addLine(to:CGPoint(x:rect.maxX,y:rect.midY)); c.strokePath()
            c.restoreGState(); return
        }
        let reference=IndexSeries.previousClose(previous[item.id])
        let low=min(values.min() ?? 0,reference ?? .greatestFiniteMagnitude)
        let high=max(values.max() ?? 0,reference ?? 0)
        let span=high-low>0.000001 ? high-low : max(1,low*0.002)
        if let reference {
            let y=rect.minY+4+CGFloat((high-reference)/span)*(rect.height-8)
            c.saveGState(); c.setStrokeColor(ShareCanvas.color(dark ? 0xa0a6b0 : 0x949ca8,dark ? 0.27 : 0.40))
            c.setLineWidth(1.4); c.setLineDash(phase:0,lengths:[5,5])
            c.move(to:CGPoint(x:rect.minX,y:y)); c.addLine(to:CGPoint(x:rect.maxX-6,y:y)); c.strokePath(); c.restoreGState()
        }
        let path=CGMutablePath()
        var end=CGPoint.zero
        for (index,v) in values.enumerated() {
            end=CGPoint(x:rect.minX+(rect.width-6)*CGFloat(index)/CGFloat(values.count-1),
                        y:rect.minY+4+CGFloat((high-v)/span)*(rect.height-8))
            if index==0 { path.move(to:end) } else { path.addLine(to:end) }
        }
        let area=path.mutableCopy()!
        area.addLine(to:CGPoint(x:end.x,y:rect.maxY)); area.addLine(to:CGPoint(x:rect.minX,y:rect.maxY)); area.closeSubpath()
        c.saveGState(); c.addPath(area); c.clip()
        ShareCanvas.gradient(c,rect,[ShareCanvas.color(tint(item),dark ? 62/255.0 : 42/255.0),ShareCanvas.color(tint(item),0)],
                             CGPoint(x:0,y:rect.minY),CGPoint(x:0,y:rect.maxY))
        c.restoreGState()
        c.addPath(path); c.setStrokeColor(ShareCanvas.color(tint(item))); c.setLineWidth(2.6)
        c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
        c.setFillColor(ShareCanvas.color(tint(item))); c.fillEllipse(in:CGRect(x:end.x-4,y:end.y-4,width:8,height:8))
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,width:width,height:height,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=1104) {
                    ShareCanvas.text(c,s,x,y,size,color,bold:bold,align:align,maxWidth:max)
                }
                t("环球市场",132,82,34,white,true,0,660)
                let label=MarketShareData.scopeLabel(scope)
                t("\(label)  ·  \(liveOnly ? "交易中" : "最近交易日")  ·  \(fetched.map(Self.date) ?? "等待刷新")",132,118,20,muted,false,0,650)
                let weatherRect=CGRect(x:812,y:44,width:340,height:82)
                ShareCanvas.card(c,weatherRect,20,dark)
                if let weather {
                    ShareCanvas.number(c,"\(weather.temperature)°",896,99,40,white,maxWidth:100)
                    t(weather.title,1132,81,20,white,true,1,130)
                    t("全球 · \(weather.count) 指数",1132,110,16,muted,false,1,130)
                } else { t("全球天气 · 暂无样本",982,92,19,muted,false,0.5) }
                let upCount=items.filter { sign($0)>0 }.count, flatCount=items.filter { MarketShareData.sign($0.change)==0 }.count
                let downCount=items.filter { sign($0)<0 }.count, total=max(1,upCount+flatCount+downCount)
                var x:CGFloat=48
                for (count,color) in [(upCount,up),(flatCount,flat),(downCount,down)] where count>0 {
                    let w=1104*CGFloat(count)/CGFloat(total)
                    c.setFillColor(ShareCanvas.color(color))
                    c.addPath(CGPath(roundedRect:CGRect(x:x,y:166,width:max(4,w-4),height:10),cornerWidth:5,cornerHeight:5,transform:nil))
                    c.fillPath(); x+=w
                }
                t("上涨 \(upCount)",48,208,20,up,true); t("持平 \(flatCount)",180,208,20,muted)
                t("下跌 \(downCount)",308,208,20,down,true); t("共 \(items.count) 个指数",1152,208,20,muted,false,1)
                ShareCanvas.card(c,CGRect(x:48,y:240,width:1104,height:380),24,dark)
                for (i,item) in items.enumerated() {
                    let r=tile(i), l=r.minX, y=r.minY
                    ShareCanvas.card(c,r,20,dark)
                    let hasFlag = !IndexPresentation.flag(item.id).isEmpty
                    let nameX=l+(hasFlag ? 62 : 22)
                    t(item.name,nameX,y+40,21,white,true,0,r.maxX-44-nameX)
                    if favorites.contains(item.id) { t("★",r.maxX-22,y+40,20,dark ? 0xe7bc96 : 0x8a653e,false,1) }
                    t(item.value.isEmpty ? "—" : IndexPresentation.value(item.value),l+22,y+89,26,white,false,0,tileW-142)
                    let badge=CGRect(x:r.maxX-114,y:y+64,width:92,height:31)
                    let shade=sign(item)>0 ? up : sign(item)<0 ? down : muted
                    c.setFillColor(ShareCanvas.color(shade,dark ? 0.133 : 0.10))
                    c.addPath(CGPath(roundedRect:badge,cornerWidth:9,cornerHeight:9,transform:nil)); c.fillPath()
                    ShareCanvas.number(c,IndexPresentation.change(item.change),badge.midX,badge.midY+5.5,15.5,tint(item),align:0.5,maxWidth:82)
                    spark(c,item,CGRect(x:l+22,y:y+114,width:tileW-44,height:48))
                    let status=IndexPresentation.status(item.status,fetched:item.fetchedAt ?? fetched,now:generated)
                    let location=item.location ?? IndexPresentation.location(item.id)
                    t([location,status].filter { !$0.isEmpty }.joined(separator:" · "),l+22,y+190,16,muted,false,0,tileW-44)
                }
                ShareCanvas.rule(c,48,gridBottom+44,1152,dark)
                t("行情数据仅供参考 · 可能存在延迟",1152,gridBottom+86,19,muted,false,1,470)
            }.frame(width:600,height:height/2)
            ArtworkBrandMark(size:32).position(x:40,y:40)
            if let weather { WeatherGlyph(temperature:weather.temperature).frame(width:26,height:26).position(x:428,y:42.5) }
            MarketSnapshotMap(indices:items,scope:scope).frame(width:536,height:174).position(x:300,y:215)
            ForEach(Array(items.enumerated()),id:\.element.id) { i,item in
                let flag=IndexPresentation.flag(item.id), r=tile(i)
                if !flag.isEmpty {
                    IndexFlag(code:flag,width:15).position(x:(r.minX+37)/2,y:(r.minY+32)/2)
                }
            }
            ShareWatchlistBadge(kind:.market,dark:dark).frame(width:13,height:13)
                .position(x:30.5,y:(gridBottom+65)/2)
            watchlistTitle("MarketIndex Watchlist").font(.system(size:10,weight:.bold))
                .foregroundStyle(Color(cgColor:ShareCanvas.color(muted)))
                .fixedSize().offset(x:41.5,y:(gridBottom+65)/2-6)
        }.frame(width:600,height:height/2).environment(\.colorScheme,dark ? .dark : .light)
    }
}
