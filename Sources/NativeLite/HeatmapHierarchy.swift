import SwiftUI
import AppKit

/// Keep hit testing and drawing on the same layout until the pointer is released.
struct HeatmapGestureSnapshot<Value> {
    private(set) var frozen:Value?
    mutating func begin(_ value:Value) { if case .none=frozen { frozen=value } }
    mutating func end() { frozen=nil }
    func resolve(_ current:@autoclosure () -> Value) -> Value { frozen ?? current() }
}

enum HeatmapPointerDistance {
    static func withinClickSlop(_ point:CGPoint,_ down:CGPoint) -> Bool {
        hypot(point.x-down.x,point.y-down.y)<=8
    }
}

struct HeatmapClickPath {
    let start:CGPoint
    private(set) var exceededSlop=false
    mutating func update(_ point:CGPoint) {
        if !HeatmapPointerDistance.withinClickSlop(point,start) { exceededSlop=true }
    }
    func permitsClick(at point:CGPoint) -> Bool {
        !exceededSlop && HeatmapPointerDistance.withinClickSlop(point,start)
    }
}

enum HeatmapHierarchy {
    static func path(to code:String) -> [String] {
        guard code.count>=2 else { return [] }
        var path=[String(code.prefix(2))]
        if code.count>=4 { path.append(String(code.prefix(4))) }
        if code.count>=6 { path.append(code) }
        return path
    }
}

struct HeatmapScrollEvents:NSViewRepresentable {
    let handle:(CGSize,CGPoint,Bool)->Bool
    let key:(UInt16,NSEvent.ModifierFlags)->Bool
    var magnify:((CGFloat,CGPoint,NSEvent.Phase)->Bool)? = nil
    func makeNSView(context:Context) -> EventView { EventView(handle:handle,key:key,magnify:magnify) }
    func updateNSView(_ view:EventView,context:Context) { view.handle=handle; view.key=key; view.magnify=magnify }
    static func dismantleNSView(_ view:EventView,coordinator:()) { view.stop() }

    final class EventView:NSView {
        var handle:(CGSize,CGPoint,Bool)->Bool
        var key:(UInt16,NSEvent.ModifierFlags)->Bool
        var magnify:((CGFloat,CGPoint,NSEvent.Phase)->Bool)?
        private var monitor:Any?
        private var magnifyMonitor:Any?
        private var trackingMagnify=false
        private var keyMonitor:Any?
        init(handle:@escaping (CGSize,CGPoint,Bool)->Bool,key:@escaping (UInt16,NSEvent.ModifierFlags)->Bool,
             magnify:((CGFloat,CGPoint,NSEvent.Phase)->Bool)?) {
            self.handle=handle
            self.key=key
            self.magnify=magnify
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
            magnifyMonitor=NSEvent.addLocalMonitorForEvents(matching:.magnify) { [weak self] event in
                guard let self, let window=self.window, event.window===window, let magnify=self.magnify else { return event }
                let point=self.convert(event.locationInWindow,from:nil)
                guard self.trackingMagnify || self.bounds.contains(point) else { return event }
                let handled=magnify(event.magnification,point,event.phase)
                let finished=event.phase.contains(.ended) || event.phase.contains(.cancelled)
                self.trackingMagnify=handled && !finished && !event.phase.isEmpty
                return handled ? nil : event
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
            if let magnifyMonitor { NSEvent.removeMonitor(magnifyMonitor); self.magnifyMonitor=nil }
            trackingMagnify=false
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor=nil }
        }
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let magnifyMonitor { NSEvent.removeMonitor(magnifyMonitor) }
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }
    }
}

/// One event monitor serves the entire canvas. The view does not intercept
/// SwiftUI's magnification or scrolling gestures.
struct HeatmapPointerEvents:NSViewRepresentable {
    var enabled:Bool
    var tracking:(Bool)->Void
    var click:(CGPoint)->Void
    var preview:(CGPoint?)->Void
    var menu:(CGPoint)->NSMenu?
    func makeNSView(context:Context) -> EventView {
        EventView(enabled:enabled,tracking:tracking,click:click,preview:preview,menu:menu)
    }
    func updateNSView(_ view:EventView,context:Context) {
        let wasEnabled=view.enabled
        view.enabled=enabled; view.tracking=tracking; view.click=click; view.preview=preview; view.menuAt=menu
        if wasEnabled && !enabled {
            DispatchQueue.main.async { [weak view] in
                guard let view, !view.enabled else { return }
                view.cancel()
            }
        }
    }
    static func dismantleNSView(_ view:EventView,coordinator:()) { view.stop() }

