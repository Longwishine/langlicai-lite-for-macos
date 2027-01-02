import SwiftUI
import AppKit
import Charts

enum Ink {
    static func adaptive(_ dark: UInt32, _ light: UInt32, darkAlpha:CGFloat=1, lightAlpha:CGFloat=1) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let isDark = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            let v = isDark ? dark : light
            return NSColor(red:CGFloat((v >> 16) & 255)/255,green:CGFloat((v >> 8) & 255)/255,blue:CGFloat(v & 255)/255,alpha:isDark ? darkAlpha : lightAlpha)
        })
    }
    static let background = adaptive(0x0e0e0e,0xf4f5f7)
    static let card = adaptive(0x242427,0xffffff)
    static let cardLow = adaptive(0x19191b,0xf5f7fa)
    static let heroTop = adaptive(0x2a2a2a,0xffffff)
    static let heroBottom = adaptive(0x191919,0xf5f7fa)
    static let pill = adaptive(0x2a2a2d,0xe9ecf0)
    static let primaryTile = adaptive(0x414141,0xe6eaf0)
    static let overviewPrimary = adaptive(0x494949,0xe6eaf0)
    static let overviewTile = adaptive(0x2f3032,0xe9ecf0)
    static let overviewTop = adaptive(0x2f2f2f,0xffffff)
    static let overviewBottom = adaptive(0x171717,0xf5f7fa)
    static let text = adaptive(0xf5f5f7,0x16181c)
    static let muted = adaptive(0x9a9ca2,0x6a707a)
    static let stroke = adaptive(0x3a3a3e,0xe1e4e8)
    static let up = adaptive(0x7dcd9e,0x148e52)
    static let down = adaptive(0xe8807a,0xce3e38)
    static let upBadge = adaptive(0x7dcd9e,0x148e52,darkAlpha:0.15,lightAlpha:0.118)
    static let downBadge = adaptive(0xe8807a,0xce3e38,darkAlpha:0.15,lightAlpha:0.118)
    static let canvasMid = adaptive(0x0a0a0a,0xeff1f5)
    static let controlTop = adaptive(0x232428,0xffffff)
    static let controlBottom = adaptive(0x1d1e22,0xf7f8fb)
    static let glassPillTop = adaptive(0x2c2e33,0xf0f2f6)
    static let glassPillBottom = adaptive(0x26282c,0xe9ecf2)
    static func movement(_ v: Decimal) -> Color { v > 0 ? up : v < 0 ? down : muted }
    static func changeBadge(_ value:Decimal?) -> Color {
        guard let value, value != 0 else { return pill }
        return value>0 ? upBadge : downBadge
    }
}
struct Surface: ViewModifier {
    var hero = false
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius:radius).fill(
                LinearGradient(colors:hero ? [Ink.overviewTop,Ink.overviewBottom] : [Ink.card,Ink.cardLow],startPoint:.topLeading,endPoint:.bottomTrailing)
            )
        ).overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(Ink.stroke,lineWidth:1))
    }
}
extension View {
    func surface(hero: Bool = false, radius: CGFloat = 20) -> some View { modifier(Surface(hero:hero,radius:radius)) }
    func controlSurface(radius:CGFloat, pill:Bool=false) -> some View {
        let shape=RoundedRectangle(cornerRadius:radius)
        return background(shape.fill(LinearGradient(colors:pill ? [Ink.glassPillTop,Ink.glassPillBottom] : [Ink.controlTop,Ink.controlBottom],
            startPoint:.topLeading,endPoint:.bottomTrailing)))
            .overlay(shape.strokeBorder(LinearGradient(colors:[Ink.adaptive(0x404147,0xdfe3e9),Ink.adaptive(0x303137,0xd9dde4)],
                startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
    }
}
func watchlistTitle(_ title:String) -> Text {
    var value=AttributedString(title)
    if let first=value.characters.indices.first(where:{value.characters[$0].lowercased()=="i"}) {
        let end=value.characters.index(after:first)
        value[first..<end].foregroundColor=Ink.down
    }
    if let last=value.characters.indices.last(where:{value.characters[$0].lowercased()=="i"}) {
        let end=value.characters.index(after:last)
        value[last..<end].foregroundColor=Ink.up
    }
    return Text(value)
}
struct SegmentBar<T:Hashable>: View {
    let options: [T]
    @Binding var selection: T
    let label: (T)->String
    var compact = false
    var expanded = false
    var body: some View {
        HStack(spacing:2) {
            ForEach(options,id:\.self) { item in
                Button { withAnimation(.easeInOut(duration:0.18)) { selection = item } } label: {
                    Text(label(item)).font(.system(size:11,weight:.bold))
                        .foregroundStyle(selection == item ? Ink.text : Ink.muted)
                        .frame(minWidth:38,maxWidth:expanded ? .infinity : nil,minHeight:compact ? 24 : 26)
                        .background(selection == item ? Ink.primaryTile : .clear,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain)
            }
        }.padding(compact ? 2 : 3).background(Ink.pill,in:RoundedRectangle(cornerRadius:11))
    }
}
final class BadgeCache {
    static let shared = BadgeCache()
    private let cache = NSCache<NSString,NSImage>()
    private init() { cache.countLimit = 350 }

    func image(_ symbol: String, heatmap:Bool=false) -> NSImage? {
        let key = ((heatmap ? "heatmap:" : "")+BadgeCatalog.resourceKey(symbol)) as NSString
        if let cached = cache.object(forKey:key) { return cached }
        let url=heatmap ? HeatmapBadgeArtwork.url(for:symbol) : BadgeCatalog.bundled.url(for:symbol)
        guard let url, let image=NSImage(contentsOf:url) else { return nil }
        cache.setObject(image,forKey:key)
        return image
    }
}

struct StockBadge: View {
    let symbol: String
    var size: CGFloat = 44
    var androidArtwork=false
    var body: some View {
        ZStack {
            Circle().fill(Ink.pill)
            if let image = BadgeCache.shared.image(symbol,heatmap:androidArtwork) {
                Image(nsImage:image).resizable().interpolation(.high).scaledToFill()
            } else {
                Text(symbol).font(.system(size:size*0.19,weight:.bold)).foregroundStyle(Ink.text).minimumScaleFactor(0.5)
                    .padding(3)
            }
        }.frame(width:size,height:size).clipShape(Circle())
    }
}
enum TokenCatalog {
    static func load(_ name: String) -> [String] {
        guard let url = NativeResources.bundle.url(forResource:name,withExtension:"json"),
              let data = try? Data(contentsOf:url), let list = try? JSONDecoder().decode([String].self,from:data) else { return [] }
        return list
    }
    static let us = load("token_pool_us")
    static let cn = load("token_pool_cn")
    static let hk = ["HK00700","HK01398","HK02015","HK01299","HK00688","HK03968","HK09988","HK00005","HK09866","HK02020","HK02359","HK01810","HK03690","HK01024","HK09868","HK00883","HK00175","HK02628","HK02318","HK00388","HK02331","HK01093","HK01919","HK01211"]
}
private struct TokenStagePausedKey:EnvironmentKey {
    static let defaultValue=false
}
extension EnvironmentValues {
    var tokenStagePaused:Bool {
        get { self[TokenStagePausedKey.self] }
        set { self[TokenStagePausedKey.self]=newValue }
    }
}
enum TokenMotion {
    static let slot:CGFloat=74
    static let laneCount=4
    static let visibleColumns=4
    static let naturalSlot=slot*displayScale
    static let edgeWidth:CGFloat=22*displayScale
    static func marqueeSlot(width:CGFloat) -> CGFloat {
        max(1,min(naturalSlot,(width-2*edgeWidth)/CGFloat(visibleColumns)))
    }
    static func marqueeCellCount(width:CGFloat) -> Int {
        guard width.isFinite, width>0 else { return visibleColumns+4 }
        return max(visibleColumns+4,Int(ceil(width/marqueeSlot(width:width)))+3)
    }
    // The Android comparison sandbox uses 300 ppi (1.875 px/dp), Retina uses 2 px/pt.
    static let displayScale:CGFloat=0.9375
    static func lanes(_ tokens:[String]) -> [[String]] {
        var result=Array(repeating:[String](),count:laneCount)
        for (index,symbol) in tokens.enumerated() { result[index%laneCount].append(symbol) }
        return result
    }
    static func segment(elapsed:TimeInterval,reverse:Bool,count:Int) -> (index:Int,offset:CGFloat,duration:Double) {
        guard count>0, elapsed.isFinite else { return (0,0,5) }
        let t=max(0,elapsed), step=Int(floor(t/5)), remainder=t.truncatingRemainder(dividingBy:5)
        let index=reverse ? ((-step-1)%count+count)%count : step%count
        return (index,reverse ? slot-CGFloat(remainder*14.8) : CGFloat(remainder*14.8),5-remainder)
    }
}
struct TokenStage: View {
    var market: String
    var select: (String)->Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tokenStagePaused) private var paused
    @State private var rows:[[String]]=[]
    @State private var visible=true
    private var running:Bool { visible && !paused && scenePhase == .active }
    private var tokens: [String] { market == "港股" ? TokenCatalog.hk : market == "沪深" ? TokenCatalog.cn : TokenCatalog.us }
    private func shuffle() {
        rows=TokenMotion.lanes(tokens.shuffled())
    }
    private func updateVisibility(_ frame:CGRect) {
        guard let size=NSApp.mainWindow?.contentView?.bounds.size else { return }
        let next=frame.intersects(CGRect(origin:.zero,size:size))
        if visible != next { visible=next }
    }
    var body: some View {
        GeometryReader { geo in
            TokenMarquee(rows:rows,running:running,select:select)
                .frame(maxWidth:.infinity)
                .onAppear { updateVisibility(geo.frame(in:.global)) }
                .onChange(of:geo.frame(in:.global)) { _,frame in updateVisibility(frame) }
        }
        .frame(height:CGFloat(TokenMotion.laneCount)*70*TokenMotion.displayScale)
        .onAppear { shuffle() }
        .onChange(of:market) { _,_ in shuffle() }
    }
}
struct MetricTile: View {
    var title: String
    var value: String
    var detail: String = ""
    var color: Color = Ink.text
    var primary = false
    var emphasis = false
    var uniform = false
    var fillHeight = false
    var share: (() -> Void)?
    var action: (() -> Void)?
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(title).font(.system(size:10.3)).foregroundStyle(primary ? Ink.text : Ink.muted)
                Spacer(minLength:0)
                if let share {
                    Button(action:share) {
                        ShareGlyph().frame(width:28,height:26)
                            .controlSurface(radius:9,pill:true)
                    }.buttonStyle(.plain).help("复制分享图").accessibilityLabel("分享"+title)
                }
            }.frame(height:share != nil ? 26.5 : (primary || emphasis ? 28 : nil),alignment:.leading)
            Text(value).font(.system(size:primary || emphasis ? 17.8 : 15,weight:.bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.55).padding(.top,6.5)
            Text(detail).font(.system(size:10.3)).foregroundStyle(color == Ink.text ? Ink.muted : color)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.top,3.75)
        }.padding(.horizontal,11.25).padding(.vertical,primary || emphasis ? 8.5 : 11)
            .frame(maxWidth:.infinity,minHeight:uniform || primary || emphasis ? 94 : 80,
                   maxHeight:fillHeight ? .infinity : nil,alignment:.leading)
            .background(primary ? Ink.overviewPrimary : Ink.overviewTile,in:RoundedRectangle(cornerRadius:13))
            .contentShape(Rectangle()).onTapGesture { action?() }
    }
}
struct ShareCard: View {
    var title: String
    var value: String
    var subtitle: String
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack { Image(systemName:"waveform.path"); Text("浪理财Lite"); Spacer() }.font(.system(size:22,weight:.bold))
            Text(title).font(.system(size:20)).foregroundStyle(.secondary)
            Text(value).font(.system(size:42,weight:.bold))
            Text(subtitle).font(.system(size:17)).foregroundStyle(.secondary)
        }.padding(30).frame(width:380,alignment:.leading).foregroundStyle(Ink.text).background(Ink.card)
    }
}
@MainActor func copyShare(title: String, value: String, subtitle: String) -> Bool {
    let renderer = ImageRenderer(content:ShareCard(title:title,value:value,subtitle:subtitle))
    renderer.scale = 2
    guard let image = renderer.nsImage else { return false }
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.writeObjects([image])
}
struct AssetChart: View {
    let samples: [AssetSample]
    var body: some View {
        if samples.count > 1 {
            Chart(samples) { s in
                LineMark(x:.value("时间",s.date),y:.value("资产",NSDecimalNumber(decimal:s.usd).doubleValue))
                    .foregroundStyle(Ink.up)
                AreaMark(x:.value("时间",s.date),y:.value("资产",NSDecimalNumber(decimal:s.usd).doubleValue))
                    .foregroundStyle(LinearGradient(colors:[Ink.up.opacity(0.23),Ink.up.opacity(0.01)],startPoint:.top,endPoint:.bottom))
            }.chartXAxis { AxisMarks(values:.automatic(desiredCount:4)) }
                .chartYAxis { AxisMarks(position:.leading,values:.automatic(desiredCount:3)) }
                .frame(height:160)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius:12).fill(Ink.pill.opacity(0.4))
                Text("等待更多数据点").font(.system(size:13)).foregroundStyle(Ink.muted)
            }.frame(height:160)
        }
    }
}

