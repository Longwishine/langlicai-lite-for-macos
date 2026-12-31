import SwiftUI
import AppKit

enum HeatmapHierarchy {
    static func path(to code:String) -> [String] {
        guard code.count>=2 else { return [] }
        var path=[String(code.prefix(2))]
        if code.count>=4 { path.append(String(code.prefix(4))) }
        if code.count>=6 { path.append(code) }
        return path
    }
}

struct HeatmapFullExit:View {
    var exit:()->Void
    @State private var hovering=false
    var body:some View {
        Button(action:exit) {
            Image(systemName:"arrow.down.right.and.arrow.up.left")
                .font(.system(size:16,weight:.semibold))
                .frame(width:42,height:42)
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
                .opacity(hovering ? 1 : 0)
        }
        .buttonStyle(.plain).padding(8)
        .onHover { hovering=$0 }
        .help("退出全屏 · Esc 或 ⌘⇧F")
        .keyboardShortcut("f",modifiers:[.command,.shift])
        .accessibilityLabel("退出热力图全屏")
    }
}

struct HeatmapScrollEvents:NSViewRepresentable {
    let handle:(CGSize,CGPoint,Bool)->Bool
    let key:(UInt16,NSEvent.ModifierFlags)->Bool
    func makeNSView(context:Context) -> EventView { EventView(handle:handle,key:key) }
    func updateNSView(_ view:EventView,context:Context) { view.handle=handle; view.key=key }
    static func dismantleNSView(_ view:EventView,coordinator:()) { view.stop() }

    final class EventView:NSView {
        var handle:(CGSize,CGPoint,Bool)->Bool
        var key:(UInt16,NSEvent.ModifierFlags)->Bool
        private var monitor:Any?
        private var keyMonitor:Any?
        init(handle:@escaping (CGSize,CGPoint,Bool)->Bool,key:@escaping (UInt16,NSEvent.ModifierFlags)->Bool) {
            self.handle=handle
            self.key=key
            super.init(frame:.zero)
        }
        required init?(coder:NSCoder) { fatalError() }
        override var isFlipped:Bool { true }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, let window=self.window, event.window===window, window.isKeyWindow else { return event }
                return self.key(event.keyCode,event.modifierFlags) ? nil : event
            }
            monitor=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel) { [weak self] event in
                guard let self, let window=self.window, event.window===window else { return event }
                let p=self.convert(event.locationInWindow,from:nil)
                guard self.bounds.contains(p) else { return event }
                let delta=CGSize(width:event.scrollingDeltaX,height:event.scrollingDeltaY)
                let command=event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
                return self.handle(delta,p,command) ? nil : event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor=nil }
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor=nil }
        }
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }
    }
}
