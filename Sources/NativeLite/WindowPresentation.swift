import SwiftUI
import AppKit

struct WindowDismissAction {
    var isPresented:Bool=false
    var action:()->Void = {}
    func callAsFunction() { action() }
}
private struct WindowDismissKey:EnvironmentKey {
    static let defaultValue=WindowDismissAction()
}
private struct WindowParentKey:EnvironmentKey {
    static let defaultValue:UUID? = nil
}
private struct WindowCoordinatorKey:EnvironmentKey {
    static let defaultValue:WindowPresentationCoordinator? = nil
}
extension EnvironmentValues {
    var windowDismiss:WindowDismissAction {
        get { self[WindowDismissKey.self] }
        set { self[WindowDismissKey.self]=newValue }
    }
    fileprivate var windowParent:UUID? {
        get { self[WindowParentKey.self] }
        set { self[WindowParentKey.self]=newValue }
    }
    fileprivate var windowCoordinator:WindowPresentationCoordinator? {
        get { self[WindowCoordinatorKey.self] }
        set { self[WindowCoordinatorKey.self]=newValue }
    }
}

@MainActor struct WindowLayer:Identifiable {
    let id:UUID
    let parent:UUID?
    let width:CGFloat
    let height:CGFloat
    let content:AnyView
    let onClose:()->Void
}

@MainActor final class WindowPresentationCoordinator:ObservableObject {
    @Published private(set) var layers:[WindowLayer]=[]
    weak var window:NSWindow?
    func present(_ layer:WindowLayer) {
        if let i=layers.firstIndex(where:{$0.id==layer.id}) {
            layers[i]=layer
        } else {
            guard layer.parent == nil || layers.contains(where:{$0.id==layer.parent}) else { return }
            layers.append(layer)
        }
    }
    func dismiss(_ id:UUID) {
        guard layers.contains(where:{$0.id==id}) else { return }
        var ids:Set<UUID>=[id]
        for layer in layers where layer.parent.map({ids.contains($0)}) == true { ids.insert(layer.id) }
        let closing=layers.filter {ids.contains($0.id)}.reversed()
        layers.removeAll {ids.contains($0.id)}
        for layer in closing { layer.onClose() }
    }
    func dismissTop() {
        if let id=layers.last?.id { dismiss(id) }
    }
}

private struct WindowPresentationReader:NSViewRepresentable {
    let coordinator:WindowPresentationCoordinator
    func makeNSView(context:Context) -> ReaderView { ReaderView(coordinator:coordinator) }
    func updateNSView(_ view:ReaderView,context:Context) { view.coordinator=coordinator }
    final class ReaderView:NSView {
        weak var coordinator:WindowPresentationCoordinator?
        init(coordinator:WindowPresentationCoordinator) {
            self.coordinator=coordinator
            super.init(frame:.zero)
        }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            coordinator?.window=window
        }
    }
}

/// SwiftUI's cancel command depends on focus. Route Escape to the topmost
/// in-window panel even when a chart or text field has focus.
@MainActor private enum PanelEscapeOrder {
    static var panels:[ObjectIdentifier:[ObjectIdentifier]]=[:]
    static func add(_ view:NSView,to window:NSWindow) {
        let key=ObjectIdentifier(window), id=ObjectIdentifier(view)
        panels[key,default:[]].removeAll {$0==id}
        panels[key,default:[]].append(id)
    }
    static func remove(_ view:NSView,from window:NSWindow) {
        let key=ObjectIdentifier(window), id=ObjectIdentifier(view)
        panels[key]?.removeAll {$0==id}
        if panels[key]?.isEmpty==true { panels.removeValue(forKey:key) }
    }
    static func isTop(_ view:NSView,in window:NSWindow) -> Bool {
        panels[ObjectIdentifier(window)]?.last==ObjectIdentifier(view)
    }
}
struct WindowPanelEscape:NSViewRepresentable {
    let close:()->Void
    func makeNSView(context:Context) -> ReaderView { ReaderView(close:close) }
    func updateNSView(_ view:ReaderView,context:Context) { view.close=close }
    static func dismantleNSView(_ view:ReaderView,coordinator:()) { view.stop() }
    final class ReaderView:NSView {
        var close:()->Void
        private weak var registeredWindow:NSWindow?
        private var monitor:Any?
        init(close:@escaping ()->Void) { self.close=close; super.init(frame:.zero) }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            registeredWindow=window
            PanelEscapeOrder.add(self,to:window)
            monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard event.keyCode==53 else { return event }
                let handled=MainActor.assumeIsolated {
                    guard let self,let window=self.registeredWindow,event.window===window,
                          window.isKeyWindow,PanelEscapeOrder.isTop(self,in:window) else { return false }
                    self.close()
                    return true
                }
                return handled ? nil : event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor=nil }
            if let registeredWindow { PanelEscapeOrder.remove(self,from:registeredWindow) }
            registeredWindow=nil
        }
    }
}

