import SwiftUI
import AppKit

enum DockNavigationLayout {
    static func slot(width:CGFloat,count:Int) -> CGFloat {
        max(1,(width-8)/CGFloat(max(1,count)))
    }
    static func center(index:Int,width:CGFloat,count:Int) -> CGFloat {
        4+slot(width:width,count:count)*(CGFloat(index)+0.5)
    }
    static func lensWidth(slot:CGFloat) -> CGFloat { max(20,slot-8) }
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
    @State private var dragX:CGFloat?
    @State private var hover:Int?
    @State private var stretch:CGFloat=0
    @State private var pressed=false
    @State private var moved=false
    @State private var release:Task<Void,Never>?
    @State private var liveResizing=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pages=LitePage.allCases
    var body:some View {
        GeometryReader { geo in
            let slot=DockNavigationLayout.slot(width:geo.size.width,count:pages.count)
            let index=hover ?? page.rawValue
            let center=dragX ?? DockNavigationLayout.center(index:page.rawValue,width:geo.size.width,count:pages.count)
            let lensWidth=DockNavigationLayout.lensWidth(slot:slot)
            ZStack(alignment:.topLeading) {
                // A fixed glass tint avoids sampling the changing page backdrop
                // for every live-resize frame.
                Capsule().fill(LinearGradient(colors:[Ink.adaptive(0x303136,0xf7f8fa),
                                                      Ink.adaptive(0x242529,0xe7eaf0)],
                                               startPoint:.topLeading,endPoint:.bottomTrailing))
                Capsule().fill(RadialGradient(colors:[.white.opacity(scheme == .dark ? 0.48 : 0.85),Ink.primaryTile,Ink.pill],
                                              center:.topLeading,startRadius:1,endRadius:52))
                    .overlay(Capsule().strokeBorder(.white.opacity(scheme == .dark ? 0.32 : 0.65),lineWidth:1))
                    .shadow(color:.black.opacity(liveResizing ? 0 : 0.2),radius:liveResizing ? 0 : 4,y:2)
                    .frame(width:lensWidth,height:50)
                    .scaleEffect(x:1+(pressed ? 0.10 : 0)+stretch*0.13,
                                 y:1+(pressed ? 0.12 : 0)-stretch*0.05)
                    .animation(reduceMotion ? nil : .spring(response:0.25,dampingFraction:0.75),value:pressed)
                    .position(x:center,y:29)
                    .animation(reduceMotion || liveResizing ? nil : .interpolatingSpring(stiffness:340,damping:28),value:page)
                HStack(spacing:0) {
                    ForEach(pages,id:\.rawValue) { item in
                        Button { select(item) } label: {
                            DockGlyph(page:item,active:index==item.rawValue).equatable()
                                .scaleEffect(index==item.rawValue ? (pressed ? 1.13 : 1.05) : 1)
                                .offset(y:pressed && index==item.rawValue ? -1.2 : 0)
                                .animation(reduceMotion ? nil : .spring(response:0.25,dampingFraction:0.78),value:pressed)
                                .frame(maxWidth:.infinity,maxHeight:.infinity)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.title).help(item.title)
                    }
                }.padding(.horizontal,4)
            }
            .transaction { transaction in
                if liveResizing { transaction.animation=nil; transaction.disablesAnimations=true }
            }
            .overlay(Capsule().strokeBorder(Ink.stroke,lineWidth:1).allowsHitTesting(false))
            .contentShape(Capsule())
            .simultaneousGesture(DragGesture(minimumDistance:0,coordinateSpace:.local)
                .onChanged { value in
                    if !pressed || release != nil {
                        release?.cancel(); release=nil; pressed=true
                    }
                    if hypot(value.translation.width,value.translation.height)>=5 { moved=true }
                    guard moved else { return }
                    let x=min(4+slot*(CGFloat(pages.count)-0.5),max(4+slot*0.5,value.location.x))
                    let next=min(pages.count-1,max(0,Int((x-4)/slot)))
                    if hover != next {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
                        hover=next
                    }
                    dragX=x
                    stretch=min(1,abs(value.velocity.width)/920)
                }
                .onEnded { value in
                    let target=hover
                    let inside=value.location.y >= -30 && value.location.y <= 92
                    withAnimation(reduceMotion ? nil : .spring(response:0.30,dampingFraction:0.78)) {
                        dragX=nil; hover=nil; stretch=0; moved=false
                        if inside, let target, pages.indices.contains(target) { select(pages[target]) }
                    }
                    release?.cancel()
                    release=Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(140))
                        guard !Task.isCancelled else { return }
                        pressed=false; release=nil
                    }
                })
        }
        .frame(height:58)
        .background { LiveResizeObserver { liveResizing=$0 }.allowsHitTesting(false) }
        .shadow(color:.black.opacity(liveResizing ? 0 : 0.22),radius:liveResizing ? 0 : 12,y:5)
        .onDisappear { release?.cancel(); release=nil; pressed=false; moved=false }
    }
}
