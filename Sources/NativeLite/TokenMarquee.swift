import SwiftUI
import AppKit
import QuartzCore
import ImageIO

enum TokenCellReuse {
    /// The marquee advances one slot at a time in either direction.
    static func rotation(previous:[String],next:[String]) -> Int {
        guard previous.count==next.count, previous.count>1, previous != next else { return 0 }
        if previous.dropFirst().elementsEqual(next.dropLast()) { return 1 }
        if previous.dropLast().elementsEqual(next.dropFirst()) { return -1 }
        return 0
    }
}

/// Decode the small marquee artwork off the UI thread. Slot reuse checks the
/// symbol again when the image arrives, so a late decode cannot change a new slot.
private final class TokenArtworkCache {
    static let shared=TokenArtworkCache()
    private let images=NSCache<NSString,CGImage>()
    private let queue:OperationQueue={
        let q=OperationQueue()
        q.name="Token artwork decoding"
        q.maxConcurrentOperationCount=2
        q.qualityOfService = .utility
        return q
    }()
    // Accessed on the main thread, along with the completion callbacks.
    private var pending:[String:[(CGImage?)->Void]]=[:]
    private var missing:Set<String>=[]
    private init() { images.countLimit=600 }
    func image(_ symbol:String,completion:@escaping (CGImage?)->Void) {
        let key=BadgeCatalog.resourceKey(symbol)
        if let image=images.object(forKey:key as NSString) { completion(image); return }
        if missing.contains(key) { completion(nil); return }
        if pending[key] != nil { pending[key]?.append(completion); return }
        guard let url=TokenArtworkCatalog.url(for:symbol) ?? BadgeCatalog.bundled.url(for:symbol) else {
            missing.insert(key); completion(nil); return
        }
        pending[key]=[completion]
        queue.addOperation { [weak self] in
            let options:[String:Any]=[
                kCGImageSourceCreateThumbnailFromImageAlways as String:true,
                kCGImageSourceCreateThumbnailWithTransform as String:true,
                kCGImageSourceThumbnailMaxPixelSize as String:128,
                kCGImageSourceShouldCacheImmediately as String:true
            ]
            let image=CGImageSourceCreateWithURL(url as CFURL,nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex($0,0,options as CFDictionary)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let image { self.images.setObject(image,forKey:key as NSString) }
                else { self.missing.insert(key) }
                let callbacks=self.pending.removeValue(forKey:key) ?? []
                for callback in callbacks { callback(image) }
            }
        }
    }
}

/// Android's rendered, circular 192 px badges for the home token pools.
/// Several symbols can share the same rendered issuer artwork.
enum TokenArtworkCatalog {
    private static let files:[String:String] = {
        guard let url=NativeResources.bundle.url(forResource:"token-badges",withExtension:"json"),
              let data=try? Data(contentsOf:url),
              let map=try? JSONDecoder().decode([String:String].self,from:data) else { return [:] }
        return map
    }()
    static func url(for symbol:String) -> URL? {
        guard let name=files[symbol], name.count==64,
              name.allSatisfy({$0.isHexDigit}),
              let root=NativeResources.bundle.resourceURL else { return nil }
        return root.appendingPathComponent("TokenBadges").appendingPathComponent(name+".png")
    }
}

struct TokenMarquee:NSViewRepresentable {
    let rows:[[String]]
    let running:Bool
    let select:(String)->Void
    func makeNSView(context:Context) -> TokenMarqueeView { TokenMarqueeView() }
    func updateNSView(_ view:TokenMarqueeView,context:Context) {
        view.configure(rows:rows,running:running,select:select)
    }
    static func dismantleNSView(_ view:TokenMarqueeView,coordinator:()) { view.stop() }
}

