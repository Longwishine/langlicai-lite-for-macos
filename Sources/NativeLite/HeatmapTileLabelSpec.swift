import Foundation
import CoreText

/// Keep continuously varying sizes within a subpixel raster grid.
enum HeatmapTextRaster {
    static func size(_ size:CGFloat) -> CGFloat {
        guard size.isFinite, size>0, size<=CGFloat.greatestFiniteMagnitude/16 else { return 0 }
        return max(1.0/16,(size*16).rounded()/16)
    }
}

/// Android HeatmapTileLayout.Spec, in screen-space units after tile insetting.
/// Header labels are handled separately by the caller.
struct HeatmapTileLabelSpec:Equatable {
    let showLogo:Bool
    let logoSide:Float
    let logoGap:Float
    let title:String
    let titleSize:Float
    let showPct:Bool
    let pctSize:Float

    static func isAShareSymbol(_ symbol:String?) -> Bool {
        guard let symbol, symbol.utf16.count==6 else { return false }
        // Kotlin Char.isDigit operates on individual UTF-16 code units.
        return symbol.unicodeScalars.allSatisfy {
            $0.value<=0xffff && CharacterSet.decimalDigits.contains($0)
        }
    }

    /// Pass the same bold font metrics used by the drawing code. The callbacks
    /// make the layout independent of platform font differences.
    static func resolve(width w:Float,height h:Float,tileTitle:String,symbol:String?,
                        percentText:String,hasLogo:Bool,
                        measureText:(String,Float)->Float,
                        fitText:(String,Float,Float)->String) -> Self {
        guard w>=16, h>=10, w.isFinite, h.isFinite else {
            return Self(showLogo:false,logoSide:0,logoGap:0,title:"",titleSize:0,showPct:false,pctSize:0)
        }
        let size=min(15,max(8,min(w/5,h/3.6)))
        let fallback=symbol.map {isAShareSymbol($0) ? tileTitle : $0}
        let name: String
        if symbol != nil, let fallback, measureText(tileTitle,size)>w-5 { name=fallback }
        else { name=tileTitle }
        let showName=symbol == nil || measureText(name,size)<=w-3
        let title=showName ? fitText(name,size,w-3) : ""
        let pctW=max(1,measureText(percentText,size))
        let pctSize=min(size+1,(w-3)*size/pctW)
        let showPct=pctSize>=8 && (title.isEmpty || h>=size+pctSize+6)
        let textH=(title.isEmpty ? 0 : size+2)+(showPct ? pctSize+2 : 0)
        let side=min(min(w*0.67,h-textH-6),42)
        let logoOnly=title.isEmpty && !showPct
        let showLogo=hasLogo && symbol != nil && side>=(logoOnly ? 10 : 15)
        return Self(showLogo:showLogo,logoSide:showLogo ? side : 0,
                    logoGap:showLogo && !logoOnly ? 4 : 0,title:title,titleSize:size,
                    showPct:showPct,pctSize:pctSize)
    }

    /// Equivalent to Android's centered stack geometry before text baselines.
    func stackHeight() -> Float {
        (showLogo ? logoSide+logoGap : 0)+(title.isEmpty ? 0 : titleSize+2)+(showPct ? pctSize+2 : 0)
    }
}

/// Native bold text measurements and ellipsis fitting. Use the same system
/// bold font in the renderer. Android uses Typeface.DEFAULT_BOLD and Paint.
struct HeatmapTileTextMetrics {
    func measure(_ text:String,size:Float) -> Float {
        guard size>0, size.isFinite, !text.isEmpty else { return 0 }
        let raster=Float(HeatmapTextRaster.size(CGFloat(size)))
        return HeatmapTileTextMeasurementCache.shared.value(text:text,size:raster) {
            measureUncached(text,size:raster)
        }
    }

    private func measureUncached(_ text:String,size:Float) -> Float {
        Float(HeatmapCanvasTypography.measure(text,size:CGFloat(size)))
    }

    /// Reserve the ellipsis width, then take the longest fitting prefix.
    /// Prefixes stop at Swift character boundaries to preserve valid Unicode.
    func fit(_ text:String,size:Float,maxWidth:Float) -> String {
        Self.fit(text,size:size,maxWidth:maxWidth,measureText:measure)
    }

    static func fit(_ text:String,size:Float,maxWidth:Float,
                    measureText:(String,Float)->Float) -> String {
        if measureText(text,size)<=maxWidth { return text }
        let budget=maxWidth-measureText("…",size)
        guard budget>0 else { return "" }
        var prefix="", best=""
        for character in text {
            prefix.append(character)
            if measureText(prefix,size)>budget { break }
            best=prefix
        }
        return best.isEmpty ? "" : best+"…"
    }

    func resolve(width:Float,height:Float,tileTitle:String,symbol:String?,
                 percentText:String,hasLogo:Bool) -> HeatmapTileLabelSpec {
        HeatmapTileLabelSpec.resolve(width:width,height:height,tileTitle:tileTitle,symbol:symbol,
            percentText:percentText,hasLogo:hasLogo,measureText:measure,
            fitText:{text,size,width in fit(text,size:size,maxWidth:width)})
    }
}

/// Bounded FIFO cache for the fixed system-bold font used by tile labels.
/// Float bit patterns preserve the exact requested size. CoreText work runs
/// outside the lock, so concurrent misses may compute the same value twice.
final class HeatmapTileTextMeasurementCache: @unchecked Sendable {
    static let shared=HeatmapTileTextMeasurementCache(capacity:8192)
    private struct Key:Hashable {
        let text:String
        let sizeBits:UInt32
    }
    private let capacity:Int
    private let lock=NSLock()
    private var values:[Key:Float]=[:]
    private var order:[Key]=[]
    private var next=0

    init(capacity:Int) { self.capacity=max(1,capacity) }

    func value(text:String,size:Float,compute:()->Float) -> Float {
        let key=Key(text:text,sizeBits:size.bitPattern)
        lock.lock()
        if let value=values[key] { lock.unlock(); return value }
        lock.unlock()

        let computed=compute()
        lock.lock()
        defer { lock.unlock() }
        if let value=values[key] { return value }
        if order.count<capacity {
            order.append(key)
        } else {
            values.removeValue(forKey:order[next])
            order[next]=key
            next=(next+1)%capacity
        }
        values[key]=computed
        return computed
    }
}