enum WindowPresentationLayout {
    static func size(requested:CGSize,available:CGSize) -> CGSize {
        CGSize(width:max(1,min(requested.width,available.width-24)),
               height:max(1,min(requested.height,available.height-24)))
    }
}

struct WindowPresentationHost<Content:View>:View {
    @StateObject private var coordinator=WindowPresentationCoordinator()
    @State private var keyMonitor:Any?
    @ViewBuilder var content:()->Content
    var body:some View {
        GeometryReader { geometry in
            ZStack {
                content()
                    .allowsHitTesting(coordinator.layers.isEmpty)
                    .accessibilityHidden(!coordinator.layers.isEmpty)
                ForEach(Array(coordinator.layers.enumerated()),id:\.element.id) { index,layer in
                    let top=index==coordinator.layers.count-1
                    let size=WindowPresentationLayout.size(requested:CGSize(width:layer.width,height:layer.height),available:geometry.size)
                    ZStack(alignment:.bottom) {
                        Color.black.opacity(0.32)
                            .ignoresSafeArea()
                            .onTapGesture { if top { coordinator.dismiss(layer.id) } }
                        layer.content
                            .environment(\.windowCoordinator,coordinator)
                            .environment(\.windowParent,layer.id)
                            .environment(\.windowDismiss,WindowDismissAction(isPresented:true,action:{ coordinator.dismiss(layer.id) }))
                            .frame(width:size.width,height:size.height)
                            .background(Ink.card,in:RoundedRectangle(cornerRadius:20))
                            .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(Ink.stroke,lineWidth:1))
                            .clipShape(RoundedRectangle(cornerRadius:20))
                            .shadow(color:.black.opacity(0.3),radius:24,y:8)
                            .padding(.bottom,10)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity).allowsHitTesting(top).accessibilityHidden(!top)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .background { WindowPresentationReader(coordinator:coordinator) }
        .environment(\.windowCoordinator,coordinator)
        .onAppear {
            guard keyMonitor==nil else { return }
            keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
                guard event.keyCode==53 else { return event }
                let consumed=MainActor.assumeIsolated {
                    guard let window=coordinator.window, event.window===window, window.isKeyWindow,
                          !coordinator.layers.isEmpty else { return false }
                    coordinator.dismissTop()
                    return true
                }
                return consumed ? nil : event
            }
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor=nil }
        }
    }
}