final class TokenMarqueeView:NSView {
    private var rows:[[String]]=[]
    private var strips:[CALayer]=[]
    private var cells:[[CALayer]]=[]
    private var labels:[[String]]=[]
    private var select:((String)->Void)?
    private var timer:Timer?
    private var elapsed:CFTimeInterval=0
    private var started:CFTimeInterval?
    private var isRunning=false
    private var downSymbol:String?
    private let fade=CAGradientLayer()
    private var slot:CGFloat { TokenMotion.marqueeSlot(width:bounds.width) }
    private let rowHeight:CGFloat=70*TokenMotion.displayScale
    private let coinSize:CGFloat=54*TokenMotion.displayScale
    private var resizing=false
    private var cellCount:Int { TokenMotion.marqueeCellCount(width:bounds.width) }
    private var lastLayoutSlot:CGFloat=0
    private func offset(_ motion:(index:Int,offset:CGFloat,duration:Double)) -> CGFloat {
        motion.offset / TokenMotion.slot * slot
    }
    override var isFlipped:Bool { true }

    init() {
        super.init(frame:.zero)
        wantsLayer=true
        layer?.isGeometryFlipped=true
        fade.colors=[NSColor.clear.cgColor,NSColor.black.cgColor,NSColor.black.cgColor,NSColor.clear.cgColor]
        fade.startPoint=CGPoint(x:0,y:0.5); fade.endPoint=CGPoint(x:1,y:0.5)
        layer?.mask=fade
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("动态标的池")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        // Width changes within the same cell count only resize the clips.
        // Keep the Core Animation strips and their current animation alive.
        if bounds.width>0, bounds.height>0, !strips.isEmpty,
           strips.count==rows.count, let count=cells.first?.count {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let grew=cellCount>count
            if grew { growCells(to:cellCount) }
            fade.frame=bounds
            let edge=min(0.25,TokenMotion.edgeWidth/max(1,bounds.width))
            fade.locations=[0,NSNumber(value:Double(edge)),NSNumber(value:Double(1-edge)),1]
            for (row,strip) in strips.enumerated() {
                strip.superlayer?.frame=CGRect(x:0,y:CGFloat(row)*rowHeight,width:bounds.width,height:rowHeight)
                if lastLayoutSlot != slot {
                    for (col,cell) in cells[row].enumerated() {
                        cell.frame.origin.x=CGFloat(col)*slot+(slot-coinSize)/2
                    }
                }
                if lastLayoutSlot != slot || grew {
                    let motion=TokenMotion.segment(elapsed:time,reverse:row%2==1,count:rows[row].count)
                    animate(strip:strip,row:row,count:cells[row].count,motion:motion)
                }
            }
            lastLayoutSlot=slot
            CATransaction.commit()
            if !resizing { setAccessibilityChildren(makeAccessibilityChildren()) }
            return
        }
        rebuild()
    }
    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        resizing=true
    }
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        resizing=false
        setAccessibilityChildren(makeAccessibilityChildren())
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuild()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        labels=[]; rebuild()
    }
    func configure(rows:[[String]],running:Bool,select:@escaping (String)->Void) {
        self.select=select
        let changed=self.rows != rows
        if changed {
            self.rows=rows; elapsed=0
            if started != nil { started=CACurrentMediaTime() }
            labels=[]
        }
        if isRunning != running {
            if running { started=CACurrentMediaTime() }
            else if let start=started { elapsed+=CACurrentMediaTime()-start; started=nil }
            isRunning=running
            rebuild()
        } else if changed { rebuild() }
    }
    private var time:CFTimeInterval { elapsed+(started.map {CACurrentMediaTime()-$0} ?? 0) }
    private func rebuild() {
        timer?.invalidate(); timer=nil
        guard let root=layer, bounds.width>0, bounds.height>0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        fade.frame=bounds
        let edge=min(0.25,TokenMotion.edgeWidth/max(1,bounds.width))
        fade.locations=[0,NSNumber(value:Double(edge)),NSNumber(value:Double(1-edge)),1]
        let requestedCount=cellCount
        let count=max(requestedCount,cells.first?.count ?? 0)
        if strips.count != rows.count {
            strips.forEach {$0.removeFromSuperlayer()}
            strips=[]; cells=[]; labels=[]
            for row in rows.indices {
                let clip=CALayer()
                clip.isGeometryFlipped=true; clip.masksToBounds=true
                clip.frame=CGRect(x:0,y:CGFloat(row)*rowHeight,width:bounds.width,height:rowHeight)
                let strip=CALayer(); strip.isGeometryFlipped=true
                clip.addSublayer(strip); root.addSublayer(clip)
                var rowCells:[CALayer]=[]
                for col in 0..<count {
                    let cell=makeCell(at:col)
                    strip.addSublayer(cell); rowCells.append(cell)
                }
                strips.append(strip); cells.append(rowCells)
            }
        }
        if let existing=cells.first?.count, count>existing { growCells(to:count) }
        let t=time
        for row in rows.indices {
            let strip=strips[row], clip=strip.superlayer!
            clip.frame=CGRect(x:0,y:CGFloat(row)*rowHeight,width:bounds.width,height:rowHeight)
            strip.removeAllAnimations()
            strip.transform=CATransform3DIdentity
            strip.frame=CGRect(x:0,y:0,width:CGFloat(count)*slot,height:rowHeight)
            let tokens=rows.indices.contains(row) ? rows[row] : []
            let motion=TokenMotion.segment(elapsed:t,reverse:row%2==1,count:tokens.count)
            let base=motion.index
            let names=(0..<count).map { col in tokens.isEmpty ? "" : tokens[(base+col)%tokens.count] }
            if labels.indices.contains(row) {
                let rotation=TokenCellReuse.rotation(previous:labels[row],next:names)
                if rotation != 0 {
                    if rotation>0 {
                        let cell=cells[row].removeFirst(), label=labels[row].removeFirst()
                        cells[row].append(cell); labels[row].append(label)
                    } else {
                        let cell=cells[row].removeLast(), label=labels[row].removeLast()
                        cells[row].insert(cell,at:0); labels[row].insert(label,at:0)
                    }
                    for (col,cell) in cells[row].enumerated() {
                        cell.frame.origin.x=CGFloat(col)*slot+(slot-coinSize)/2
                    }
                }
            }
            for col in 0..<count {
                let symbol=names[col]
                if !labels.indices.contains(row) || !labels[row].indices.contains(col) || labels[row][col] != symbol {
                    bind(cells[row][col],symbol:symbol)
                }
            }
            if labels.count<=row { labels.append(names) } else { labels[row]=names }
            animate(strip:strip,row:row,count:count,motion:motion)
        }
        lastLayoutSlot=slot
        CATransaction.commit()
        setAccessibilityChildren(makeAccessibilityChildren())
        if isRunning {
            let duration=TokenMotion.segment(elapsed:t,reverse:false,count:1).duration
            let next=Timer(timeInterval:max(0.001,duration),repeats:false) { [weak self] _ in self?.rebuild() }
            timer=next; RunLoop.main.add(next,forMode:.common)
        }
    }
    private func animate(strip:CALayer,row:Int,count:Int,motion:(index:Int,offset:CGFloat,duration:Double)) {
        strip.removeAnimation(forKey:"marquee")
        strip.transform=CATransform3DIdentity
        strip.frame=CGRect(x:0,y:0,width:CGFloat(count)*slot,height:rowHeight)
        let x = -offset(motion)
        strip.transform=CATransform3DMakeTranslation(x,0,0)
        if isRunning {
            let target:CGFloat=row%2==0 ? -slot : 0
            let anim=CABasicAnimation(keyPath:"transform.translation.x")
            anim.fromValue=x; anim.toValue=target
            anim.duration=max(0.001,motion.duration)
            anim.timingFunction=CAMediaTimingFunction(name:.linear)
            strip.add(anim,forKey:"marquee")
            strip.transform=CATransform3DMakeTranslation(target,0,0)
        }
    }
    private func makeCell(at col:Int) -> CALayer {
        let cell=CALayer()
        cell.frame=CGRect(x:CGFloat(col)*slot+(slot-coinSize)/2,y:(rowHeight-coinSize)/2,width:coinSize,height:coinSize)
        cell.cornerRadius=coinSize/2; cell.masksToBounds=true
        cell.contentsGravity = .resizeAspectFill
        cell.contentsScale=window?.backingScaleFactor ?? 2
        return cell
    }
    private func growCells(to count:Int) {
        for row in strips.indices {
            let old=cells[row].count
            guard count>old else { continue }
            for col in old..<count {
                let cell=makeCell(at:col)
                strips[row].addSublayer(cell)
                cells[row].append(cell)
                if labels.indices.contains(row), let last=labels[row].last,
                   !rows[row].isEmpty, let index=rows[row].firstIndex(of:last) {
                    let symbol=rows[row][(index+1)%rows[row].count]
                    bind(cell,symbol:symbol)
                    labels[row].append(symbol)
                } else if labels.indices.contains(row) {
                    labels[row].append("")
                }
            }
        }
    }
    private func bind(_ cell:CALayer,symbol:String) {
        cell.name=symbol
        cell.sublayers?.forEach {$0.removeFromSuperlayer()}
        cell.contents=nil
        cell.backgroundColor=NSColor.controlBackgroundColor.cgColor
        cell.borderWidth=0.65*TokenMotion.displayScale
        let dark=effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        cell.borderColor=(dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.086)).cgColor
        if !symbol.isEmpty {
            let text=CATextLayer()
            text.string=symbol
            text.font=NSFont.boldSystemFont(ofSize:symbol.count>4 ? 9 : 11)
            text.fontSize=symbol.count>4 ? 9 : 11
            text.foregroundColor=NSColor.labelColor.cgColor
            text.alignmentMode = .center; text.contentsScale=window?.backingScaleFactor ?? 2
            text.frame=CGRect(x:2,y:(coinSize-16)/2,width:coinSize-4,height:16)
            cell.addSublayer(text)
            TokenArtworkCache.shared.image(symbol) { [weak cell] image in
                guard let cell, cell.name==symbol, let image else { return }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                cell.sublayers?.forEach {$0.removeFromSuperlayer()}
                cell.contents=image
                CATransaction.commit()
            }
        }
    }
    private func symbol(at point:NSPoint) -> String? {
        guard bounds.contains(point) else { return nil }
        let row=Int(point.y/rowHeight)
        guard rows.indices.contains(row), !rows[row].isEmpty else { return nil }
        let motion=TokenMotion.segment(elapsed:time,reverse:row%2==1,count:rows[row].count)
        let offset=self.offset(motion)
        let col=Int(floor((point.x+offset)/slot)), tokens=rows[row]
        let base=motion.index
        return tokens[((base+col)%tokens.count+tokens.count)%tokens.count]
    }
    override func mouseDown(with event:NSEvent) { downSymbol=symbol(at:convert(event.locationInWindow,from:nil)) }
    override func mouseUp(with event:NSEvent) {
        if let symbol=downSymbol, bounds.contains(convert(event.locationInWindow,from:nil)) { select?(symbol) }
        downSymbol=nil
    }
    private func makeAccessibilityChildren() -> [NSAccessibilityElement] {
        guard let window else { return [] }
        var elements:[NSAccessibilityElement]=[]
        for row in rows.indices {
            let tokens=rows[row]; guard !tokens.isEmpty else { continue }
            let motion=TokenMotion.segment(elapsed:time,reverse:row%2==1,count:tokens.count)
            let offset=self.offset(motion), base=motion.index
            for col in 0..<max(0,Int(bounds.width/slot)+2) {
                let rect=CGRect(x:CGFloat(col)*slot-offset+(slot-coinSize)/2,y:CGFloat(row)*rowHeight+(rowHeight-coinSize)/2,width:coinSize,height:coinSize)
                guard rect.intersects(bounds) else { continue }
                let symbol=tokens[((base+col)%tokens.count+tokens.count)%tokens.count]
                let element=TokenAccessibilityElement(symbol:symbol,action:{ [weak self] in self?.select?(symbol) })
                element.setAccessibilityParent(self)
                element.setAccessibilityFrame(window.convertToScreen(convert(rect,to:nil)))
                elements.append(element)
            }
        }
        return elements
    }
    func stop() { timer?.invalidate(); timer=nil; isRunning=false; started=nil; strips.forEach {$0.removeAllAnimations()} }
    deinit { timer?.invalidate() }
}

private final class TokenAccessibilityElement:NSAccessibilityElement {
    private let action:()->Void
    init(symbol:String,action:@escaping ()->Void) {
        self.action=action
        super.init()
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityEnabled(true)
        setAccessibilityLabel(symbol+"，查看报价")
    }
    override func accessibilityPerformPress() -> Bool { action(); return true }
}
