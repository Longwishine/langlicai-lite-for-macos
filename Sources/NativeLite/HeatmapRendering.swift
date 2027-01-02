import SwiftUI
import AppKit
import ImageIO

struct HeatmapLayoutRow:Equatable {
    let stock:CatalogStock
    let weight:Double
    let section:String?
    let sectionTitle:String
    static func ==(a:Self,b:Self) -> Bool {
        a.stock.id==b.stock.id && a.stock.name==b.stock.name && a.weight==b.weight &&
            a.section==b.section && a.sectionTitle==b.sectionTitle
    }
}
struct HeatmapRenderRow:Equatable {
    let layout:HeatmapLayoutRow
    let value:Double?
    let capitalization:Double?
    let favorite:Bool
    let percent:String
    init(layout:HeatmapLayoutRow,value:Double?,capitalization:Double?,favorite:Bool) {
        self.layout=layout; self.value=value; self.capitalization=capitalization; self.favorite=favorite
        percent=HeatmapTileLabel.formatPercent(value)
    }
}
struct HeatmapLayoutKey:Equatable {
    let rows:[HeatmapLayoutRow]
    let size:CGSize
    let precise:Bool
}
struct HeatmapRenderTile {
    enum Kind { case stock, group, header }
    let id:String
    let title:String
    let stock:CatalogStock
    let rect:CGRect
    let kind:Kind
}
struct HeatmapRenderLayout {
    let key:HeatmapLayoutKey
    let tiles:[HeatmapRenderTile]
    private let grid:[Int:[Int]]
    private let columns:Int
    private let cell:CGFloat=48

    init(key:HeatmapLayoutKey) {
        self.key=key
        let bounds=CGRect(origin:.zero,size:key.size)
        var result:[HeatmapRenderTile]=[]
        let groups=Dictionary(grouping:key.rows,by:{$0.section ?? ""})
        func addStocks(_ rows:[HeatmapLayoutRow],in rect:CGRect) {
            for tile in tileLayout(rows.map {($0.stock,$0.weight)},in:rect) {
                result.append(HeatmapRenderTile(id:tile.stock.id,title:tile.stock.name,stock:tile.stock,
                                                rect:tile.rect,kind:.stock))
            }
        }
        if groups.count==1, let rows=groups[""] {
            addStocks(rows,in:bounds)
        } else if !groups.isEmpty {
            var names:[String]=[], seen=Set<String>()
            for row in key.rows {
                if let name=row.section, seen.insert(name).inserted { names.append(name) }
            }
            let sections=names.map { name -> (CatalogStock,Double) in
                let rows=groups[name] ?? []
                let title=rows.first?.sectionTitle ?? name
                return (CatalogStock(id:name,name:title,group:name),rows.reduce(0) {$0+$1.weight})
            }
            for box in tileLayout(sections,in:bounds) {
                let name=box.stock.id
                if !key.precise {
                    result.append(HeatmapRenderTile(id:name,title:box.stock.name,stock:box.stock,
                                                    rect:box.rect,kind:.group))
                } else {
                    let h=min(22,box.rect.height*0.27)
                    result.append(HeatmapRenderTile(id:name,title:box.stock.name,stock:box.stock,
                        rect:CGRect(x:box.rect.minX,y:box.rect.minY,width:box.rect.width,height:h),kind:.header))
                    addStocks(groups[name] ?? [],in:CGRect(x:box.rect.minX,y:box.rect.minY+h,
                        width:box.rect.width,height:max(0,box.rect.height-h)))
                }
            }
        }
        tiles=result
        let columns=max(1,Int(ceil(max(0,key.size.width)/48)))
        self.columns=columns
        var grid:[Int:[Int]]=[:]
        if key.size.width>0 && key.size.height>0 {
            for (i,tile) in result.enumerated() where !tile.rect.isEmpty {
                let x0=max(0,Int(floor(tile.rect.minX/48)))
                let x1=min(columns-1,Int(floor(tile.rect.maxX/48)))
                let y0=max(0,Int(floor(tile.rect.minY/48)))
                let y1=min(Int(ceil(key.size.height/48))-1,Int(floor(tile.rect.maxY/48)))
                if x0<=x1 && y0<=y1 {
                    for y in y0...y1 { for x in x0...x1 { grid[y*columns+x,default:[]].append(i) } }
                }
            }
        }
        self.grid=grid
    }
    func hit(_ point:CGPoint,zoom:CGFloat,pan:CGSize) -> HeatmapRenderTile? {
        guard zoom>0 else { return nil }
        let p=CGPoint(x:(point.x-pan.width)/zoom,y:(point.y-pan.height)/zoom)
        guard CGRect(origin:.zero,size:key.size).contains(p) else { return nil }
        let bucket=Int(floor(p.y/cell))*columns+Int(floor(p.x/cell))
        return grid[bucket]?.reversed().first(where:{tiles[$0].rect.contains(p)}).map {tiles[$0]}
    }
    /// Reuse the hit-test index to avoid walking the entire market while zoomed in.
    /// Keep original drawing order for overlapping section headers and stocks.
    func visibleTiles(in viewport:CGRect,zoom:CGFloat,pan:CGSize) -> [HeatmapRenderTile] {
        guard zoom.isFinite, zoom>0, pan.width.isFinite, pan.height.isFinite,
              !viewport.isEmpty else { return [] }
        let bounds=CGRect(origin:.zero,size:key.size)
        let logical=CGRect(x:(viewport.minX-pan.width)/zoom,y:(viewport.minY-pan.height)/zoom,
                           width:viewport.width/zoom,height:viewport.height/zoom).intersection(bounds)
        guard !logical.isNull, !logical.isEmpty else { return [] }
        if logical.contains(bounds) { return tiles }
        let x0=max(0,Int(floor(logical.minX/cell)))
        let x1=min(columns-1,Int(floor(logical.maxX/cell)))
        let y0=max(0,Int(floor(logical.minY/cell)))
        let y1=min(Int(ceil(key.size.height/cell))-1,Int(floor(logical.maxY/cell)))
        guard x0<=x1, y0<=y1 else { return [] }
        var indices=Set<Int>()
        for y in y0...y1 {
            for x in x0...x1 {
                if let bucket=grid[y*columns+x] { indices.formUnion(bucket) }
            }
        }
        return indices.sorted().compactMap { index in
            let tile=tiles[index]
            return tile.rect.intersects(logical) ? tile : nil
        }
    }
}

