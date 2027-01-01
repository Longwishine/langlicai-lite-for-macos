import SwiftUI
import Darwin

struct WorldMap: View {
    let indices: [MarketIndex]
    var projection:Projection?=nil
    var height:CGFloat=144
    var zoom:CGFloat=1
    var pan:CGSize = .zero
    private static let points: [CGPoint] = {
        guard let url=NativeResources.bundle.url(forResource:"market_land_dots",withExtension:"txt"),
              let text=try? String(contentsOf:url,encoding:.utf8) else { return [] }
        return text.split(separator:"\n").flatMap { row -> [CGPoint] in
            let fields=row.split(separator:":")
            guard fields.count==2, let lat=Double(fields[0]) else { return [] }
            return fields[1].split(separator:",").compactMap { Double($0).map { CGPoint(x:$0+180,y:86-lat) } }
        }
    }()
    private static let venues: [String:CGPoint] = {
        var result: [String:CGPoint] = [:]
        func add(_ lon:Double,_ lat:Double,_ codes:[String]) {
            for code in codes { result[code] = CGPoint(x:lon+180,y:86-lat) }
        }
        add(-74.006,40.7128,["s_usDJI","s_usIXIC","s_usINX"])
        add(-79.3832,43.6532,["gzGSPTSE"]); add(-99.1332,19.4326,["gzMXX"])
        add(-0.1278,51.5074,["ukUKX"]); add(8.6821,50.1109,["ftDAX30"])
        add(2.3522,48.8566,["gzFCHI"]); add(4.3517,50.8503,["ftE3X"])
        add(9.19,45.4642,["ftFTSEMIB"]); add(-3.7038,40.4168,["gzIBEX"])
        add(4.9041,52.3676,["gzAEX"]); add(-9.1393,38.7223,["gzPSI20"])
        add(121.4737,31.2304,["sh000001","sh000300","sh000688","sh000905"])
        add(114.0579,22.5431,["sz399001","sz399006"]); add(114.1694,22.3193,["hkHSI","hkHSTECH"])
        add(139.6503,35.6762,["gzN225"]); add(126.978,37.5665,["gzKS11"])
        add(121.5654,25.033,["gzTWII"]); add(72.8777,19.076,["gzENSEX"])
        add(103.8198,1.3521,["gzFTSTI"]); add(101.6869,3.139,["ftFBMKLCI"])
        add(151.2093,-33.8688,["gzS51"]); return result
    }()
    struct Projection {
        struct Point:Hashable { let x:CGFloat; let y:CGFloat }
        struct Dot {
            let movement:Int
            let paths:[Path]
        }
        let dots:[Dot]
        init(indices:[MarketIndex]) {
            var moves:[Point:Decimal]=[:]
            for index in indices {
                guard let p=WorldMap.venues[index.id] else { continue }
                let point=Point(x:p.x,y:p.y)
                moves[point,default:0] += Decimal(string:index.change) ?? 0
            }
            dots=moves.map { point,change in
                let paths:[Path]=[4.7,2.9,2.05].map { radius in
                    Path(ellipseIn:CGRect(x:point.x-radius,y:point.y-radius,width:2*radius,height:2*radius))
                }
                return Dot(movement:change>0 ? 1 : change<0 ? -1 : 0,paths:paths)
            }
        }
    }
    private static let gridPath:Path = {
        var grid=Path()
        for lat in stride(from:-40,through:80,by:20) { grid.move(to:CGPoint(x:0,y:86-lat)); grid.addLine(to:CGPoint(x:360,y:86-lat)) }
        for x in stride(from:0,through:360,by:30) { grid.move(to:CGPoint(x:x,y:0)); grid.addLine(to:CGPoint(x:x,y:144)) }
        return grid
    }()
    private static let landPath:Path = {
        var dots=Path()
        for p in points { dots.addEllipse(in:CGRect(x:p.x-0.45,y:p.y-0.45,width:0.9,height:0.9)) }
        return dots
    }()
    var body: some View {
        let dots=(projection ?? Projection(indices:indices)).dots
        Canvas { context,size in
            let scale=min(size.width/360,size.height/144)
            var c=context
            c.translateBy(x:size.width/2+pan.width,y:size.height/2+pan.height)
            c.scaleBy(x:zoom,y:zoom)
            c.translateBy(x:-size.width/2,y:-size.height/2)
            c.translateBy(x:(size.width-360*scale)/2,y:(size.height-144*scale)/2)
            c.scaleBy(x:scale,y:scale)
            c.stroke(Self.gridPath,with:.color(Ink.stroke),lineWidth:0.26)
            c.fill(Self.landPath,with:.color(Ink.muted.opacity(0.65)))
            for dot in dots {
                let color=dot.movement>0 ? Ink.up : dot.movement<0 ? Ink.down : Ink.muted
                c.fill(dot.paths[0],with:.color(color.opacity(0.25)))
                c.fill(dot.paths[1],with:.color(Ink.card))
                c.fill(dot.paths[2],with:.color(color))
            }
        }.frame(height:height)
    }
}
enum WorldMapViewport {
    static func clamp(_ pan:CGSize,zoom:CGFloat,size:CGSize) -> CGSize {
        let x=max(0,size.width*(zoom-1)/2), y=max(0,size.height*(zoom-1)/2)
        return CGSize(width:min(x,max(-x,pan.width)),height:min(y,max(-y,pan.height)))
    }
    static func scale(_ value:CGFloat) -> CGFloat { min(4.5,max(1,value)) }
}
struct InteractiveWorldMap:View {
    let indices:[MarketIndex]
    var height:CGFloat=140.625
    @State private var zoom:CGFloat=1
    @State private var zoomStart:CGFloat=1
    @State private var pan:CGSize = .zero
    @State private var panStart:CGSize = .zero
    @State private var projection:WorldMap.Projection?
    var body:some View {
        GeometryReader { geo in
            WorldMap(indices:indices,projection:projection,height:height,zoom:zoom,pan:pan)
                .frame(width:geo.size.width,height:height).clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    zoom=WorldMapViewport.scale(zoomStart*value.magnification)
                    pan=WorldMapViewport.clamp(pan,zoom:zoom,size:geo.size)
                }.onEnded { _ in zoomStart=zoom; panStart=pan })
                .simultaneousGesture(DragGesture(minimumDistance:6).onChanged { value in
                    guard zoom>1 else { return }
                    pan=WorldMapViewport.clamp(CGSize(width:panStart.width+value.translation.width,
                        height:panStart.height+value.translation.height),zoom:zoom,size:geo.size)
                }.onEnded { _ in panStart=pan; zoomStart=zoom })
                .onTapGesture(count:2) {
                    zoom=zoom>1.1 ? 1 : 2.4; zoomStart=zoom; pan = .zero; panStart = .zero
                }
                .background {
                    HeatmapScrollEvents(handle:{ delta,_,command in
                        if command {
                            zoom=WorldMapViewport.scale(zoom*exp(delta.height*0.012))
                            pan=WorldMapViewport.clamp(pan,zoom:zoom,size:geo.size)
                            zoomStart=zoom; panStart=pan
                            return true
                        }
                        guard zoom>1 else { return false }
                        pan=WorldMapViewport.clamp(CGSize(width:pan.width+delta.width,height:pan.height+delta.height),zoom:zoom,size:geo.size)
                        panStart=pan; return true
                    },key:{ code,_ in
                        guard code==53, zoom>1 else { return false }
                        zoom=1; zoomStart=1; pan = .zero; panStart = .zero; return true
                    })
                }
                .onChange(of:geo.size) { _,size in
                    pan=WorldMapViewport.clamp(pan,zoom:zoom,size:size); panStart=pan
                }
                .onChange(of:indices.map { $0.id+"|"+$0.change },initial:true) { _,_ in
                    projection=WorldMap.Projection(indices:indices)
                }
        }.frame(height:height)
            .accessibilityLabel("主要指数分布")
            .help("双击缩放 · ⌘ 滚动缩放 · Esc 复位")
    }
}
struct TradingClock: View {
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)) { ctx in
            let cal=ExchangeCalendar.calendar(.usd), now=ctx.date
            let session=TradingSession.resolve(now)
            let badge=SessionBadgeKind(rawValue:session.title) ?? .closed
            let hour=cal.component(.hour,from:now), minute=cal.component(.minute,from:now), second=cal.component(.second,from:now)
            let zone=cal.timeZone.isDaylightSavingTime(for:now) ? "美东 EDT" : "美东 EST"
            let half=ExchangeCalendar.tradingDay(now,.usd) && cal.component(.hour,from:ExchangeCalendar.close(now,.usd)) == 13
            HStack(spacing:12) {
                VStack(spacing:6) {
                    Canvas { context,size in
                        let center=CGPoint(x:size.width/2,y:size.height/2)
                        let r=min(size.width,size.height)/2-2
                        let circle=Path(ellipseIn:CGRect(x:2,y:2,width:2*r,height:2*r))
                        context.fill(circle,with:.color(Ink.pill))
                        context.stroke(circle,with:.color(Ink.stroke),lineWidth:1)
                        func point(_ angle:Double,_ length:CGFloat) -> CGPoint {
                            CGPoint(x:center.x+CGFloat(Darwin.sin(angle))*length,y:center.y-CGFloat(Darwin.cos(angle))*length)
                        }
                        func stroke(_ from:CGPoint,_ to:CGPoint,_ width:CGFloat,_ color:Color) {
                            var p=Path(); p.move(to:from); p.addLine(to:to)
                            context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round))
                        }
                        for i in 0..<12 {
                            let a=Double(i)*Double.pi/6
                            stroke(point(a,r*0.78),point(a,r*0.91),i%3 == 0 ? 1.5 : 0.8,Ink.muted)
                        }
                        stroke(center,point(Double(hour%12)*Double.pi/6+Double(minute)*Double.pi/360,r*0.55),2.7,Ink.text)
                        stroke(center,point(Double(minute)*Double.pi/30,r*0.75),1.8,Ink.text)
                        stroke(center,point(Double(second)*Double.pi/30,r*0.82),1,Ink.adaptive(0x8bb4ff,0x315ec7))
                        context.fill(Path(ellipseIn:CGRect(x:center.x-2,y:center.y-2,width:4,height:4)),with:.color(Ink.text))
                    }.frame(width:60,height:60)
                    Text(String(format:"%02d:%02d:%02d",hour,minute,second))
                        .font(.system(size:10.8,weight:.bold,design:.monospaced))
                }.frame(width:73)
                Rectangle().fill(Ink.stroke).frame(width:1,height:72)
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:4) {
                        Text("当前交易时段").foregroundStyle(Ink.muted)
                        Spacer(minLength:0)
                        if half { Text("半日市 · 13:00").foregroundStyle(.orange).padding(.horizontal,5).padding(.vertical,2).background(Ink.pill,in:Capsule()) }
                        Text(zone).foregroundStyle(Ink.muted).padding(.horizontal,7).padding(.vertical,3).background(Ink.pill,in:Capsule())
                    }.font(.system(size:10.8,weight:.medium)).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing:9) {
                        SessionBadge(kind:SessionBadgeKind(rawValue:session.title) ?? .closed,large:true)
                        Text(session.title).font(.system(size:22.5,weight:.bold))
                    }
                    GeometryReader { g in
                        ZStack(alignment:.leading) {
                            Capsule().fill(Ink.stroke)
                            Capsule().fill(badge == .regular ? Ink.text : Ink.adaptive(0x8bb4ff,0x315ec7))
                                .frame(width:g.size.width*session.progress(at:now))
                        }
                    }.frame(height:4)
                    Text("下一个交易时段（\(session.next)）将于 \(session.countdown(at:now)) 后开始")
                        .font(.system(size:11)).foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.7)
                }
            }.frame(maxWidth:.infinity,minHeight:116,alignment:.leading).padding(.horizontal,15)
                .background(Ink.adaptive(0x1d1f1e,0xffffff),in:RoundedRectangle(cornerRadius:18.75))
                .overlay(RoundedRectangle(cornerRadius:18.75).strokeBorder(Ink.stroke,lineWidth:1))
        }
    }
}
