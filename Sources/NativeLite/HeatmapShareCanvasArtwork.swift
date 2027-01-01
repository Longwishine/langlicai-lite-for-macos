import SwiftUI
import AppKit

enum HeatmapShareHeaderLayout {
    static func smartSession(_ label:String?) -> SessionBadgeKind? {
        guard let label, label.hasPrefix("智能时段") else { return nil }
        return SessionBadgeKind.allShareKinds.first { label.hasSuffix($0.rawValue) }
    }
    static func fitIndustryTitle(_ title:String,size:CGFloat,width:CGFloat) -> String {
        guard width>0 else { return "" }
        if HeatmapCanvasTypography.measure(title,size:size)<=width { return title }
        let ellipsis="…"
        guard HeatmapCanvasTypography.measure(ellipsis,size:size)<=width else { return "" }
        var prefix=title
        while !prefix.isEmpty && HeatmapCanvasTypography.measure(prefix+ellipsis,size:size)>width {
            prefix.removeLast()
        }
        return prefix.isEmpty ? "" : prefix+ellipsis
    }
}

private extension SessionBadgeKind {
    static var allShareKinds:[Self] { [.pre,.post,.night,.weekend,.closed,.regular] }
}

/// Share rendering in the Android 1080 × 1920 coordinate space.
struct HeatmapShareCanvasArtwork:View {
    let rows:[HeatmapShareItem]
    let title:String
    let groupTitles:[String:String]
    let precise:Bool
    let dark:Bool
    var sample=false
    var sessionLabel:String?=nil
    var routeLabel:String?=nil
    var generatedAt:Date?=nil
    private let metrics=HeatmapTileTextMetrics()
    private static let brand:NSImage? = {
        guard let url=NativeResources.bundle.url(forResource:"share_brand_logo_dark",withExtension:"png",subdirectory:"Artwork") else { return nil }
        return NSImage(contentsOf:url)
    }()
    private var ink:Color { dark ? Color(white:0.95) : Color(white:0.10) }
    private var dim:Color { dark ? Color(white:0.67) : Color(white:0.39) }
    private func rgb(_ value:UInt32) -> Color {
        Color(red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
    }
    private func sessionBadge(_ kind:SessionBadgeKind,in c:inout GraphicsContext) {
        let regular=kind == .regular
        let bg:UInt32=regular ? (dark ? 0x2c2f36 : 0xeef0f4) : (dark ? 0x232b3d : 0xe9effd)
        let stroke:UInt32=regular ? (dark ? 0x464a54 : 0xd0d7de) : (dark ? 0x3b4d70 : 0xc8d6f7)
        let primary:UInt32=regular ? (dark ? 0xf5f5f7 : 0x16181c) : (dark ? 0x8bb4ff : 0x315ec7)
        let secondary:UInt32=regular ? primary : (dark ? 0xd2e2ff : 0x5d84e0)
        let textColor:UInt32=regular ? primary : (dark ? 0xb8ceff : 0x294ea8)
        let width=HeatmapCanvasTypography.measure(kind.rawValue,size:23)+58
        let rect=CGRect(x:330,y:53,width:width,height:46)
        let shape=Path(roundedRect:rect,cornerRadius:12)
        c.fill(shape,with:.color(rgb(bg)))
        c.stroke(shape,with:.color(rgb(stroke)),lineWidth:1.6)
        var icon=c
        icon.translateBy(x:rect.minX+14,y:rect.midY-14)
        icon.scaleBy(x:28/24,y:28/24)
        func line(_ points:[CGPoint],_ color:UInt32,_ width:CGFloat=1.9) {
            var path=Path()
            guard let first=points.first else { return }
            path.move(to:first)
            for point in points.dropFirst() { path.addLine(to:point) }
            icon.stroke(path,with:.color(rgb(color)),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
        }
        func points(_ values:[(CGFloat,CGFloat)]) -> [CGPoint] { values.map { CGPoint(x:$0.0,y:$0.1) } }
        func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:UInt32) {
            icon.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)),with:.color(rgb(color)))
        }
        switch kind {
        case .pre,.post:
            line(points([(3.6,17.2),(20.4,17.2)]),primary)
            var arc=Path()
            arc.addArc(center:CGPoint(x:12,y:17.2),radius:4.8,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
            icon.stroke(arc,with:.color(rgb(primary)),style:StrokeStyle(lineWidth:1.9,lineCap:.round))
            line(points([(12,4.6),(12,10.6)]),secondary,1.8)
            line(points(kind == .pre ? [(9.3,7.3),(12,4.6),(14.7,7.3)] : [(9.3,7.9),(12,10.6),(14.7,7.9)]),secondary,1.8)
        case .night:
            circle(11.6,12.6,7.6,primary)
            circle(15.6,9.2,6.2,bg)
            circle(17.9,6.5,1.35,secondary)
        case .weekend,.closed:
            for (x,y,w,h,alpha) in [(3.6,15.4,3.8,4.0,0.62),(9.2,10.3,4.2,4.6,0.78),(14.7,4.7,5.2,5.6,1.0)] {
                var path=Path()
                path.move(to:CGPoint(x:x,y:y)); path.addLine(to:CGPoint(x:x+w,y:y))
                path.addLine(to:CGPoint(x:x,y:y+h)); path.addLine(to:CGPoint(x:x+w,y:y+h))
                icon.stroke(path,with:.color(rgb(primary).opacity(alpha)),style:StrokeStyle(lineWidth:1.8,lineCap:.round,lineJoin:.round))
            }
        case .regular:
            line(points([(3,10.5),(12,4),(21,10.5),(3,10.5)]),primary,1.8)
            for x:CGFloat in [6,12,18] { line(points([(x,10.5),(x,17.5)]),primary,1.8) }
            line(points([(3.5,17.5),(20.5,17.5)]),primary,1.8)
            line(points([(2.5,20.5),(21.5,20.5)]),primary,1.8)
        }
        c.withCGContext { cg in
            ShareCanvas.text(cg,kind.rawValue,rect.minX+50,rect.midY+8,23,textColor,bold:true)
        }
    }
    var body:some View {
        Canvas { original,_ in
            var c=original
            c.scaleBy(x:0.5,y:0.5)
            func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:Color,bold:Bool=false,anchor:UnitPoint = .leading) {
                c.withCGContext { cg in
                    let rgb:UInt32 = color == ink ? (dark ? 0xf4f3f0 : 0x14171d) : (dark ? 0xaaa9aa : 0x646c7a)
                    ShareCanvas.text(cg,s,x,y,size,rgb,bold:bold,align:anchor == .trailing ? 1 : 0)
                }
            }
            if let brand=Self.brand {
                let rect=CGRect(x:48,y:44,width:62,height:62)
                var logo=c
                logo.clip(to:Path(roundedRect:rect,cornerRadius:14))
                logo.draw(Image(nsImage:brand).resizable().interpolation(.low),in:rect)
            }
            text("市场热力图",128,88,36,ink,bold:true)
            if let kind=HeatmapShareHeaderLayout.smartSession(sessionLabel) { sessionBadge(kind,in:&c) }
            text(sample ? "示例预览" : ShareCanvas.stamp(generatedAt ?? Date()),1032,86,23,dim,anchor:.trailing)
            let meta=[title,sessionLabel,routeLabel,"共 \(rows.count) 只"].compactMap {$0}.filter {!$0.isEmpty}.joined(separator:"  ·  ")
            text(meta,48,146,22,dim)
            let up=rows.filter {($0.change ?? 0)>0}.count
            let flat=rows.filter {$0.change == 0}.count
            let down=rows.filter {($0.change ?? 0)<0}.count
            var x:CGFloat=48
            for (count,color) in [(up,rgb(dark ? 0x42b276 : 0x148e52)),
                                  (flat,rgb(dark ? 0x5c5f66 : 0x7a828e)),
                                  (down,rgb(dark ? 0xd45652 : 0xc93b35))] where count>0 {
                let w=984*CGFloat(count)/CGFloat(max(1,up+flat+down))
                c.fill(Path(roundedRect:CGRect(x:x,y:174,width:max(2,w-3),height:10),cornerRadius:5),with:.color(color))
                x+=w
            }
            text("上涨 \(up)   ·   持平 \(flat)   ·   下跌 \(down)",48,210,18,dim)
            let panel=CGRect(x:40,y:232,width:1000,height:1612)
            let panelPath=Path(roundedRect:panel,cornerRadius:20)
            let corner=CGPoint(x:panel.maxX,y:panel.maxY)
            c.fill(panelPath,with:.linearGradient(
                Gradient(colors:dark ? [rgb(0x202022),rgb(0x171719)] : [.white,rgb(0xf6f8fb)]),
                startPoint:panel.origin,endPoint:corner))
            let border=dark ? [rgb(0xeed7be).opacity(0.286),Color.white.opacity(0.09),rgb(0xdcc5a9).opacity(0.196)]
                            : [rgb(0xdde2ea),rgb(0xe6ebf1),rgb(0xd3d9e2)]
            c.stroke(panelPath,with:.linearGradient(Gradient(colors:border),startPoint:panel.origin,endPoint:corner),lineWidth:1.25)
            let scale:CGFloat=980/360
            let bounds=CGRect(x:0,y:0,width:360,height:1592/scale)
            for band in -4...4 {
                c.fill(Path(roundedRect:CGRect(x:40+CGFloat(band+4)*42,y:1872,width:38,height:12),cornerRadius:4),
                       with:.color(HeatmapPalette.color(Double(band),dark:dark)))
            }
            text("跌  −3%   0%   +3%  涨",428,1884,16,dim)
            let disclaimer="· 行情数据仅供参考"
            c.withCGContext { cg in
                let font=NSFont.systemFont(ofSize:16,weight:.bold)
                let width=("Langlicai" as NSString).size(withAttributes:[.font:font]).width
                ShareCanvas.wordmark(cg,876-width,1884,16,dark ? 0xaaa9aa : 0x646c7a,dark:dark)
            }
            text(disclaimer,1040,1884,16,dim,anchor:.trailing)
            c.translateBy(x:50,y:242); c.scaleBy(x:scale,y:scale)
            c.clip(to:Path(roundedRect:bounds,cornerRadius:12/scale))
            func tile(_ item:HeatmapShareItem,_ rect:CGRect) {
                let gap=min(0.55,max(0,min(rect.width,rect.height))*0.10)
                let r=rect.insetBy(dx:gap,dy:gap)
                guard r.width>0.5,r.height>0.5 else { return }
                c.fill(Path(r),with:.color(HeatmapPalette.color(item.change,dark:dark)))
                let pct=item.change.map {abs($0)<0.005 ? "0.00%" : String(format:"%+.2f%%",$0)} ?? "—"
                let hasLogo=r.width>=13 && r.height>=11 && BadgeCache.shared.image(item.stock.id,heatmap:true) != nil
                let spec=metrics.resolve(width:Float(r.width),height:Float(r.height),tileTitle:item.stock.name,
                    symbol:item.stock.id,percentText:pct,hasLogo:hasLogo)
                var y=r.midY-CGFloat(spec.stackHeight())/2
                if spec.showLogo,let image=BadgeCache.shared.image(item.stock.id,heatmap:true) {
                    let side=CGFloat(spec.logoSide)
                    let logoRect=CGRect(x:r.midX-side/2,y:y,width:side,height:side)
                    var logoContext=c
                    logoContext.clip(to:Path(ellipseIn:logoRect))
                    logoContext.draw(Image(nsImage:image).resizable(),in:logoRect)
                    y+=side+CGFloat(spec.logoGap)
                }
                if !spec.title.isEmpty {
                    let size=CGFloat(spec.titleSize)
                    HeatmapCanvasTypography.draw(spec.title,size:size,centerX:r.midX,baseline:y+size*0.86,in:&c)
                    y+=size+2
                }
                if spec.showPct {
                    let size=CGFloat(spec.pctSize)
                    HeatmapCanvasTypography.draw(pct,size:size,centerX:r.midX,baseline:y+size*0.88,in:&c)
                }
            }
            func tiles(_ items:[HeatmapShareItem],_ rect:CGRect) {
                let lookup=Dictionary(items.map {($0.id,$0)},uniquingKeysWith:{a,_ in a})
                for box in tileLayout(items.map {($0.stock,$0.weight)},in:rect) {
                    if let item=lookup[box.stock.id] { tile(item,box.rect) }
                }
            }
            let groups=Dictionary(grouping:rows,by:{$0.group ?? ""})
            if groups.count==1,groups[""] != nil { tiles(rows,bounds) }
            else {
                let sections=groups.map { code,items in
                    (CatalogStock(id:code,name:groupTitles[code] ?? code,group:code),items.reduce(0.0){$0+$1.weight})
                }
                for box in tileLayout(sections,in:bounds) {
                    let items=groups[box.stock.id] ?? []
                    let r=box.rect
                    let valid=items.compactMap { item -> (Double,Double)? in
                        guard let change=item.change,change.isFinite,let value=item.valueWeight,value.isFinite,value>0 else { return nil }
                        return (change,value)
                    }
                    let weight=valid.reduce(0.0) {$0+$1.1}
                    let average:Double?=weight>0 ? valid.reduce(0.0) {$0+$1.0*$1.1}/weight : nil
                    if precise {
                        let h=min(22,r.height*0.27)
                        let head=r.insetBy(dx:min(0.55,r.width*0.08),dy:0)
                        c.fill(Path(CGRect(x:head.minX,y:r.minY,width:head.width,height:h)),with:.color(HeatmapPalette.color(average,dark:dark)))
                        c.fill(Path(CGRect(x:head.minX,y:r.minY,width:head.width,height:h)),with:.color(.black.opacity(0.21)))
                        if h>=9 && r.width>=14 {
                            let size=min(12,max(8,h*0.65))
                            let label=HeatmapShareHeaderLayout.fitIndustryTitle(box.stock.name,size:size,width:r.width-9)
                            HeatmapCanvasTypography.drawLeading(label,size:size,x:r.minX+4,
                                baseline:r.minY+h/2+size*0.34,in:&c)
                            if !label.isEmpty && r.width>HeatmapCanvasTypography.measure(label,size:size)+22 {
                                let side=min(14,h-1)
                                HeatmapCanvasTypography.drawNext(in:CGRect(x:r.maxX-side-2,y:r.midY-side/2,width:side,height:side),context:&c)
                            }
                        }
                        tiles(items,CGRect(x:r.minX,y:r.minY+h,width:r.width,height:max(0,r.height-h)))
                    } else {
                        c.fill(Path(r),with:.color(HeatmapPalette.color(average,dark:dark)))
                        let label=HeatmapShareHeaderLayout.fitIndustryTitle(box.stock.name,size:12,width:r.width-4)
                        HeatmapCanvasTypography.draw(label,size:12,centerX:r.midX,baseline:r.midY+4,in:&c)
                    }
                }
            }
        }
        .background {
            ShareCanvas.canvas { c in ShareCanvas.background(c,dark:dark) }
        }
        .frame(width:540,height:960)
    }
}