struct HeatmapRenderValues:Equatable {
    let rows:[String:HeatmapRenderRow]
    let groups:[String:Double]
    let groupPercents:[String:String]
    init(_ input:[HeatmapRenderRow]) {
        rows=Dictionary(input.map {($0.layout.stock.id,$0)},uniquingKeysWith:{first,_ in first})
        var sums:[String:(Double,Double)]=[:]
        for row in input {
            guard let group=row.layout.section, let v=row.value, v.isFinite,
                  let cap=row.capitalization, cap.isFinite, cap>0 else { continue }
            let old=sums[group] ?? (0,0)
            sums[group]=(old.0+v*cap,old.1+cap)
        }
        groups=sums.compactMapValues {$0.1>0 ? $0.0/$0.1 : nil}
        groupPercents=groups.mapValues {HeatmapTileLabel.formatPercent($0)}
    }
}

/// Bundled artwork is immutable for the lifetime of the process. Cache misses
/// as well as hits so drawing never repeatedly constructs file URLs.
struct HeatmapBadgePathCache {
    private var found:[String:URL]=[:]
    private var missing:Set<String>=[]
    let limit:Int
    init(limit:Int=4096) { self.limit=max(1,limit) }
    mutating func url(for symbol:String,resolve:(String)->URL?) -> URL? {
        let normalized=BadgeCatalog.normalized(symbol)
        if let url=found[normalized] { return url }
        if missing.contains(normalized) { return nil }
        if found.count+missing.count>=limit {
            found.removeAll(keepingCapacity:true); missing.removeAll(keepingCapacity:true)
        }
        let url=resolve(normalized)
        if let url { found[normalized]=url } else { missing.insert(normalized) }
        return url
    }
}

/// Decode each badge into a small image once. Rendering only reads the cache.
@MainActor final class HeatmapBadgeImages:ObservableObject {
    static let shared=HeatmapBadgeImages()
    private let cache=NSCache<NSString,CGImage>()
    private var pending=Set<String>()
    private var paths=HeatmapBadgePathCache()
    @Published private(set) var revision=0
    private init() { cache.countLimit=2048 }
    private func key(_ symbol:String) -> String {
        symbol.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of:".",with:"_").replacingOccurrences(of:"-",with:"_")
    }
    private func path(_ symbol:String) -> URL? {
        paths.url(for:symbol,resolve:HeatmapBadgeArtwork.url(for:))
    }
    func hasImage(_ symbol:String) -> Bool { path(symbol) != nil }
    func image(_ symbol:String) -> CGImage? { cache.object(forKey:key(symbol) as NSString) }
    func prepare(_ symbols:[String]) async {
        let jobs=Set(symbols.map(BadgeCatalog.normalized)).compactMap { symbol -> (String,URL)? in
            let k=key(symbol)
            guard let path=path(symbol), cache.object(forKey:k as NSString)==nil, !pending.contains(k) else { return nil }
            return (k,path)
        }
        guard !jobs.isEmpty else { return }
        pending.formUnion(jobs.map {$0.0})
        let decoded=await Task.detached(priority:.utility) {
            jobs.compactMap { key,path -> (String,CGImage)? in
                guard let source=CGImageSourceCreateWithURL(path as CFURL,nil),
                      let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:96,
                        kCGImageSourceShouldCacheImmediately:true
                      ] as CFDictionary) else { return nil }
                return (key,image)
            }
        }.value
        pending.subtract(jobs.map {$0.0})
        for (key,image) in decoded { cache.setObject(image,forKey:key as NSString) }
        if !decoded.isEmpty { revision+=1 }
    }
}

