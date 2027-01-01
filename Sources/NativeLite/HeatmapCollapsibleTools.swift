import SwiftUI
import AppKit

/// Screen-space geometry for the fullscreen map toolbar.
enum HeatmapToolsLayout {
    static let margin:CGFloat=8
    static let padding:CGFloat=4
    static let gap:CGFloat=4
    static let toggleWidth:CGFloat=40
    static let buttonWidth:CGFloat=34
    static let buttonHeight:CGFloat=34
    static var height:CGFloat { buttonHeight+2*padding }
    static func width(expanded:Bool,zoomed:Bool) -> CGFloat {
        let actions=expanded ? (zoomed ? 4 : 3) : 0
        return 2*padding+toggleWidth+CGFloat(actions)*(buttonWidth+gap)
    }
    /// The map should exclude only this rectangle from tile hit testing.
    static func hitRect(in size:CGSize,expanded:Bool,zoomed:Bool) -> CGRect {
        let w=min(max(0,size.width-2*margin),width(expanded:expanded,zoomed:zoomed))
        let h=min(max(0,size.height-2*margin),height)
        return CGRect(x:max(0,size.width-margin-w),y:margin,width:w,height:h)
    }
}

/// Pointer exit closes the toolbar. Explicit activation also works without a pointer.
struct HeatmapToolsDisclosure:Equatable {
    private(set) var hovering=false
    private(set) var activated=false
    private(set) var suppressHover=false
    var expanded:Bool { activated || (hovering && !suppressHover) }
    mutating func hover(_ inside:Bool) {
        hovering=inside
        if !inside { activated=false; suppressHover=false }
    }
    mutating func toggle() {
        if expanded {
            activated=false
            suppressHover=hovering
        } else {
            activated=true
            suppressHover=false
        }
    }
}

private enum HeatmapToolGlyph {
    case minus, plus, reset, exit, more
    func draw(in context:GraphicsContext,size:CGSize) {
        let scale=min(size.width,size.height)/24
        var c=context
        c.translateBy(x:(size.width-24*scale)/2,y:(size.height-24*scale)/2)
        c.scaleBy(x:scale,y:scale)
        func line(_ points:[CGPoint]) {
            guard let first=points.first else { return }
            var p=Path(); p.move(to:first)
            for point in points.dropFirst() { p.addLine(to:point) }
            c.stroke(p,with:.color(.white),style:StrokeStyle(lineWidth:1.8,lineCap:.round,lineJoin:.round))
        }
        switch self {
        case .minus: line([CGPoint(x:5,y:12),CGPoint(x:19,y:12)])
        case .plus:
            line([CGPoint(x:5,y:12),CGPoint(x:19,y:12)])
            line([CGPoint(x:12,y:5),CGPoint(x:12,y:19)])
        case .reset:
            var arc=Path()
            arc.addArc(center:CGPoint(x:12,y:12),radius:7,startAngle:.degrees(210),endAngle:.degrees(165),clockwise:false)
            c.stroke(arc,with:.color(.white),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
            line([CGPoint(x:3,y:5),CGPoint(x:3,y:10),CGPoint(x:8,y:10)])
        case .exit:
            line([CGPoint(x:3,y:9),CGPoint(x:9,y:9),CGPoint(x:9,y:3)])
            line([CGPoint(x:15,y:3),CGPoint(x:15,y:9),CGPoint(x:21,y:9)])
            line([CGPoint(x:3,y:15),CGPoint(x:9,y:15),CGPoint(x:9,y:21)])
            line([CGPoint(x:15,y:21),CGPoint(x:15,y:15),CGPoint(x:21,y:15)])
        case .more:
            for x in [6.0,12,18] {
                c.fill(Path(ellipseIn:CGRect(x:x-1.6,y:10.4,width:3.2,height:3.2)),with:.color(.white))
            }
        }
    }
}

private struct HeatmapToolPressStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:configuration.isPressed)
    }
}

