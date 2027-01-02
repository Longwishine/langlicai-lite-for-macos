import AppKit
import SwiftUI

enum ThemeRevealGeometry {
    static let duration:TimeInterval=0.56
    static func origin(_ point:CGPoint,in size:CGSize) -> CGPoint {
        guard point.x.isFinite,point.y.isFinite else { return CGPoint(x:size.width/2,y:size.height/2) }
        return CGPoint(x:min(size.width,max(0,point.x)),y:min(size.height,max(0,point.y)))
    }
    static func dimensions(origin:CGPoint,size:CGSize) -> (radius:CGFloat,feather:CGFloat) {
        let p=origin
        let radius=max(hypot(p.x,p.y),hypot(size.width-p.x,p.y),
                       hypot(p.x,size.height-p.y),hypot(size.width-p.x,size.height-p.y))
        return (radius,max(54,radius*0.16))
    }
    /// Android's reveal uses the cubic Bézier (0.22, 1, 0.36, 1).
    static func progress(_ time:Double) -> CGFloat {
        let x=min(1,max(0,time))
        func bezier(_ t:Double,_ a:Double,_ b:Double) -> Double {
            let u=1-t
            return 3*u*u*t*a+3*u*t*t*b+t*t*t
        }
        var low=0.0,high=1.0
        for _ in 0..<16 {
            let mid=(low+high)/2
            if bezier(mid,0.22,0.36)<x { low=mid } else { high=mid }
        }
        return CGFloat(bezier((low+high)/2,1,1))
    }
}

/// Capture the current window once, then reveal the new appearance from the click.
@MainActor enum ThemeReveal {
    static func change(to mode:String,apply:()->Void) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let window=NSApp.keyWindow, let content=window.contentView,
              content.bounds.width>0,content.bounds.height>0 else { apply(); return }
        content.subviews.filter { $0 is ThemeRevealView }.forEach { $0.removeFromSuperview() }
        guard let bitmap=content.bitmapImageRepForCachingDisplay(in:content.bounds) else { apply(); return }
        content.cacheDisplay(in:content.bounds,to:bitmap)
        let image=NSImage(size:content.bounds.size)
        image.addRepresentation(bitmap)
        let mouse=content.convert(window.mouseLocationOutsideOfEventStream,from:nil)
        let local=content.isFlipped ? mouse : CGPoint(x:mouse.x,y:content.bounds.height-mouse.y)
        let point=content.bounds.contains(mouse) ? local : CGPoint(x:content.bounds.midX,y:content.bounds.midY)
        let dark=mode=="dark" || (mode=="system" && NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua)
        let overlay=ThemeRevealView(frame:content.bounds,image:image,origin:point,dark:dark)
        overlay.autoresizingMask=[.width,.height]
        content.addSubview(overlay,positioned:.above,relativeTo:nil)
        apply()
        overlay.start()
    }
}

@MainActor private final class ThemeRevealView:NSView {
    private let image:NSImage
    private let origin:CGPoint
    private let dark:Bool
    private var progress:CGFloat=0
    private var startTime:TimeInterval=0
    private var timer:Timer?
    init(frame:NSRect,image:NSImage,origin:CGPoint,dark:Bool) {
        self.image=image; self.origin=ThemeRevealGeometry.origin(origin,in:frame.size); self.dark=dark
        super.init(frame:frame)
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { fatalError() }
    override var isFlipped:Bool { true }
    override var isOpaque:Bool { false }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    func start() {
        startTime=ProcessInfo.processInfo.systemUptime
        let timer=Timer(timeInterval:1/60.0,target:self,selector:#selector(tick),userInfo:nil,repeats:true)
        self.timer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    @objc private func tick() {
        let elapsed=ProcessInfo.processInfo.systemUptime-startTime
        if elapsed>=ThemeRevealGeometry.duration { finish(); return }
        progress=ThemeRevealGeometry.progress(elapsed/ThemeRevealGeometry.duration)
        needsDisplay=true
    }
    private func finish() {
        timer?.invalidate(); timer=nil
        removeFromSuperview()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window==nil { timer?.invalidate(); timer=nil }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let c=NSGraphicsContext.current?.cgContext else { return }
        let size=bounds.size, point=ThemeRevealGeometry.origin(origin,in:size)
        let dimensions=ThemeRevealGeometry.dimensions(origin:point,size:size)
        let radius=(dimensions.radius+dimensions.feather)*progress
        c.saveGState()
        c.beginTransparencyLayer(auxiliaryInfo:nil)
        image.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        if radius>0.5 {
            c.setBlendMode(.destinationOut)
            let black=CGColor(gray:0,alpha:1), clear=CGColor(gray:0,alpha:0)
            let inner=min(0.96,max(0,(radius-dimensions.feather)/radius))
            if let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceGray(),colors:[black,black,clear] as CFArray,
                                       locations:[0,inner,1]) {
                c.drawRadialGradient(gradient,startCenter:point,startRadius:0,endCenter:point,endRadius:radius,options:[])
            }
            c.setBlendMode(.normal)
        }
        c.endTransparencyLayer()
        if radius>0.5 {
            c.setStrokeColor(CGColor(gray:dark ? 1 : 0,alpha:(1-progress)*34/255))
            c.setLineWidth(dimensions.feather*0.35)
            c.strokeEllipse(in:CGRect(x:point.x-max(1,radius-dimensions.feather*0.45),
                y:point.y-max(1,radius-dimensions.feather*0.45),width:2*max(1,radius-dimensions.feather*0.45),
                height:2*max(1,radius-dimensions.feather*0.45)))
        }
        c.restoreGState()
    }
}