enum NativeResources {
    static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("NativeLite_NativeLite.bundle"),
           let bundle = Bundle(url:url) { return bundle }
        return .module
    }()
}

struct NavGlyph: View {
    let page: LitePage
    let active: Bool
    var body: some View {
        Canvas { context,size in
            let scale = min(size.width,size.height)/24
            var c = context
            c.scaleBy(x:scale,y:scale)
            let stroke = StrokeStyle(lineWidth:active ? 2 : 1.7,lineCap:.round,lineJoin:.round)
            let color = active ? Ink.text : Ink.muted
            func line(_ points: [CGPoint]) {
                var p = Path()
                if let first = points.first { p.move(to:first) }
                for pt in points.dropFirst() { p.addLine(to:pt) }
                c.stroke(p,with:.color(color),style:stroke)
            }
            func pts(_ values: [CGFloat]) -> [CGPoint] { stride(from:0,to:values.count,by:2).map { CGPoint(x:values[$0],y:values[$0+1]) } }
            func oval(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat) {
                c.stroke(Path(ellipseIn:CGRect(x:x,y:y,width:w,height:h)),with:.color(color),style:stroke)
            }
            func round(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ r: CGFloat) {
                c.stroke(Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:r),with:.color(color),style:stroke)
            }
            switch page {
            case .overview:
                round(3,5,18,15,3); line(pts([3,10,21,10])); oval(15.5,14,2,2)
            case .holdings:
                oval(3.5,3.5,17,17); line(pts([12,3.5,12,12,20,12]))
            case .market:
                var graph=Path()
                graph.move(to:CGPoint(x:5.5,y:15.5))
                for pt in pts([9,12.5,12,14.5,18.5,8]) { graph.addLine(to:pt) }
                c.drawLayer { layer in
                    layer.stroke(Path(ellipseIn:CGRect(x:3,y:3,width:18,height:18)),with:.color(color),style:stroke)
                    layer.stroke(Path(ellipseIn:CGRect(x:8,y:3,width:8,height:18)),with:.color(color),style:stroke)
                    var equator=Path(); equator.move(to:CGPoint(x:3.5,y:12)); equator.addLine(to:CGPoint(x:20.5,y:12))
                    layer.stroke(equator,with:.color(color),style:stroke)
                    var cut=layer; cut.blendMode = .destinationOut
                    cut.stroke(graph,with:.color(.black),style:StrokeStyle(lineWidth:3.8,lineCap:.round,lineJoin:.round))
                    layer.stroke(graph,with:.color(color),style:stroke)
                }
            case .heatmap:
                round(3.5,3.5,17,17,3); line(pts([12.5,3.5,12.5,20.5])); line(pts([3.5,14,12.5,14])); line(pts([12.5,10,20.5,10]))
            case .news:
                var bubble=Path()
                bubble.move(to:CGPoint(x:6,y:4.5)); bubble.addLine(to:CGPoint(x:18,y:4.5))
                bubble.addQuadCurve(to:CGPoint(x:20.5,y:7),control:CGPoint(x:20.5,y:4.5))
                bubble.addLine(to:CGPoint(x:20.5,y:15))
                bubble.addQuadCurve(to:CGPoint(x:18,y:17.5),control:CGPoint(x:20.5,y:17.5))
                for pt in pts([9.5,17.5,5,20.5,5.8,17.3]) { bubble.addLine(to:pt) }
                bubble.addQuadCurve(to:CGPoint(x:3.5,y:15),control:CGPoint(x:3.5,y:16.8))
                bubble.addLine(to:CGPoint(x:3.5,y:7))
                bubble.addQuadCurve(to:CGPoint(x:6,y:4.5),control:CGPoint(x:3.5,y:4.5)); bubble.closeSubpath()
                c.stroke(bubble,with:.color(color),style:stroke)
                line(pts([7.5,9.5,16.5,9.5])); line(pts([7.5,13,13.5,13]))
            case .data:
                line(pts([4.5,7,8,7])); line(pts([12,7,19.5,7])); oval(8.1,5.1,3.8,3.8)
                line(pts([4.5,12,13,12])); line(pts([17,12,19.5,12])); oval(13.1,10.1,3.8,3.8)
                line(pts([4.5,17,7,17])); line(pts([11,17,19.5,17])); oval(7.1,15.1,3.8,3.8)
            }
        }.frame(width:LiteContentLayout.androidPoints(24),height:LiteContentLayout.androidPoints(24))
    }
}