private struct WindowSheetModifier<Item:Identifiable,SheetContent:View>:ViewModifier {
    @Environment(\.windowCoordinator) private var coordinator
    @Environment(\.windowParent) private var parent
    @State private var id=UUID()
    @Binding var item:Item?
    let width:CGFloat
    let height:CGFloat
    let onDismiss:(()->Void)?
    @ViewBuilder var sheetContent:(Item)->SheetContent
    func body(content:Content) -> some View {
        content
            .onAppear { update() }
            .onChange(of:item?.id) { _,_ in update() }
            .onDisappear { coordinator?.dismiss(id) }
    }
    private func update() {
        guard let coordinator else { return }
        guard let value=item else { coordinator.dismiss(id); return }
        let binding=$item
        coordinator.present(WindowLayer(id:id,parent:parent,width:width,height:height,
            content:AnyView(sheetContent(value)),onClose:{
                if binding.wrappedValue != nil { binding.wrappedValue=nil }
                onDismiss?()
            }))
    }
}
private struct WindowBoolItem:Identifiable {
    let id=0
}
private struct WindowBoolSheetModifier<SheetContent:View>:ViewModifier {
    @Environment(\.windowCoordinator) private var coordinator
    @Environment(\.windowParent) private var parent
    @State private var id=UUID()
    @Binding var isPresented:Bool
    let width:CGFloat
    let height:CGFloat
    let onDismiss:(()->Void)?
    @ViewBuilder var sheetContent:()->SheetContent
    func body(content:Content) -> some View {
        content
            .onAppear { update() }
            .onChange(of:isPresented) { _,_ in update() }
            .onDisappear { coordinator?.dismiss(id) }
    }
    private func update() {
        guard let coordinator else { return }
        guard isPresented else { coordinator.dismiss(id); return }
        let binding=$isPresented
        coordinator.present(WindowLayer(id:id,parent:parent,width:width,height:height,
            content:AnyView(sheetContent()),onClose:{
                if binding.wrappedValue { binding.wrappedValue=false }
                onDismiss?()
            }))
    }
}
extension View {
    func windowSheet<Item:Identifiable,Content:View>(item:Binding<Item?>,width:CGFloat=520,height:CGFloat=640,
            onDismiss:(()->Void)?=nil,@ViewBuilder content:@escaping (Item)->Content) -> some View {
        modifier(WindowSheetModifier(item:item,width:width,height:height,onDismiss:onDismiss,sheetContent:content))
    }
    func windowSheet<Content:View>(isPresented:Binding<Bool>,width:CGFloat=520,height:CGFloat=640,
            onDismiss:(()->Void)?=nil,@ViewBuilder content:@escaping ()->Content) -> some View {
        modifier(WindowBoolSheetModifier(isPresented:isPresented,width:width,height:height,onDismiss:onDismiss,sheetContent:content))
    }
}

enum WindowChoiceLayout {
    static func preferredHeight(actionCount:Int,hasMessage:Bool=false) -> CGFloat {
        let count=max(0,actionCount)
        // Padding, title, and room for font metrics plus the action rows.
        return 40 + 30 + 8 + CGFloat(count)*44 + CGFloat(count)*12 + (hasMessage ? 44 : 0)
    }
}

struct WindowChoiceContent:View {
    let title:String
    var message:String=""
    let actions:[(String,()->Void)]
    private var cancelIndex:Int? { actions.last?.0=="取消" ? actions.indices.last : nil }
    private var heading:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.system(size:20,weight:.bold)).foregroundStyle(Ink.text)
            if !message.isEmpty {
                Text(message).font(.system(size:14)).foregroundStyle(Ink.muted)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    private func action(_ i:Int) -> some View {
        Button(action:actions[i].1) {
            Text(actions[i].0).font(.system(size:14,weight:.semibold))
                .frame(maxWidth:.infinity,minHeight:42)
                .controlSurface(radius:13,pill:true)
        }.buttonStyle(.plain)
    }
    private func list(excludingCancel:Bool) -> some View {
        VStack(alignment:.leading,spacing:12) {
            heading
            ForEach(actions.indices.filter { !excludingCancel || $0 != cancelIndex },id:\.self) { i in
                action(i)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        ViewThatFits(in:.vertical) {
            list(excludingCancel:false).fixedSize(horizontal:false,vertical:true)
            VStack(alignment:.leading,spacing:12) {
                ScrollView { list(excludingCancel:cancelIndex != nil) }
                if let cancelIndex { action(cancelIndex) }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .padding(20)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
