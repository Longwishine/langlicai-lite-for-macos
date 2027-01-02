import SwiftUI
import CoreText
import AppKit

private let quoteScale:CGFloat = 0.9375

/// Changing the global mode keeps the user's per-symbol choices available
/// when advanced quotes are enabled again.
@MainActor enum QuoteModeSelection {
    static func set(_ advanced:Bool,store:PortfolioStore) {
        guard store.advanced != advanced else { return }
        let overrides=store.rowRegularOverrides
        store.advanced=advanced
        if store.rowRegularOverrides != overrides { store.rowRegularOverrides=overrides }
    }
}

enum QuoteModeLayout {
    static func widths(_ width:CGFloat) -> (advanced:CGFloat, standard:CGFloat) {
        let available=max(0,width-10*quoteScale)
        let advanced=available*1.56/2.44
        return (advanced,available-advanced)
    }
    static func session(_ date:Date) -> String {
        // Match the Android picker: a multi-day market closure uses the weekend pill.
        if ExchangeCalendar.weekendWindow(date) != nil { return "周末" }
        let title=TradingSession.resolve(date).title
        return ["盘前","盘中","盘后","夜盘","周末"].contains(title) ? title : "盘中"
    }
    static func compact(_ width:CGFloat) -> Bool { width < 365*quoteScale }
}

private enum LEDTitle {
    // Rasterize once at the same 17-row resolution used by the Android card.
    static let dots:[(Int,Int,UInt8)] = {
        let width=70, height=17
        var pixels=[UInt8](repeating:0,count:width*height)
        pixels.withUnsafeMutableBytes { raw in
            guard let ctx=CGContext(data:raw.baseAddress,width:width,height:height,
                                    bitsPerComponent:8,bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return }
            let font=CTFontCreateWithName("PingFangSC-Regular" as CFString,14.6,nil)
            let attrs:[NSAttributedString.Key:Any]=[
                NSAttributedString.Key(kCTFontAttributeName as String):font,
                NSAttributedString.Key(kCTKernAttributeName as String):2.0,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)
            ]
            let line=CTLineCreateWithAttributedString(NSAttributedString(string:"高级行情",attributes:attrs))
            ctx.setShouldAntialias(true)
            ctx.textPosition=CGPoint(x:0.5,y:(CGFloat(height)-CTFontGetAscent(font)-CTFontGetDescent(font))/2+CTFontGetDescent(font))
            CTLineDraw(line,ctx)
        }
        var result:[(Int,Int,UInt8)]=[]
        for y in 0..<height {
            for x in 0..<width {
                let a=pixels[y*width+x]
                if a>=58 { result.append((x,y,a)) }
            }
        }
        return result
    }()
    static func draw(_ context:inout GraphicsContext, size:CGSize, selected:Bool) {
        let cell=min(size.height/17,size.width*0.96/70)
        guard cell>0 else { return }
        let y0=(size.height-cell*17)/2
        var halo=Path(), strong=Path(), faint=Path()
        for (x,y,a) in dots {
            let center=CGPoint(x:0.5*quoteScale+(CGFloat(x)+0.5)*cell,y:y0+(CGFloat(y)+0.5)*cell)
            let r=cell*0.34*(a>=104 ? 1 : 0.74)
            let dot=CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2)
            if a>=104 {
                strong.addEllipse(in:dot)
                if selected {
                    let h=cell*0.56
                    halo.addEllipse(in:CGRect(x:center.x-h,y:center.y-h,width:h*2,height:h*2))
                }
            } else { faint.addEllipse(in:dot) }
        }
        let color=selected ? Color.white : Color(red:174/255,green:182/255,blue:194/255)
        context.fill(halo,with:.color(color.opacity(0.18)))
        context.fill(strong,with:.color(color.opacity(selected ? 0.99 : 0.70)))
        context.fill(faint,with:.color(color.opacity(selected ? 0.50 : 0.34)))
    }
}

