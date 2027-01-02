import SwiftUI
import AppKit

/// Android renders full-bleed TradingView artwork directly at the export size.
/// Keep the original source for large medallions to avoid a second resampling
/// of the 192 px home-pool badge.
struct ShareSecurityBadge:View {
    let symbol:String
    let size:CGFloat
    static func fullBleedSource(_ symbol:String) -> Bool {
        BadgeCatalog.bundled.url(for:symbol)?.lastPathComponent.hasPrefix("tv_") == true
    }
    var body:some View {
        if Self.fullBleedSource(symbol), let image=BadgeCache.shared.image(symbol) {
            Image(nsImage:image).resizable().interpolation(.high).scaledToFill()
                .scaleEffect(1.03).frame(width:size,height:size).clipShape(Circle())
        } else {
            StockBadge(symbol:symbol,size:size,androidArtwork:true)
        }
    }
}

struct ShareCoin:View {
    let symbol:String
    let diameter:CGFloat
    var tilt:Double = -22
    var dark:Bool = true

    private func rgb(_ n:UInt32, _ alpha:Double=1) -> Color {
        Color(red:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,
              blue:Double(n&255)/255,opacity:alpha)
    }
    var body:some View {
        ZStack {
            Ellipse().fill(RadialGradient(colors:dark ? [.black.opacity(0.42),.black.opacity(0.20),.clear]
                : [rgb(0x2e231a,0.12),rgb(0x4a392a,0.05),.clear],
                center:.center,startRadius:0,endRadius:diameter*0.56))
                .frame(width:diameter*1.12,height:diameter*0.92).offset(y:diameter*34/532)
            ZStack {
                Canvas { context,size in
                    var c=context
                    c.concatenate(CGAffineTransform(scaleX:size.width/568,y:size.height/568))
                    c.concatenate(CGAffineTransform(translationX:284,y:284))
                    func circle(_ r:CGFloat,_ y:CGFloat=0) -> Path {
                        Path(ellipseIn:CGRect(x:-r,y:y-r,width:2*r,height:2*r))
                    }
                    let edge:[Color]=[0x7f6a5a,0xc8ae96,0xe4d0bc,0x9c8470,0x776557,0xbfa48c,0xe8d5c2,0x927c69].map { rgb($0) }
                    var edgePath=Path()
                    for i in 0...18 { edgePath.addPath(circle(258,CGFloat(i))) }
                    c.fill(edgePath,with:.linearGradient(Gradient(colors:edge),
                        startPoint:CGPoint(x:-258,y:0),endPoint:CGPoint(x:258,y:0)))
                    var darkLines=Path(), lightLines=Path()
                    for i in 1..<180 {
                        let a=Double(i)*Double.pi/180
                        let x=257.5*cos(a), y=257.5*sin(a)
                        darkLines.move(to:CGPoint(x:x,y:y)); darkLines.addLine(to:CGPoint(x:x,y:y+17.5))
                        lightLines.move(to:CGPoint(x:x+1,y:y)); lightLines.addLine(to:CGPoint(x:x+1,y:y+17))
                    }
                    c.stroke(darkLines,with:.color(rgb(0x1a120c,0.21)),lineWidth:1.05)
                    c.stroke(lightLines,with:.color(rgb(0xfff2e0,0.17)),lineWidth:1.05)
                    // Sweep gradient on the bezel, matching the Android metallic palette.
                    let stops:[UInt32]=[0xb49b85,0xf0e2d2,0xbfa48c,0xe2ceb8,0x9c8776,0xf6f2ec,0xd0beac,0x9f8b7a,0xecddcb,0xb49b85]
                    func sweep(_ radius:CGFloat,_ rotation:Double) {
                        c.withCGContext { cg in
                            let colors=stops.map { NSColor(red:CGFloat(($0>>16)&255)/255,
                                green:CGFloat(($0>>8)&255)/255,blue:CGFloat($0&255)/255,alpha:1).cgColor }
                            guard let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                                colors:colors as CFArray,locations:nil) else { return }
                            cg.saveGState()
                            cg.addEllipse(in:CGRect(x:-radius,y:-radius,width:radius*2,height:radius*2))
                            cg.clip()
                            CGContextDrawConicGradient(cg,gradient,.zero,CGFloat(rotation * .pi / 180))
                            cg.restoreGState()
                        }
                    }
                    sweep(258,0)
                    c.fill(circle(252),with:.color(rgb(0x3e3026,0.28)))
                    sweep(250,138)
                    c.fill(circle(245),with:.radialGradient(Gradient(stops:[
                        .init(color:.white,location:0),.init(color:rgb(0xfdfcfb),location:0.65),
                        .init(color:rgb(0xf7f4f0),location:1)]),
                        center:CGPoint(x:-60,y:-80),startRadius:0,endRadius:350))
                    c.stroke(circle(238),with:.color(rgb(0x5a4636,0.063)),lineWidth:1.2)
                }.frame(width:diameter*568/532,height:diameter*568/532)
                if HeatmapBadgeArtwork.url(for:symbol) != nil {
                    ShareSecurityBadge(symbol:symbol,size:diameter*432/532)
                } else {
                    Text(symbol).font(.system(size:diameter*104/532,weight:.bold))
                        .foregroundStyle(rgb(0x222224)).lineLimit(1).minimumScaleFactor(0.1)
                        .frame(width:diameter*350/532)
                }
                Canvas { context,size in
                    var c=context
                    c.concatenate(CGAffineTransform(scaleX:size.width/568,y:size.height/568))
                    c.concatenate(CGAffineTransform(translationX:284,y:284))
                    let face=Path(ellipseIn:CGRect(x:-245,y:-245,width:490,height:490))
                    c.fill(face,with:.radialGradient(Gradient(stops:[
                        .init(color:.clear,location:0),.init(color:.clear,location:0.84),
                        .init(color:rgb(0x2a1e14,0.024),location:0.95),.init(color:rgb(0x382618,0.075),location:1)]),
                        center:.zero,startRadius:0,endRadius:245))
                    c.fill(face,with:.linearGradient(Gradient(stops:[
                        .init(color:.white.opacity(0.137),location:0),.init(color:.white.opacity(0.03),location:0.28),
                        .init(color:.clear,location:0.62),.init(color:.black.opacity(0.016),location:1)]),
                        startPoint:CGPoint(x:-160,y:-210),endPoint:CGPoint(x:120,y:170)))
                }.frame(width:diameter*568/532,height:diameter*568/532)
            }.scaleEffect(x:1,y:0.88).rotationEffect(.degrees(tilt))
        }.frame(width:diameter,height:diameter)
    }
}

