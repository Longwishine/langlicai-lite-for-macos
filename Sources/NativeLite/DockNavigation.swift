import SwiftUI
import AppKit
import QuartzCore

enum DockNavigationLayout {
    static let maxWidth=LiteContentLayout.androidPoints(560)
    static let horizontalInset=LiteContentLayout.androidPoints(4)
    static let height=LiteContentLayout.androidPoints(62)
    static let lensHeight=LiteContentLayout.androidPoints(54)
    static func slot(width:CGFloat,count:Int) -> CGFloat {
        max(1,width/CGFloat(max(1,count)))
    }
    static func center(index:Int,width:CGFloat,count:Int) -> CGFloat {
        slot(width:width,count:count)*(CGFloat(index)+0.5)
    }
    static func lensWidth(slot:CGFloat) -> CGFloat { max(1,slot-2*horizontalInset) }
    static func clampedX(_ x:CGFloat,width:CGFloat,count:Int) -> CGFloat {
        let s=slot(width:width,count:count)
        return min(s*(CGFloat(max(1,count))-0.5),max(s*0.5,x))
    }
    static func index(at x:CGFloat,width:CGFloat,count:Int) -> Int {
        min(max(0,count-1),max(0,Int(x/slot(width:width,count:count))))
    }
}

// Prefer AppKit's public Liquid Glass view on macOS 26. Looking up the
// public class lets builds made with the macOS 15 SDK use it on newer systems.
// The fallback remains available when the class or its required API is absent.
enum DockMaterialSurface {
    static func makeSystemGlass(viewType:NSView.Type?) -> NSView? {
        guard let viewType else { return nil }
        let view=viewType.init(frame:.zero)
        let radius=NSSelectorFromString("setCornerRadius:")
        let interactive=NSSelectorFromString("setEffectIsInteractive:")
        let content=NSSelectorFromString("setContentView:")
        guard view.responds(to:radius), view.responds(to:interactive),
              view.responds(to:content) else { return nil }
        view.setValue(NSNumber(value:29.0),forKey:"cornerRadius")
        // Pointer capture drives the retained lens and its light. Avoid a
        // second system interaction effect underneath it.
        view.setValue(false,forKey:"effectIsInteractive")
        return view
    }
    static func embed(_ content:NSView,in surface:NSView) {
        if surface is NSVisualEffectView {
            surface.superview?.addSubview(content)
        } else {
            // AppKit guarantees glass composition for contentView only.
            content.frame=surface.bounds
            content.autoresizingMask=[.width,.height]
            surface.setValue(content,forKey:"contentView")
        }
    }
    static func make() -> NSView {
        if #available(macOS 26.0, *),
           let type=NSClassFromString("NSGlassEffectView") as? NSView.Type,
           let glass=makeSystemGlass(viewType:type) { return glass }
        let material=NSVisualEffectView()
        material.material = .hudWindow
        material.blendingMode = .withinWindow
        material.state = .active
        material.wantsLayer=true
        material.layer?.cornerRadius=29
        material.layer?.masksToBounds=true
        return material
    }
}