struct QuoteModePicker:View {
    @Binding var advanced:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onChange:()->Void
    var body:some View {
        GeometryReader { geo in
            let widths=QuoteModeLayout.widths(geo.size.width)
            HStack(spacing:10*quoteScale) {
                modeButton(pro:true,width:widths.advanced,compact:QuoteModeLayout.compact(geo.size.width))
                modeButton(pro:false,width:widths.standard,compact:QuoteModeLayout.compact(geo.size.width))
            }
        }.frame(height:153*quoteScale)
    }
    private func modeButton(pro:Bool,width:CGFloat,compact:Bool) -> some View {
        Button {
            if advanced != pro { advanced=pro; onChange() }
        } label: {
            QuoteModeCard(pro:pro,selected:advanced==pro,reduceMotion:reduceMotion,compact:compact)
                .frame(width:width)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(pro ? "高级行情，24/7 行情" : "只看盘中，仅常规时段")
        .accessibilityAddTraits(advanced==pro ? .isSelected : [])
    }
}

private struct QuoteModeCard:View {
    let pro:Bool
    let selected:Bool
    let reduceMotion:Bool
    let compact:Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.tokenStagePaused) private var paused
    @State private var visible=true
    private func updateVisibility(_ frame:CGRect) {
        guard let size=NSApp.mainWindow?.contentView?.bounds.size else { return }
        let next=frame.intersects(CGRect(origin:.zero,size:size))
        if next != visible { visible=next }
    }
    private var foreground:Color {
        if pro { return selected ? .white : Color(white:0.65) }
        if scheme == .dark { return Color(white:selected ? 0.95 : 0.68) }
        return Color(red:selected ? 0.09 : 0.32,green:selected ? 0.10 : 0.35,blue:selected ? 0.13 : 0.40)
    }
    private var secondary:Color {
        if pro || scheme == .dark { return foreground.opacity(selected ? 0.85 : 0.75) }
        return Color(red:selected ? 0.36 : 0.47,green:selected ? 0.40 : 0.50,blue:selected ? 0.46 : 0.56)
    }
    private func rgb(_ hex:UInt32) -> Color {
        Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
    var body:some View {
        GeometryReader { geo in
            ZStack(alignment:.topLeading) {
                TimelineView(.animation(minimumInterval:1/24,paused:!pro || !selected || reduceMotion || paused || !visible || scenePhase != .active)) { timeline in
                    let phase=timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:14)/14
                    Canvas { ctx,size in drawBackground(&ctx,size:size,phase:phase) }
                }
                TimelineView(.periodic(from:.now,by:60)) { timeline in
                    let activeSession=pro && selected ? QuoteModeLayout.session(timeline.date) : ""
                    VStack(alignment:.leading,spacing:0) {
                        HStack {
                            if pro {
                                Label("VIP",systemImage:"sparkle")
                                    .font(.system(size:10*quoteScale,weight:.bold))
                                    .padding(.horizontal,8*quoteScale).frame(height:23*quoteScale)
                                    .background(.white.opacity(0.10),in:Capsule())
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.55),lineWidth:0.8))
                            } else {
                                Text("STANDARD").font(.system(size:9.5*quoteScale,weight:.bold)).tracking(0.8)
                            }
                            Spacer(minLength:0)
                            if pro && selected {
                                Label("生效中",systemImage:"checkmark")
                                    .font(.system(size:10*quoteScale,weight:.bold))
                                    .padding(.horizontal,6*quoteScale).frame(height:22*quoteScale)
                                    .background(.white.opacity(0.17),in:Capsule())
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.9),lineWidth:1))
                            } else {
                                if selected {
                                    Image(systemName:"checkmark").font(.system(size:10*quoteScale,weight:.bold))
                                        .foregroundStyle(scheme == .dark ? Color(white:0.12) : .white)
                                        .frame(width:17*quoteScale,height:17*quoteScale)
                                        .background(foreground,in:Circle())
                                } else {
                                    Circle().strokeBorder(pro ? Color.white.opacity(0.32) : secondary.opacity(0.55),lineWidth:1)
                                        .frame(width:16*quoteScale,height:16*quoteScale)
                                }
                            }
                        }.frame(height:23*quoteScale)
                        if pro {
                            Canvas { ctx,size in LEDTitle.draw(&ctx,size:size,selected:selected) }
                                .frame(height:34*quoteScale).padding(.top,11*quoteScale)
                        } else {
                            Text("只看盘中").font(.system(size:17*quoteScale,weight:.bold))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(height:34*quoteScale).padding(.top,11*quoteScale)
                        }
                        HStack(spacing:5*quoteScale) {
                            if pro {
                                Image(systemName:"arrow.triangle.2.circlepath")
                                    .font(.system(size:13*quoteScale))
                            }
                            Text(pro ? "24·7 行情" : "仅常规时段")
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                            .font(.system(size:11.5*quoteScale))
                            .foregroundStyle(secondary)
                            .frame(height:19*quoteScale).padding(.top,3*quoteScale)
                        HStack(spacing:(compact ? 3 : 4)*quoteScale) {
                            if pro {
                                ForEach(["盘前","盘中","盘后","夜盘","周末"],id:\.self) { name in
                                    pill(name,live:name==activeSession,dot:true)
                                }
                            } else {
                                pill("常规盘中",live:false,dot:true)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,12*quoteScale)
                    }
                    .foregroundStyle(foreground)
                    .padding(.horizontal,(compact ? 11 : 15)*quoteScale).padding(.vertical,14*quoteScale)
                }
            }
                .clipShape(RoundedRectangle(cornerRadius:20*quoteScale))
                .overlay {
                    let shape=RoundedRectangle(cornerRadius:20*quoteScale)
                    if pro {
                        shape.strokeBorder(
                            LinearGradient(stops: selected ? [
                                .init(color:.white.opacity(0.35),location:0),
                                .init(color:.white.opacity(0.72),location:0.45),
                                .init(color:.white.opacity(0.21),location:0.72),
                                .init(color:.white.opacity(0.53),location:1)
                            ] : [
                                .init(color:.white.opacity(0.19),location:0),
                                .init(color:.white.opacity(0.32),location:0.5),
                                .init(color:.white.opacity(0.14),location:1)
                            ],startPoint:.topLeading,endPoint:.bottomTrailing),
                            lineWidth:(selected ? 1.25 : 1)*quoteScale)
                        if selected { bezelFlares }
                    } else {
                        shape.strokeBorder(Color.gray.opacity(selected ? 0.6 : 0.22),lineWidth:1)
                    }
                }
            .onAppear { updateVisibility(geo.frame(in:.global)) }
            .onChange(of:geo.frame(in:.global)) { _,frame in updateVisibility(frame) }
        }
        .contentShape(RoundedRectangle(cornerRadius:20*quoteScale))
    }
    private var bezelFlares:some View {
        Canvas { ctx,size in
            let w=size.width,h=size.height
            for (start,end,alpha) in [
                (CGPoint(x:w*0.24,y:0.8),CGPoint(x:w*0.76,y:0.8),0.85),
                (CGPoint(x:w*0.28,y:h-0.8),CGPoint(x:w*0.72,y:h-0.8),0.66),
                (CGPoint(x:w-0.8,y:h*0.18),CGPoint(x:w-0.8,y:h*0.82),0.72)
            ] {
                var path=Path()
                path.move(to:start); path.addLine(to:end)
                ctx.stroke(path,with:.linearGradient(Gradient(colors:[.clear,.white.opacity(alpha),.clear]),
                                                     startPoint:start,endPoint:end),
                           style:StrokeStyle(lineWidth:1.6*quoteScale,lineCap:.round))
            }
        }.allowsHitTesting(false)
    }
    private func pill(_ title:String,live:Bool,dot:Bool) -> some View {
        HStack(spacing:2*quoteScale) {
            if dot {
                Circle().fill(live ? Color(red:0.53,green:0.91,blue:0.68) : foreground)
                    .frame(width:live ? 5 : 3,height:live ? 5 : 3)
                    .shadow(color:live ? .green.opacity(0.8) : .clear,radius:3)
            }
            Text(title).font(.system(size:9*quoteScale,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal,pro ? 2 : 7)
        .frame(maxWidth:pro ? .infinity : nil)
        .frame(height:23*quoteScale)
        .foregroundStyle(live ? Color(red:0.65,green:0.95,blue:0.76) : secondary)
        .background(live ? Color.green.opacity(0.10) : Color.black.opacity(pro ? 0.20 : 0.05),in:Capsule())
        .overlay(Capsule().strokeBorder(live ? Color.green.opacity(0.7) :
            (pro || scheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.13)),lineWidth:0.7))
    }
    private func drawBackground(_ ctx:inout GraphicsContext,size:CGSize,phase:Double) {
        let w=size.width,h=size.height
        let rect=CGRect(origin:.zero,size:size)
        let colors:[Color]
        if pro && selected {
            ctx.fill(Path(rect),with:.linearGradient(Gradient(stops:[
                .init(color:rgb(0x0b0c10),location:0), .init(color:rgb(0x14161c),location:0.38),
                .init(color:rgb(0x1a1d24),location:0.72), .init(color:rgb(0x0c0d11),location:1)
            ]),startPoint:.zero,endPoint:CGPoint(x:w,y:h*0.85)))
            colors=[]
        }
        else if pro { colors=scheme == .dark ? [rgb(0x15171b),rgb(0x1c1f25),rgb(0x14161a)] : [rgb(0x262a32),rgb(0x323741),rgb(0x22262e)] }
        else if scheme == .dark { colors=selected ? [rgb(0x24272e),rgb(0x2e323b)] : [rgb(0x1a1c20),rgb(0x202329)] }
        else { colors=selected ? [.white,rgb(0xf5f7fb)] : [rgb(0xf4f6f9),rgb(0xeceff4)] }
        if !colors.isEmpty {
            ctx.fill(Path(rect),with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:w,y:h*0.85)))
        }
        guard pro else { return }
        ctx.fill(Path(rect),with:.radialGradient(Gradient(colors:[.white.opacity(selected ? 0.22 : 0.08),.white.opacity(0.03),.clear]),
                                               center:CGPoint(x:w*0.78,y:h*0.28),startRadius:0,endRadius:max(w,h)*0.68))
        let t=phase*2*Double.pi
        for i in 0..<3 {
            let dx=sin(t+Double(i)*1.1)*CGFloat(4+i)*quoteScale
            let dy=cos(t+Double(i)*0.8)*CGFloat(3+i)*quoteScale
            let start:CGFloat=[0.67,0.57,0.47][i]
            let mid:CGFloat=[0.34,0.55,0.77][i]
            var p=Path()
            p.move(to:CGPoint(x:w*start+dx*0.4,y:-h*0.08))
            p.addCurve(to:CGPoint(x:w*0.82+dx*0.4,y:h*mid-dy*0.4),
                       control1:CGPoint(x:w*(start-0.07)+dx,y:h*mid*0.43+dy),
                       control2:CGPoint(x:w*(start+0.04),y:h*mid+dy*0.5))
            p.addCurve(to:CGPoint(x:w*1.08,y:h*(mid-0.20)),
                       control1:CGPoint(x:w*0.96,y:h*mid),
                       control2:CGPoint(x:w*1.02,y:h*(mid-0.12)))
            let strength=selected ? 1.0 : 0.36
            for (line,alpha) in [(11.0-Double(i)*2,0.075),(4.2-Double(i)*0.6,0.13),(1.05,0.32-Double(i)*0.06)] {
                ctx.stroke(p,with:.color(.white.opacity(alpha*strength)),style:StrokeStyle(lineWidth:line*quoteScale,lineCap:.round,lineJoin:.round))
            }
            if selected && i<2 {
                let progress=(phase*Double(i==0 ? 2 : 1)+Double(i)*0.45).truncatingRemainder(dividingBy:1)
                let lo=max(0,progress*1.24-0.24), hi=min(1,progress*1.24)
                if hi>lo {
                    ctx.stroke(p.trimmedPath(from:lo,to:hi),with:.color(.white.opacity(0.65*sin(progress*Double.pi))),
                               style:StrokeStyle(lineWidth:1.4*quoteScale,lineCap:.round))
                }
            }
        }
        for i in 0..<30 {
            let x=w*(0.44+CGFloat((i*73+19)%101)/101*0.54)
            let y=h*(0.06+CGFloat((i*47+11)%97)/97*0.88)
            let r=(0.55+CGFloat(i%5)*0.2)*quoteScale
            let a=(selected ? 0.55+0.45*sin(t*2+Double(i)*1.37) : 0.7)*Double(60+(i*37)%135)/255
            ctx.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(.white.opacity(a)))
        }
    }
}