/// Tracking remains active over the entire changing toolbar. A click
/// elsewhere also dismisses an explicitly opened toolbar.
private struct HeatmapToolsPointerTracker:NSViewRepresentable {
    let hover:(Bool)->Void
    func makeNSView(context:Context) -> Reader { Reader(hover: hover) }
    func updateNSView(_ view:Reader,context:Context) { view.hover=hover }
    static func dismantleNSView(_ view:Reader,coordinator:()) { view.stop() }
    final class Reader:NSView {
        var hover:(Bool)->Void
        private var tracking:NSTrackingArea?
        private var monitor:Any?
        private weak var trackingWindow:NSWindow?
        private var previousMouseMoved=false
        init(hover:@escaping (Bool)->Void) { self.hover=hover; super.init(frame:.zero) }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func updateTrackingAreas() {
            if let tracking { removeTrackingArea(tracking) }
            let area=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self)
            addTrackingArea(area); tracking=area
            super.updateTrackingAreas()
        }
        override func mouseEntered(with event:NSEvent) { hover(true) }
        override func mouseExited(with event:NSEvent) { hover(false) }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            trackingWindow=window
            previousMouseMoved=window.acceptsMouseMovedEvents
            window.acceptsMouseMovedEvents=true
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.mouseMoved,.leftMouseDragged,.scrollWheel,.leftMouseDown,.rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    if let self,let window=self.window, event.window===window {
                        let point=self.convert(event.locationInWindow,from:nil)
                        let inside=self.bounds.contains(point)
                        if event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .scrollWheel {
                            self.hover(inside)
                        } else if !inside { self.hover(false) }
                    }
                }
                return event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor=nil }
            if let trackingWindow { trackingWindow.acceptsMouseMovedEvents=previousMouseMoved }
            trackingWindow=nil
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

/// Place at the map's top trailing edge with HeatmapToolsLayout.margin padding.
struct HeatmapCollapsibleTools:View {
    let zoom:CGFloat
    let shrink:()->Void
    let grow:()->Void
    let reset:()->Void
    let close:()->Void
    var expandedChanged:(Bool)->Void = {_ in}
    @State private var disclosure=HeatmapToolsDisclosure()
    private func button(_ glyph:HeatmapToolGlyph,title:String,width:CGFloat=HeatmapToolsLayout.buttonWidth,
                        enabled:Bool=true,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Canvas { context,size in
                glyph.draw(in:context,size:CGSize(width:20,height:20))
            }
            .frame(width:20,height:20)
            .frame(width:width,height:HeatmapToolsLayout.buttonHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(HeatmapToolPressStyle())
        .disabled(!enabled).opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(title).help(title)
    }
    var body:some View {
        HStack(spacing:HeatmapToolsLayout.gap) {
            if disclosure.expanded {
                button(.minus,title:"缩小热力图",enabled:zoom>1,action:shrink)
                button(.plus,title:"放大热力图",enabled:zoom<10,action:grow)
                if zoom>1 { button(.reset,title:"复位缩放",action:reset) }
                button(.exit,title:"退出全屏",action:close)
            }
            button(.more,title:disclosure.expanded ? "折叠热力图工具" : "展开热力图工具",
                   width:HeatmapToolsLayout.toggleWidth) { disclosure.toggle() }
        }
        .padding(HeatmapToolsLayout.padding)
        .background(Color.black,in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(0.18),lineWidth:0.8)
            .allowsHitTesting(false))
        .contentShape(Rectangle())
        .background {
            HeatmapToolsPointerTracker { inside in
                if disclosure.hovering != inside || (!inside && disclosure.activated) {
                    disclosure.hover(inside)
                }
            }.allowsHitTesting(false)
        }
        .onChange(of:disclosure.expanded) { _,value in expandedChanged(value) }
        .onExitCommand(perform:close)
    }
}