/// Circular ledger medallion used in portfolio exports.
struct ShareMiniCoin:View {
    let symbol:String
    let diameter:CGFloat
    let dark:Bool
    var body:some View {
        ZStack {
            Ellipse().fill(.black.opacity(dark ? 0.35 : 0.10))
                .frame(width:diameter*0.91,height:diameter*0.27).offset(y:diameter*0.25)
            Circle().fill(LinearGradient(colors:dark
                ? [Color(red:138/255,green:118/255,blue:86/255),Color(red:42/255,green:34/255,blue:24/255)]
                : [Color(red:220/255,green:195/255,blue:155/255),Color(red:154/255,green:126/255,blue:86/255),Color(red:94/255,green:74/255,blue:48/255)],
                startPoint:.topLeading,endPoint:.bottomTrailing))
                .offset(y:diameter*0.053)
            Circle().fill(LinearGradient(colors:dark
                ? [Color(white:0.98),Color(red:233/255,green:230/255,blue:224/255)]
                : [.white,Color(red:241/255,green:236/255,blue:228/255)],
                startPoint:.topLeading,endPoint:.bottomTrailing))
                .padding(diameter*0.045)
            if HeatmapBadgeArtwork.url(for:symbol) != nil {
                ShareSecurityBadge(symbol:symbol,size:diameter*(24.0/33.0))
            } else {
                Text(String(symbol.prefix(3)))
                    .font(.system(size:diameter*(symbol.count>=3 ? 18.0/66.0 : 21.0/66.0),weight:.bold))
                    .foregroundStyle(Color(red:34/255,green:34/255,blue:36/255))
                    .lineLimit(1)
            }
            Circle().strokeBorder(.black.opacity(0.08),lineWidth:0.5).padding(diameter*0.045)
        }.frame(width:diameter,height:diameter)
    }
}

enum ReturnFooterKind: Equatable {
    case holding, pick, plain
    init(label:String) {
        switch label {
        case "MyHoldings Watchlist": self = .holding
        case "MyPicks Watchlist": self = .pick
        default: self = .plain
        }
    }
}

/// Matches Android SessionIcons.fromLabel, including labels with a source suffix.
enum ReturnSessionAppearance {
    static func kind(_ label:String) -> SessionBadgeKind? {
        if label.contains("夜") { return .night }
        if label.contains("前") { return .pre }
        if label.contains("后") { return .post }
        if label.contains("周") { return .weekend }
        if label.contains("休") { return .closed }
        if label.contains("盘中") || label.contains("常规") { return .regular }
        return nil
    }
    static func colors(_ kind:SessionBadgeKind,dark:Bool) -> (background:UInt32,stroke:UInt32,text:UInt32) {
        if kind == .regular {
            return dark ? (0x2c2f36,0x464a54,0xf5f5f7) : (0xeef0f4,0xd0d7de,0x16181c)
        }
        return dark ? (0x232b3d,0x3b4d70,0xb8ceff) : (0xe9effd,0xc8d6f7,0x294ea8)
    }
}

