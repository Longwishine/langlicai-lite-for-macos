import SwiftUI
import AppKit

/// The share control used throughout the Android application.
struct ShareGlyph:View {
    var size:CGFloat=14.1
    var color:Color=Ink.text
    var strokeWidth:CGFloat?=nil
    var body:some View {
        Canvas { context,canvas in
            let s=min(canvas.width,canvas.height)
            var path=Path()
            func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:x*s,y:y*s) }
            path.move(to:point(0.20,0.50)); path.addLine(to:point(0.20,0.82))
            path.addLine(to:point(0.80,0.82)); path.addLine(to:point(0.80,0.50))
            path.move(to:point(0.50,0.60)); path.addLine(to:point(0.50,0.16))
            path.move(to:point(0.33,0.33)); path.addLine(to:point(0.50,0.16)); path.addLine(to:point(0.67,0.33))
            context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:strokeWidth ?? s*1.6/15,lineCap:.round,lineJoin:.round))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

/// Brand artwork shared by exported images. The image is the Android export logo.
struct ArtworkBrandMark:View {
    let size:CGFloat
    private static let image:NSImage? = {
        guard let url=NativeResources.bundle.url(forResource:"share_brand_logo_dark",withExtension:"png",subdirectory:"Artwork") else { return nil }
        return NSImage(contentsOf:url)
    }()
    var body:some View {
        Group {
            if let image=Self.image {
                Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName:"waveform.path").resizable().scaledToFit().padding(size*0.2)
                    .background(Color(white:0.07))
            }
        }.frame(width:size,height:size)
            .clipShape(RoundedRectangle(cornerRadius:size*0.25))
            .accessibilityHidden(true)
    }
}
struct ArtworkBrandTitle:View {
    let foreground:Color
    let secondary:Color
    var body:some View {
        HStack(spacing:8) {
            ArtworkBrandMark(size:30)
            Text("浪理财").font(NativeTypography.heading(17)).foregroundStyle(foreground)
            Rectangle().fill(secondary.opacity(0.35)).frame(width:1,height:15)
            watchlistTitle("Langlicai").font(.system(size:13,weight:.bold)).foregroundStyle(secondary)
        }.fixedSize(horizontal:true,vertical:false)
    }
}

@MainActor func copyArtwork<V:View>(_ view: V,scale:CGFloat=2) -> Bool {
    let renderer=ImageRenderer(content:view)
    renderer.scale=scale
    guard let image=renderer.nsImage else { return false }
    let board=NSPasteboard.general
    board.clearContents()
    return board.writeObjects([image])
}
struct InlineShareFeedback:ViewModifier {
    @Binding var message:String?
    func body(content:Content) -> some View {
        content.overlay(alignment:.topTrailing) {
            if let message {
                Text(message).font(.caption.weight(.medium)).foregroundStyle(Ink.text)
                    .padding(.horizontal,10).padding(.vertical,6)
                    .background(Ink.card,in:RoundedRectangle(cornerRadius:9))
                    .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Ink.stroke,lineWidth:1))
                    .fixedSize().offset(y:-34).allowsHitTesting(false)
            }
        }.task(id:message) {
            guard message != nil else { return }
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            message=nil
        }
    }
}
extension View {
    func inlineShareFeedback(_ message:Binding<String?>) -> some View { modifier(InlineShareFeedback(message:message)) }
}
struct CopyImageButton<Artwork:View>: View {
    var plain=false
    @ViewBuilder var artwork: () -> Artwork
    @State private var feedback: String?
    @State private var reset: Task<Void,Never>?
    var body: some View {
        Button {
            feedback=copyArtwork(artwork()) ? "已复制 · ⌘V" : "复制失败"
            reset?.cancel()
            reset=Task { try? await Task.sleep(for:.seconds(2)); if !Task.isCancelled { feedback=nil } }
        } label: {
            if plain {
                ShareGlyph(size:18.75).frame(width:39.4,height:39.4).contentShape(Rectangle())
            } else {
                ShareGlyph().frame(width:30,height:30).controlSurface(radius:10,pill:true)
            }
        }.buttonStyle(.plain).help("复制分享图").accessibilityLabel("复制分享图")
        .inlineShareFeedback($feedback)
    }
}
struct TextArtwork: View {
    let title: String
    let headline: String
    let subtitle: String
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack { Image(systemName:"waveform.path"); Text("浪理财Lite"); Spacer() }
                .font(.system(size:20,weight:.bold))
            Text(title).font(.system(size:15,weight:.medium)).foregroundStyle(.white.opacity(0.7))
            Text(headline).font(.system(size:29,weight:.bold)).fixedSize(horizontal:false,vertical:true)
            Text(subtitle).font(.system(size:13)).foregroundStyle(.white.opacity(0.65))
        }.padding(24).frame(width:380,alignment:.leading).foregroundStyle(.white)
            .background(LinearGradient(colors:[Color(red:0.12,green:0.15,blue:0.20),Color(red:0.06,green:0.08,blue:0.12)],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}
