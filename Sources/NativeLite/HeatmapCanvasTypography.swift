import SwiftUI
import CoreText

/// Android draws each line from a baseline in dp. Keep the same stack geometry
/// for the interactive canvas and the exported artwork.
struct HeatmapTileStack {
    static let pointsPerDP:CGFloat=0.89
    let spec:HeatmapTileLabelSpec
    let bounds:CGRect
    private var scale:CGFloat { Self.pointsPerDP }
    private var top:CGFloat { bounds.midY-CGFloat(spec.stackHeight())*scale/2 }
    var logoRect:CGRect? {
        guard spec.showLogo else { return nil }
        let side=CGFloat(spec.logoSide)*scale
        return CGRect(x:bounds.midX-side/2,y:top,width:side,height:side)
    }
    private var textTop:CGFloat {
        top+(spec.showLogo ? CGFloat(spec.logoSide+spec.logoGap)*scale : 0)
    }
    var titleBaseline:CGFloat? {
        spec.title.isEmpty ? nil : textTop+CGFloat(spec.titleSize)*0.86*scale
    }
    var percentBaseline:CGFloat? {
        guard spec.showPct else { return nil }
        let y=textTop+(spec.title.isEmpty ? 0 : CGFloat(spec.titleSize+2)*scale)
        return y+CGFloat(spec.pctSize)*0.88*scale
    }
}

/// Core Text uses the same bold font and baseline convention as the layout
/// metrics. Lines are cached independently of tile positions and zoom.
enum HeatmapCanvasTypography {
    private static let roboto:CTFontDescriptor? = descriptor("Roboto-AOSP",extension:"ttf")
    private static let cjk:CTFontDescriptor? = descriptor("NotoSansCJKsc-Bold",extension:"otf")
    private static func descriptor(_ name:String,extension ext:String) -> CTFontDescriptor? {
        guard let url=NativeResources.bundle.url(forResource:name,withExtension:ext,subdirectory:"Fonts"),
              let descriptors=CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else { return nil }
        return descriptors.first
    }
    private final class Fonts {
        let latin:CTFont
        let cjk:CTFont?
        init(size:CGFloat) {
            latin=HeatmapCanvasTypography.makeLatinFont(size)
            cjk=HeatmapCanvasTypography.cjk.map {CTFontCreateWithFontDescriptor($0,size,nil)}
        }
    }
    private static let fontCache:NSCache<NSNumber,Fonts> = {
        let cache=NSCache<NSNumber,Fonts>(); cache.countLimit=512; return cache
    }()
    private static func fonts(_ size:CGFloat) -> Fonts {
        let size=HeatmapTextRaster.size(size)
        let key=NSNumber(value:Double(size).bitPattern)
        if let value=fontCache.object(forKey:key) { return value }
        let value=Fonts(size:size)
        fontCache.setObject(value,forKey:key)
        return value
    }
    static func latinFont(_ size:CGFloat) -> CTFont { fonts(size).latin }
    private static func makeLatinFont(_ size:CGFloat) -> CTFont {
        let base=roboto.map {CTFontCreateWithFontDescriptor($0,size,nil)} ??
            CTFontCreateUIFontForLanguage(.system,size,nil) ??
            CTFontCreateWithName("Helvetica" as CFString,size,nil)
        if roboto != nil {
            // The AOSP font is variable. Paint's DEFAULT_BOLD uses weight 700.
            let axes=[NSNumber(value:0x77676874):NSNumber(value:700),
                      NSNumber(value:0x77647468):NSNumber(value:100)]
            let attributes=[kCTFontVariationAttribute as String:axes] as CFDictionary
            let descriptor=CTFontDescriptorCreateWithAttributes(attributes)
            return CTFontCreateCopyWithAttributes(base,size,nil,descriptor)
        }
        return CTFontCreateCopyWithSymbolicTraits(base,size,nil,.boldTrait,.boldTrait) ?? base
    }
    private static func attributed(_ text:String,size:CGFloat) -> NSAttributedString {
        let key=NSAttributedString.Key(kCTFontAttributeName as String)
        let result=NSMutableAttributedString(string:text,attributes:[
            key:latinFont(size),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)
        ])
        if let font=fonts(size).cjk {
            var offset=0
            for scalar in text.unicodeScalars {
                let count=scalar.value>0xffff ? 2 : 1
                if scalar.value>=0x2e80 && scalar.value<=0xffef {
                    result.addAttribute(key,value:font,range:NSRange(location:offset,length:count))
                }
                offset+=count
            }
        }
        return result
    }
    private final class Line {
        let line:CTLine
        let width:CGFloat
        init(_ text:String,size:CGFloat) {
            line=CTLineCreateWithAttributedString(attributed(text,size:size))
            width=CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
        }
    }
    private static let lines:NSCache<NSString,Line> = {
        let cache=NSCache<NSString,Line>()
        cache.countLimit=8192
        return cache
    }()
    private static func line(_ text:String,size:CGFloat) -> Line {
        let size=HeatmapTextRaster.size(size)
        let key="\(Double(size).bitPattern)|\(text)" as NSString
        if let line=lines.object(forKey:key) { return line }
        let line=Line(text,size:size)
        lines.setObject(line,forKey:key)
        return line
    }
    static func measure(_ text:String,size:CGFloat) -> CGFloat {
        guard !text.isEmpty, size.isFinite, size>0 else { return 0 }
        return line(text,size:size).width
    }
    static func draw(_ text:String,size:CGFloat,centerX:CGFloat,baseline:CGFloat,in context:inout GraphicsContext) {
        guard !text.isEmpty, size.isFinite, size>0 else { return }
        let line=line(text,size:size)
        context.withCGContext { cg in
            cg.saveGState()
            cg.translateBy(x:0,y:baseline)
            cg.scaleBy(x:1,y:-1)
            cg.textMatrix = .identity
            cg.textPosition=CGPoint(x:centerX-line.width/2,y:0)
            CTLineDraw(line.line,cg)
            cg.restoreGState()
        }
    }
    static func drawLeading(_ text:String,size:CGFloat,x:CGFloat,baseline:CGFloat,in context:inout GraphicsContext) {
        let width=line(text,size:size).width
        draw(text,size:size,centerX:x+width/2,baseline:baseline,in:&context)
    }
    static func drawNext(in rect:CGRect,context:inout GraphicsContext) {
        let k=rect.width/24
        var p=Path()
        p.move(to:CGPoint(x:rect.minX+9*k,y:rect.minY+5.5*k))
        p.addLine(to:CGPoint(x:rect.minX+15.5*k,y:rect.minY+12*k))
        p.addLine(to:CGPoint(x:rect.minX+9*k,y:rect.minY+18.5*k))
        context.stroke(p,with:.color(.white),style:StrokeStyle(lineWidth:1.85*k,lineCap:.round,lineJoin:.round))
    }
    static func drawText(_ spec:HeatmapTileLabelSpec,percent:String,stack:HeatmapTileStack,in context:inout GraphicsContext) {
        let k=HeatmapTileStack.pointsPerDP
        if let y=stack.titleBaseline {
            draw(spec.title,size:CGFloat(spec.titleSize)*k,centerX:stack.bounds.midX,baseline:y,in:&context)
        }
        if let y=stack.percentBaseline {
            draw(percent,size:CGFloat(spec.pctSize)*k,centerX:stack.bounds.midX,baseline:y,in:&context)
        }
    }
}