    final class EventView:NSView {
        var enabled:Bool
        var tracking:(Bool)->Void
        var click:(CGPoint)->Void
        var preview:(CGPoint?)->Void
        var menuAt:(CGPoint)->NSMenu?
        private var monitor:Any?
        private var cancellationObservers:[NSObjectProtocol]=[]
        private var pending:DispatchWorkItem?
        private var down:CGPoint?
        private var held=false
        private var clickPath:HeatmapClickPath?
        init(enabled:Bool,tracking:@escaping (Bool)->Void,click:@escaping (CGPoint)->Void,preview:@escaping (CGPoint?)->Void,
             menu:@escaping (CGPoint)->NSMenu?) {
            self.enabled=enabled; self.tracking=tracking; self.click=click; self.preview=preview; self.menuAt=menu
            super.init(frame:.zero)
        }
        required init?(coder:NSCoder) { fatalError() }
        override var isFlipped:Bool { true }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            let center=NotificationCenter.default
            cancellationObservers.append(center.addObserver(forName:NSWindow.didResignKeyNotification,
                object:window,queue:.main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.cancel() }
                })
            cancellationObservers.append(center.addObserver(forName:NSApplication.didResignActiveNotification,
                object:nil,queue:.main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.cancel() }
                })
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp,.rightMouseDown]) { [weak self] event in
                guard let self, let window=self.window else { return event }
                guard event.window===window else {
                    if event.type == .leftMouseUp { MainActor.assumeIsolated { self.cancel() } }
                    return event
                }
                let handled=MainActor.assumeIsolated { self.handle(event) }
                return handled ? nil : event
            }
        }
        private func handle(_ event:NSEvent) -> Bool {
            let point=convert(event.locationInWindow,from:nil)
            let inside=visibleRect.contains(point) && bounds.contains(point)
            guard enabled else { cancel(); return false }
            switch event.type {
            case .leftMouseDown:
                cancel()
                if inside {
                    down=point
                    clickPath=HeatmapClickPath(start:point)
                    tracking(true)
                    let task=DispatchWorkItem { [weak self] in
                        guard let self, self.enabled, let down=self.down else { return }
                        self.held=true; self.preview(down)
                    }
                    pending=task
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:task)
                }
            case .leftMouseDragged:
                if held { preview(inside ? point : nil) }
                else if let down, !HeatmapPointerDistance.withinClickSlop(point,down) {
                    clickPath?.update(point); pending?.cancel(); pending=nil
                }
            case .leftMouseUp:
                if let down, !held, inside, clickPath?.permitsClick(at:point)==true {
                    cancel(); click(down)
                } else { cancel() }
            case .rightMouseDown:
                if inside, let menu=menuAt(point) {
                    cancel()
                    NSMenu.popUpContextMenu(menu,with:event,for:self)
                    return true
                }
            default: break
            }
            return false
        }
        func cancel() {
            let wasTracking=down != nil
            pending?.cancel(); pending=nil; down=nil; clickPath=nil
            if held { held=false; preview(nil) }
            if wasTracking { tracking(false) }
        }
        func stop() {
            cancel()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor=nil }
            for observer in cancellationObservers { NotificationCenter.default.removeObserver(observer) }
            cancellationObservers.removeAll()
        }
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
            for observer in cancellationObservers { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

final class HeatmapMenuAction:NSObject {
    let action:()->Void
    init(_ action:@escaping ()->Void) { self.action=action }
    @objc func perform(_ sender:NSMenuItem) { action() }
    static func item(_ title:String,action:@escaping ()->Void) -> NSMenuItem {
        let handler=HeatmapMenuAction(action)
        let item=NSMenuItem(title:title,action:#selector(perform(_:)),keyEquivalent:"")
        item.target=handler; item.representedObject=handler
        return item
    }
}