private struct ReturnSessionBadge:View {
    let label:String
    let dark:Bool
    private func color(_ hex:UInt32) -> Color { Color(cgColor:ShareCanvas.color(hex)) }
    var body:some View {
        let kind=ReturnSessionAppearance.kind(label)
        let palette=kind.map { ReturnSessionAppearance.colors($0,dark:dark) }
        HStack(spacing:4.5) {
            if let kind {
                SessionBadge(kind:kind,bare:true,tinted:true,iconSize:15)
            }
            Text(label).font(.system(size:13,weight:.bold))
                .foregroundStyle(color(palette?.text ?? (dark ? 0xf5f4f1 : 0x191715)))
        }
        .padding(.horizontal,kind == nil ? 9 : 8)
        .frame(height:26)
        .background {
            if let palette { color(palette.background) }
            else { Color.gray.opacity(0.12) }
        }
        .clipShape(RoundedRectangle(cornerRadius:7))
        .overlay {
            if let palette { RoundedRectangle(cornerRadius:7).strokeBorder(color(palette.stroke),lineWidth:0.8) }
        }
        .environment(\.colorScheme,dark ? .dark : .light)
    }
}

struct ReturnFooterBadge:View {
    let kind:ReturnFooterKind
    let dark:Bool
    var body:some View {
        if kind == .holding {
            ShareWatchlistBadge(kind:.holding,dark:dark)
        } else {
            Canvas { c,size in
                let w=size.width
                let bg=dark ? Color(white:0.925) : Color(white:0.095)
                let fg=dark ? Color(white:0.08) : Color.white
                let tile=Path(roundedRect:CGRect(x:0.6,y:0.6,width:w-1.2,height:w-1.2),cornerRadius:w*0.30)
                c.fill(tile,with:.color(bg))
                c.stroke(tile,with:.color(dark ? .white.opacity(0.2) : .black.opacity(0.1)),lineWidth:0.5)
                func p(_ x:CGFloat,_ y:CGFloat) -> CGPoint { CGPoint(x:x*w,y:y*w) }
                var star=Path()
                star.move(to:p(0.46,0.19))
                star.addQuadCurve(to:p(0.77,0.50),control:p(0.53,0.43))
                star.addQuadCurve(to:p(0.46,0.81),control:p(0.53,0.57))
                star.addQuadCurve(to:p(0.15,0.50),control:p(0.39,0.57))
                star.addQuadCurve(to:p(0.46,0.19),control:p(0.39,0.43))
                star.closeSubpath()
                c.fill(star,with:.color(fg))
                c.fill(Path(ellipseIn:CGRect(x:w*0.682,y:w*0.182,width:w*0.136,height:w*0.136)),with:.color(fg))
            }
        }
    }
}

enum ReturnArtworkLayout {
    // Android draws the square account logo at (345, 615), size 390,
    // on its 1080 × 1920 canvas. SwiftUI uses half-scale coordinates.
    static let accountLogo=CGRect(x:172.5,y:307.5,width:195,height:195)
}