// One backdrop surface and a small retained Core Animation layer tree.
// Pointer motion stays in AppKit, outside SwiftUI's view invalidation path.
final class DockGlassView:NSView {
    private final class Decoration:NSView {
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
    }
    private let material=DockMaterialSurface.make()
    private let decoration=Decoration()
    private let lens=CALayer()
    private let sheen=CAGradientLayer()
    private let rim=CAGradientLayer()
    let glint=CAGradientLayer()
    private let rimMask=CAShapeLayer()
    private var selected=0
    private var count=LitePage.allCases.count
    private var dark=false
    private var transparent=false
    private var configured=false
    private var reduced=false
    private var resizing=false
    private var trackingX:CGFloat?
    private var lastSize=CGSize.zero
    private var lensSize=CGSize.zero

    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.cornerRadius=29
        // A fixed shadow path avoids deriving a shadow from the changing
        // contents of the entire dock on every selection.
        layer?.masksToBounds=false
        layer?.shadowColor=NSColor.black.cgColor
        layer?.shadowRadius=12
        layer?.shadowOffset=CGSize(width:0,height:-5)
        addSubview(material)
        // AppKit owns the backing layers of subviews. A separate view keeps
        // the decoration above the visual-effect surface during layer updates.
        decoration.wantsLayer=true
        decoration.layer?.cornerRadius=29
        decoration.layer?.masksToBounds=true
        DockMaterialSurface.embed(decoration,in:material)
        decoration.layer?.addSublayer(lens)
        lens.cornerRadius=25
        lens.masksToBounds=false
        lens.addSublayer(sheen)
        sheen.cornerRadius=25
        sheen.startPoint=CGPoint(x:0.12,y:1)
        sheen.endPoint=CGPoint(x:0.82,y:0)
        lens.addSublayer(rim)
        rim.startPoint=CGPoint(x:0.15,y:1)
        rim.endPoint=CGPoint(x:0.8,y:0)
        rimMask.fillColor=NSColor.clear.cgColor
        rimMask.strokeColor=NSColor.white.cgColor
        rimMask.lineWidth=1
        rim.mask=rimMask
        // The interaction highlight is a retained radial gradient. Moving its
        // origin never creates another backdrop or requests a new blur pass.
        glint.type = .radial
        glint.cornerRadius=25
        glint.masksToBounds=true
        glint.colors=[NSColor(white:1,alpha:0.48).cgColor,
                      NSColor(white:1,alpha:0.12).cgColor,
                      NSColor(white:1,alpha:0).cgColor]
        glint.locations=[0,0.42,1]
        glint.opacity=0
        lens.addSublayer(glint)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }

    func configure(page:Int,dark:Bool,transparent:Bool,reduced:Bool,resizing:Bool) {
        let changed=selected != page
        let stopMotion=(reduced && !self.reduced) || (resizing && !self.resizing)
        let paletteChanged = !configured || self.dark != dark || self.transparent != transparent || self.resizing != resizing
        selected=page
        self.dark=dark
        self.transparent=transparent
        self.reduced=reduced
        self.resizing=resizing
        configured=true
        if reduced || transparent || resizing {
            glint.removeAnimation(forKey:"interactionFade")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            glint.opacity=0
            CATransaction.commit()
        }
        if paletteChanged {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            material.isHidden=transparent || resizing
            layer?.shadowOpacity=resizing ? 0 : 0.22
            decoration.layer?.backgroundColor=NSColor(white:dark ? 0.10 : 0.96,alpha:transparent || resizing ? 0.96 : 0.28).cgColor
            let top=NSColor(white:1,alpha:dark ? 0.32 : 0.92)
            let middle=NSColor(white:dark ? 0.28 : 0.88,alpha:dark ? 0.88 : 0.95)
            let bottom=NSColor(white:dark ? 0.16 : 0.95,alpha:0.96)
            sheen.colors=[top.cgColor,middle.cgColor,bottom.cgColor]
            sheen.locations=[0,0.52,1]
            rim.colors=[NSColor(white:1,alpha:dark ? 0.65 : 1).cgColor,
                        NSColor(white:1,alpha:0.12).cgColor,
                        NSColor(white:1,alpha:dark ? 0.22 : 0.76).cgColor]
            rim.locations=[0,0.55,1]
            lens.shadowColor=NSColor.black.cgColor
            lens.shadowOpacity=resizing ? 0 : (dark ? 0.35 : 0.18)
            lens.shadowRadius=3
            lens.shadowOffset=CGSize(width:0,height:-2)
            CATransaction.commit()
        }
        if stopMotion {
            place(x:trackingX ?? targetX,pressed:trackingX != nil,velocity:0,animated:false)
        } else if changed && trackingX == nil {
            place(x:targetX,pressed:false,velocity:0,animated:!reduced && !resizing)
        }
    }
    private var targetX:CGFloat {
        DockNavigationLayout.center(index:selected,width:bounds.width,count:count)
    }
    override func layout() {
        super.layout()
        guard bounds.size != lastSize else { return }
        lastSize=bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        material.frame=bounds
        if material is NSVisualEffectView { decoration.frame=bounds }
        layer?.shadowPath=CGPath(roundedRect:bounds,cornerWidth:29,cornerHeight:29,transform:nil)
        CATransaction.commit()
        if let x=trackingX {
            trackingX=DockNavigationLayout.clampedX(x,width:bounds.width,count:count)
            place(x:trackingX ?? targetX,pressed:true,velocity:0,animated:false)
        } else {
            place(x:targetX,pressed:false,velocity:0,animated:false)
        }
    }
    private func place(x:CGFloat,pressed:Bool,velocity:CGFloat,animated:Bool) {
        let slot=DockNavigationLayout.slot(width:bounds.width,count:count)
        let width=DockNavigationLayout.lensWidth(slot:slot)
        let speed=reduced ? 0 : min(1,abs(velocity)/920)
        let size=CGSize(width:width,height:DockNavigationLayout.lensHeight)
        let center=CGPoint(x:x,y:bounds.midY)
        let deform=pressed && !reduced
        let scale=CATransform3DMakeScale(deform ? 1.10+speed*0.10 : 1,
                                        deform ? 1.08-speed*0.05 : 1,1)
        // Presentation-layer reads are only needed when interrupting a spring.
        // Drag events can arrive at high frequency without querying the renderer.
        let presentation=animated && !reduced ? lens.presentation() : nil
        let oldPosition=animated ? (presentation?.position ?? lens.position) : .zero
        let oldTransform=animated ? (presentation?.transform ?? lens.transform) : CATransform3DIdentity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if lensSize != size {
            lensSize=size
            lens.bounds=CGRect(origin:.zero,size:size)
            sheen.frame=lens.bounds
            rim.frame=lens.bounds
            glint.frame=lens.bounds
            rimMask.frame=lens.bounds
            rimMask.path=CGPath(roundedRect:lens.bounds.insetBy(dx:0.5,dy:0.5),cornerWidth:24.5,cornerHeight:24.5,transform:nil)
        }
        lens.position=center
        lens.transform=scale
        CATransaction.commit()
        if !animated || reduced {
            lens.removeAnimation(forKey:"position")
            lens.removeAnimation(forKey:"transform")
            return
        }
        let move=CASpringAnimation(keyPath:"position")
        move.fromValue=NSValue(point:oldPosition)
        move.toValue=NSValue(point:center)
        move.mass=1; move.stiffness=330; move.damping=26
        move.duration=move.settlingDuration
        lens.add(move,forKey:"position")
        let squash=CASpringAnimation(keyPath:"transform")
        squash.fromValue=NSValue(caTransform3D:oldTransform)
        squash.toValue=NSValue(caTransform3D:scale)
        squash.mass=1; squash.stiffness=360; squash.damping=23
        squash.duration=squash.settlingDuration
        lens.add(squash,forKey:"transform")
    }
    private func light(at point:CGPoint,visible:Bool,animated:Bool) {
        let bounds=lens.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let x=min(1,max(0,(point.x-lens.position.x)/bounds.width+0.5))
        let y=min(1,max(0,(point.y-lens.position.y)/bounds.height+0.5))
        let previous=animated ? (glint.presentation()?.opacity ?? glint.opacity) : glint.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glint.startPoint=CGPoint(x:x,y:y)
        glint.endPoint=CGPoint(x:x+0.65,y:y+0.95)
        glint.opacity=visible && !reduced && !transparent && !resizing ? 1 : 0
        CATransaction.commit()
        if animated && !reduced && !transparent && !resizing {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=previous
            fade.toValue=glint.opacity
            fade.duration=visible ? 0.12 : 0.24
            fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
            glint.add(fade,forKey:"interactionFade")
        } else {
            glint.removeAnimation(forKey:"interactionFade")
        }
    }
    func track(x:CGFloat,velocity:CGFloat,point:CGPoint?=nil) {
        let clamped=DockNavigationLayout.clampedX(x,width:bounds.width,count:count)
        trackingX=clamped
        place(x:clamped,pressed:true,velocity:velocity,animated:false)
        if let point { light(at:point,visible:true,animated:false) }
    }
    func beginPress(at point:CGPoint) {
        place(x:targetX,pressed:true,velocity:0,animated:!reduced && !resizing)
        light(at:point,visible:true,animated:true)
    }
    func finish(page:Int) {
        light(at:CGPoint(x:lens.position.x,y:lens.position.y),visible:false,animated:true)
        trackingX=nil
        selected=page
        place(x:targetX,pressed:false,velocity:0,animated:!reduced && !resizing)
    }
}

