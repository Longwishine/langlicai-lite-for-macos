import SwiftUI
import AppKit

/// Reports interactive window resizing without publishing every size change.
struct LiveResizeObserver: NSViewRepresentable {
    var changed:(Bool)->Void

    func makeNSView(context:Context) -> Reader { Reader(changed:changed) }
    func updateNSView(_ view:Reader,context:Context) { view.changed=changed }
    static func dismantleNSView(_ view:Reader,coordinator:()) { view.stop() }

    final class Reader:NSView {
        var changed:(Bool)->Void
        private var observers:[NSObjectProtocol]=[]
        init(changed:@escaping (Bool)->Void) {
            self.changed=changed
            super.init(frame:.zero)
        }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            let center=NotificationCenter.default
            observers=[
                center.addObserver(forName:NSWindow.willStartLiveResizeNotification,object:window,queue:.main) { [weak self] _ in
                    self?.changed(true)
                },
                center.addObserver(forName:NSWindow.didEndLiveResizeNotification,object:window,queue:.main) { [weak self] _ in
                    self?.changed(false)
                }
            ]
        }
        func stop() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers=[]
        }
        deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
    }
}

enum ResizeProjection {
    static func scale(from source:CGSize,to destination:CGSize) -> CGSize {
        guard source.width>0, source.height>0, destination.width>0, destination.height>0 else {
            return CGSize(width:1,height:1)
        }
        return CGSize(width:destination.width/source.width,height:destination.height/source.height)
    }
    static func logicalPoint(_ point:CGPoint,scale:CGSize) -> CGPoint {
        CGPoint(x:point.x/scale.width,y:point.y/scale.height)
    }
    static func logicalPan(_ pan:CGSize,scale:CGSize) -> CGSize {
        CGSize(width:pan.width/scale.width,height:pan.height/scale.height)
    }
}
