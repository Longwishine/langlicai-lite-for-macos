import SwiftUI
import AppKit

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
    private let pages=LitePage.allCases
    var body:some View {
        GeometryReader { geo in
            let slot=max(1,(geo.size.width-8)/CGFloat(pages.count))
            let index=hover ?? page.rawValue
            let center=dragX ?? (4+slot*(CGFloat(page.rawValue)+0.5))
            let lensWidth=max(20,slot-8)
            ZStack(alignment:.topLeading) {
                Capsule().fill(.regularMaterial)
                Capsule().fill(LinearGradient(colors:[.white.opacity(0.035),.clear,.black.opacity(0.10)],
                                               startPoint:.topLeading,endPoint:.bottomTrailing))
                Capsule().fill(RadialGradient(colors:[.white.opacity(scheme == .dark ? 0.48 : 0.85),Ink.primaryTile,Ink.pill],
                                              center:.topLeading,startRadius:1,endRadius:52))
                    .overlay(Capsule().strokeBorder(.white.opacity(scheme == .dark ? 0.32 : 0.65),lineWidth:1))
                    .shadow(color:.black.opacity(0.2),radius:4,y:2)
                    .frame(width:lensWidth,height:50)
                    .scaleEffect(x:1+(pressed ? 0.10 : 0)+stretch*0.13,
                                 y:1+(pressed ? 0.12 : 0)-stretch*0.05)
                    .animation(.spring(response:0.25,dampingFraction:0.75),value:pressed)
                    .position(x:center,y:29)
                    .animation(.interpolatingSpring(stiffness:340,damping:28),value:center)
                HStack(spacing:0) {
                    ForEach(pages,id:\.rawValue) { item in
                        Button { select(item) } label: {
                            NavGlyph(page:item,active:index==item.rawValue)
                                .scaleEffect(index==item.rawValue ? (pressed ? 1.13 : 1.05) : 1)
                                .offset(y:pressed && index==item.rawValue ? -1.2 : 0)
                                .animation(.spring(response:0.25,dampingFraction:0.78),value:pressed)
                                .frame(maxWidth:.infinity,maxHeight:.infinity)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.title).help(item.title)
                    }
                }.padding(.horizontal,4)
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
                    withAnimation(.spring(response:0.30,dampingFraction:0.78)) {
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
        .shadow(color:.black.opacity(0.22),radius:12,y:5)
        .onDisappear { release?.cancel(); release=nil; pressed=false; moved=false }
    }
}