private final class DockBridge:ObservableObject {
    weak var glass:DockGlassView?
}

private struct DockGlassSurface:NSViewRepresentable {
    let bridge:DockBridge
    let page:Int
    let dark:Bool
    let transparent:Bool
    let reduced:Bool
    let resizing:Bool
    func makeNSView(context:Context) -> DockGlassView {
        let view=DockGlassView(frame:.zero)
        bridge.glass=view
        return view
    }
    func updateNSView(_ view:DockGlassView,context:Context) {
        view.configure(page:page,dark:dark,transparent:transparent,reduced:reduced,resizing:resizing)
    }
}

private struct DockPointerCapture:NSViewRepresentable {
    let bridge:DockBridge
    let selected:Int
    let hover:(Int?)->Void
    let select:(Int)->Void
    func makeNSView(context:Context) -> Reader {
        Reader(bridge:bridge,selected:selected,hover:hover,select:select)
    }
    func updateNSView(_ view:Reader,context:Context) {
        view.selected=selected
        view.hover=hover
        view.select=select
    }
    final class Reader:NSView {
        let bridge:DockBridge
        var selected:Int
        var hover:(Int?)->Void
        var select:(Int)->Void
        private var down:CGPoint?
        private var last:CGPoint?
        private var lastTime:TimeInterval=0
        private var hovered:Int?
        private var dragging=false
        private let count=LitePage.allCases.count
        init(bridge:DockBridge,selected:Int,hover:@escaping (Int?)->Void,select:@escaping (Int)->Void) {
            self.bridge=bridge
            self.selected=selected
            self.hover=hover
            self.select=select
            super.init(frame:.zero)
        }
        required init?(coder:NSCoder) { fatalError() }
        override var acceptsFirstResponder:Bool { true }
        override func mouseDown(with event:NSEvent) {
            let p=convert(event.locationInWindow,from:nil)
            down=p; last=p; lastTime=event.timestamp
            dragging=false
            glass?.beginPress(at:p)
        }
        override func mouseDragged(with event:NSEvent) {
            guard down != nil else { return }
            let p=convert(event.locationInWindow,from:nil)
            if let down, !dragging {
                guard hypot(p.x-down.x,p.y-down.y) >= 5 else { return }
                dragging=true
            }
            let dt=max(0.001,event.timestamp-lastTime)
            let velocity=(p.x-(last?.x ?? p.x))/CGFloat(dt)
            last=p; lastTime=event.timestamp
            glass?.track(x:p.x,velocity:velocity,point:p)
            let index=DockNavigationLayout.index(at:p.x,width:bounds.width,count:count)
            if hovered != index {
                hovered=index
                hover(index)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
            }
        }
        override func mouseUp(with event:NSEvent) {
            guard down != nil else { return }
            let p=convert(event.locationInWindow,from:nil)
            let inside=p.y >= -30 && p.y <= bounds.height+30 && p.x >= -30 && p.x <= bounds.width+30
            let index=inside ? DockNavigationLayout.index(at:p.x,width:bounds.width,count:count) : selected
            glass?.finish(page:index)
            down=nil; last=nil; hovered=nil; dragging=false
            hover(nil)
            if inside { select(index) }
        }
        private var glass:DockGlassView? { bridge.glass }
        override func viewWillMove(toWindow newWindow:NSWindow?) {
            if newWindow == nil && down != nil {
                glass?.finish(page:selected)
                down=nil
                hover(nil)
            }
            super.viewWillMove(toWindow:newWindow)
        }
    }
}

