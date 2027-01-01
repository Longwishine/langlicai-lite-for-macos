import SwiftUI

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
    private let metrics=HeatmapTileTextMetrics()
    private var ink:Color { dark ? Color(white:0.95) : Color(white:0.10) }
    private var dim:Color { dark ? Color(white:0.67) : Color(white:0.39) }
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
            text("市场热力图",128,88,36,ink,bold:true)
            text(sample ? "示例预览" : ShareCanvas.stamp(),1032,86,23,dim,anchor:.trailing)
            let meta=[title,sessionLabel,routeLabel,"共 \(rows.count) 只"].compactMap {$0}.filter {!$0.isEmpty}.joined(separator:"  ·  ")
            text(meta,48,146,22,dim)
            let up=rows.filter {($0.change ?? 0)>0}.count
            let flat=rows.filter {$0.change == 0}.count
            let down=rows.filter {($0.change ?? 0)<0}.count
            var x:CGFloat=48
            for (count,color) in [(up,Color(red:0.26,green:0.70,blue:0.46)),(flat,Color.gray),(down,Color(red:0.83,green:0.34,blue:0.32))] where count>0 {
                let w=984*CGFloat(count)/CGFloat(max(1,up+flat+down))
                c.fill(Path(roundedRect:CGRect(x:x,y:174,width:max(2,w-3),height:10),cornerRadius:5),with:.color(color))
                x+=w
            }
            text("上涨 \(up)   ·   持平 \(flat)   ·   下跌 \(down)",48,210,18,dim)
            let panel=CGRect(x:40,y:232,width:1000,height:1612)
            c.fill(Path(roundedRect:panel,cornerRadius:20),with:.color(dark ? Color(white:0.12) : .white))
            c.stroke(Path(roundedRect:panel,cornerRadius:20),with:.color(dim.opacity(0.35)),lineWidth:1.25)
            let scale:CGFloat=980/360
            let bounds=CGRect(x:0,y:0,width:360,height:1592/scale)
            for band in -4...4 {
                c.fill(Path(roundedRect:CGRect(x:40+CGFloat(band+4)*42,y:1872,width:38,height:12),cornerRadius:4),
                       with:.color(HeatmapPalette.color(Double(band),dark:dark)))
            }
            text("跌  −3%   0%   +3%  涨",428,1884,16,dim)
            let disclaimer="· 行情数据仅供参考"
            let disclaimerWidth=HeatmapCanvasTypography.measure(disclaimer,size:16)
            text("Langlicai",1040-disclaimerWidth-8,1884,16,dim,anchor:.trailing)
            text(disclaimer,1040,1884,16,dim,anchor:.trailing)
            c.translateBy(x:50,y:242); c.scaleBy(x:scale,y:scale)
            c.clip(to:Path(roundedRect:bounds,cornerRadius:12/scale))
            func tile(_ item:HeatmapShareItem,_ rect:CGRect) {
                let gap=min(0.55,max(0,min(rect.width,rect.height))*0.10)
                let r=rect.insetBy(dx:gap,dy:gap)
                guard r.width>0.5,r.height>0.5 else { return }
                c.fill(Path(r),with:.color(HeatmapPalette.color(item.change,dark:dark)))
                let pct=item.change.map {abs($0)<0.005 ? "0.00%" : String(format:"%+.2f%%",$0)} ?? "—"
                let hasLogo=r.width>=13 && r.height>=11 && BadgeCache.shared.image(item.stock.id) != nil
                let spec=metrics.resolve(width:Float(r.width),height:Float(r.height),tileTitle:item.stock.name,
                    symbol:item.stock.id,percentText:pct,hasLogo:hasLogo)
                var y=r.midY-CGFloat(spec.stackHeight())/2
                if spec.showLogo,let image=BadgeCache.shared.image(item.stock.id) {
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
                        if h>=10 && r.width>=16 {
                            let size=min(12,max(8,h*0.65))
                            HeatmapCanvasTypography.drawLeading(box.stock.name,size:size,x:r.minX+4,
                                baseline:r.minY+h/2+size*0.34,in:&c)
                            if r.width>HeatmapCanvasTypography.measure(box.stock.name,size:size)+22 {
                                let side=min(14,h-1)
                                HeatmapCanvasTypography.drawNext(in:CGRect(x:r.maxX-side-2,y:r.midY-side/2,width:side,height:side),context:&c)
                            }
                        }
                        tiles(items,CGRect(x:r.minX,y:r.minY+h,width:r.width,height:max(0,r.height-h)))
                    } else {
                        c.fill(Path(r),with:.color(HeatmapPalette.color(average,dark:dark)))
                        HeatmapCanvasTypography.draw(box.stock.name,size:12,centerX:r.midX,baseline:r.midY+4,in:&c)
                    }
                }
            }
        }
        .background {
            ShareCanvas.canvas { c in ShareCanvas.background(c,dark:dark) }
        }
        .overlay(alignment:.topLeading) { ArtworkBrandMark(size:31).padding(.leading,24).padding(.top,22) }
        .frame(width:540,height:960)
    }
}