struct HeatmapCanvasView:View,Equatable {
    let layout:HeatmapRenderLayout
    let values:HeatmapRenderValues
    let zoom:CGFloat
    let pan:CGSize
    let dark:Bool
    let highlight:Bool
    @ObservedObject var images=HeatmapBadgeImages.shared
    static func ==(a:Self,b:Self) -> Bool {
        // Gesture frames usually change only the viewport. Short-circuit before
        // comparing the full market's layout and value dictionaries.
        a.zoom==b.zoom && a.pan==b.pan && a.dark==b.dark && a.highlight==b.highlight &&
            a.layout.key==b.layout.key && a.values==b.values
    }
    var body:some View {
        let _=images.revision
        Canvas { context,size in
            let viewport=CGRect(origin:.zero,size:size)
            for tile in layout.visibleTiles(in:viewport,zoom:zoom,pan:pan) {
                let screen=HeatmapViewport.screenRect(tile.rect,zoom:zoom,pan:pan)
                let r=HeatmapViewport.inset(screen)
                guard r.intersects(viewport), r.width>0, r.height>0 else { continue }
                let row=values.rows[tile.id]
                let value=tile.kind == .stock ? row?.value : values.groups[tile.id]
                let color=HeatmapPalette.displayColor(value,dark:dark)
                context.fill(Path(r),with:.color(tile.kind == .header ? color.opacity(0.8) : color))
                if tile.kind == .header {
                    let label=HeatmapHeaderLabel(title:tile.title,width:r.width,height:r.height)
                    let title=label.fitted, k=HeatmapTileStack.pointsPerDP
                    if !title.isEmpty {
                        var drawing=context
                        HeatmapCanvasTypography.drawLeading(title,size:label.size,x:r.minX+4*k,
                            baseline:r.midY+label.size*0.34,in:&drawing)
                        if label.showArrow {
                            let side=CGFloat(min(14,Int(r.height/k)-1))*k
                            HeatmapCanvasTypography.drawNext(in:CGRect(x:r.maxX-side-2*k,y:r.midY-side/2,
                                width:side,height:side),context:&drawing)
                        }
                    }
                    continue
                }
                if highlight && row?.favorite != true && tile.kind == .stock {
                    context.fill(Path(r),with:.color(.black.opacity(0.48)))
                }
                let stock=tile.kind == .stock ? tile.stock : CatalogStock(id:tile.id,name:tile.title,group:tile.id)
                let percent=tile.kind == .stock ? row?.percent ?? "—" : values.groupPercents[tile.id] ?? "—"
                let label=HeatmapTileLabel(stock:stock,value:value,width:r.width,height:r.height,
                                           group:tile.kind != .stock,cachedPercent:percent)
                let spec=label.resolve(hasLogo:tile.kind == .stock && images.hasImage(stock.id))
                let stack=HeatmapTileStack(spec:spec,bounds:r)
                if let rect=stack.logoRect, let image=images.image(stock.id) {
                    var clipped=context
                    clipped.clip(to:Path(ellipseIn:rect))
                    clipped.draw(Image(decorative:image,scale:1),in:rect)
                }
                var textContext=context
                textContext.clip(to:Path(r))
                HeatmapCanvasTypography.drawText(spec,percent:label.percent,stack:stack,in:&textContext)
                if highlight && row?.favorite==true && tile.kind == .stock {
                    context.stroke(Path(r.insetBy(dx:0.75,dy:0.75)),with:.color(.white),lineWidth:1.5)
                    if r.width>=35 && r.height>=30 {
                        context.draw(Text(Image(systemName:"star.fill")).font(.system(size:10)).foregroundColor(.white),
                                     at:CGPoint(x:r.maxX-3,y:r.minY+3),anchor:.topTrailing)
                    }
                }
            }
        }
        .task(id:layout.key) { await images.prepare(layout.tiles.filter {$0.kind == .stock}.map(\.id)) }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("市场热力图")
        .accessibilityValue("\(values.rows.count) 只标的")
    }
}