private struct DockGlyph:View,Equatable {
    let page:LitePage
    let active:Bool
    var body:some View { NavGlyph(page:page,active:active) }
}

struct DockNavigation:View {
    let page:LitePage
    let select:(LitePage)->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hover:Int?
    @StateObject private var bridge=DockBridge()
    @State private var liveResizing=false
    private let pages=LitePage.allCases
    var body:some View {
        ZStack {
            DockGlassSurface(bridge:bridge,page:page.rawValue,dark:scheme == .dark,transparent:reduceTransparency,reduced:reduceMotion,resizing:liveResizing)
                .allowsHitTesting(false)
            HStack(spacing:0) {
                ForEach(pages,id:\.rawValue) { item in
                    Button { select(item) } label: {
                        DockGlyph(page:item,active:(hover ?? page.rawValue)==item.rawValue).equatable()
                            .scaleEffect(hover==item.rawValue && !reduceMotion ? 1.10 : 1)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(item.title).help(item.title)
                }
            }
            DockPointerCapture(bridge:bridge,selected:page.rawValue,hover:{ value in
                if hover != value { hover=value }
            },select:{ index in
                // Retaps are delivered as well, so the news tab can handle
                // its double-tap reset through the same navigation action.
                if pages.indices.contains(index) { select(pages[index]) }
            }).accessibilityHidden(true)
        }
        .frame(height:DockNavigationLayout.height)
        .background { LiveResizeObserver { liveResizing=$0 }.allowsHitTesting(false) }
        .onDisappear { hover=nil }
    }
}