struct ReturnArtwork:View {
    let title:String
    let rate:String
    var symbol:String?=nil
    var amount:String?=nil
    var cost:String?=nil
    var price:String?=nil
    var rateTitle:String="收益率"
    var amountLabel:String="变动金额"
    var account=false
    var dark=true
    var sample=false
    var footerLabel:String="浪理财 · 个人投资组合看板"
    var costLabel:String="持仓均价"
    var sessionLabel:String?=nil
    var accountSubtitle:String?=nil
    var generatedAt:Date?=nil
    private var white:UInt32 { dark ? 0xf5f4f1 : 0x191715 }
    private var muted:UInt32 { dark ? 0xa6a6aa : 0x6c6862 }
    private var warm:UInt32 { dark ? 0xeab78d : 0x8c6239 }
    private var tint:UInt32 {
        let t=rate.trimmingCharacters(in:.whitespacesAndNewlines)
        return t.hasPrefix("-") || t.hasPrefix("−") ? (dark ? 0xe8807a : 0xce3e38) : (dark ? 0x7dcd9e : 0x148e52)
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                let rect=CGRect(x:0,y:0,width:1080,height:1920)
                if dark { c.setFillColor(ShareCanvas.color(0x0d0e10)); c.fill(rect) }
                else { ShareCanvas.gradient(c,rect,[ShareCanvas.color(0xfbf9f6),ShareCanvas.color(0xf4f0ea),ShareCanvas.color(0xede7df)],.zero,CGPoint(x:0,y:1920)) }
                c.saveGState(); c.clip(to:rect)
                ShareCanvas.radial(c,CGPoint(x:540,y:800),760,[ShareCanvas.color(dark ? 0x8c5c34 : 0xe2c09a,dark ? 0.125 : 0.18),ShareCanvas.color(0x8c5c34,0)])
                c.restoreGState()
                ShareCanvas.orbit(c,at:CGPoint(x:540,y:825),scale:1.02,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:UInt32, _ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=940) {
                    ShareCanvas.text(c,s,x,y,size,color,bold:bold,align:align,maxWidth:max)
                }
                if account {
                    t("浪理财",80,128,34,white,true); ShareCanvas.wordmark(c,204,126,25,muted,dark:dark)
                } else {
                    ShareCanvas.masthead(c,left:80,top:84,logo:58,title:32,white:white,muted:muted,dark:dark)
                }
                t(sample ? "示例预览" : ShareCanvas.stamp(generatedAt ?? Date()),1000,124,26,muted,false,1,420)
                ShareCanvas.rule(c,80,178,1000,dark)
                ShareCanvas.number(c,account ? title : symbol ?? title,76,304,account ? 74 : 90,white,maxWidth:690)
                let detail=account ? (accountSubtitle ?? "浪理财 · 个人投资组合看板") : (title == symbol ? "" : title)
                t(detail,81,366,33,muted,false,0,916)
                let hasPrices=cost != nil && price != nil
                let count=(amount != nil ? 1 : 0)+(hasPrices ? 1 : 0)
                let base:CGFloat=count == 2 ? 1365 : count == 1 ? 1475 : 1585
                t(rateTitle,81,base-148,30,warm)
                ShareCanvas.percentage(c,rate,74,base,148,white,maxWidth:925)
                var d=base+64
                if let amount {
                    ShareCanvas.rule(c,80,d,1000,dark)
                    t(amountLabel,81,d+76,28,muted); ShareCanvas.number(c,amount,999,d+79,49,white,align:1,maxWidth:675)
                    d += 126
                }
                if let cost,let price {
                    ShareCanvas.rule(c,80,d,1000,dark)
                    c.setStrokeColor(ShareCanvas.color(muted,0.25)); c.setLineWidth(1.5)
                    c.move(to:CGPoint(x:540,y:d+44)); c.addLine(to:CGPoint(x:540,y:d+136)); c.strokePath()
                    t(costLabel,81,d+68,27,muted); t("现价",593,d+68,27,muted)
                    ShareCanvas.number(c,cost,80,d+134,44,white,maxWidth:405); ShareCanvas.number(c,price,592,d+134,44,white,maxWidth:405)
                }
                ShareCanvas.rule(c,80,1796,1000,dark)
                if ReturnFooterKind(label:footerLabel) == .plain { t(footerLabel,80,1848,22,muted) }
                t("行情数据仅供参考",1000,1848,22,muted,false,1)
            }.frame(width:540,height:960)
            if let label=sessionLabel?.trimmingCharacters(in:.whitespacesAndNewlines), !label.isEmpty {
                ReturnSessionBadge(label:label,dark:dark)
                    .padding(.trailing,40)
                    .padding(.top,ReturnFooterKind(label:footerLabel) == .plain ? 127 : 139)
                    .frame(width:540,height:960,alignment:.topTrailing)
            }
            if ReturnFooterKind(label:footerLabel) != .plain {
                HStack(spacing:4.75) {
                    ReturnFooterBadge(kind:ReturnFooterKind(label:footerLabel),dark:dark).frame(width:14,height:14)
                    footerWordmark
                }.foregroundStyle(Color(cgColor:ShareCanvas.color(muted)))
                    .padding(.leading,40).padding(.top,913)
                    .frame(width:540,height:960,alignment:.topLeading)
            }
            if account {
                let logo=ReturnArtworkLayout.accountLogo
                ArtworkBrandMark(size:logo.width)
                    .position(x:logo.midX,y:logo.midY)
            } else if let symbol {
                ShareCoin(symbol:symbol,diameter:260,dark:dark).position(x:267.5,y:407.5)
            }
            if !account {
                ArtworkBrandMark(size:29).position(x:54.5,y:56)
            }
        }.frame(width:540,height:960)
    }
    private var footerWordmark:some View {
        let chars=Array(footerLabel)
        let first=chars.firstIndex { String($0).lowercased()=="i" }
        let last=chars.lastIndex { String($0).lowercased()=="i" }
        return chars.enumerated().reduce(Text("")) { result,item in
            let tint:Color = item.offset == first ? Color(cgColor:ShareCanvas.color(dark ? 0xe8807a : 0xce3e38))
                : item.offset == last ? Color(cgColor:ShareCanvas.color(dark ? 0x7dcd9e : 0x148e52))
                : Color(cgColor:ShareCanvas.color(muted))
            return result + Text(String(item.element)).foregroundColor(tint)
        }.font(.system(size:11,weight:.bold)).fixedSize()
    }

}
