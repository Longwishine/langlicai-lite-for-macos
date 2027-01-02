import SwiftUI
import AppKit
import CoreText

// Android share artwork is drawn in a 1080-pixel coordinate space.
enum ShareCanvas {
    static func color(_ rgb:UInt32, _ alpha:CGFloat=1) -> CGColor {
        CGColor(colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,components:[CGFloat((rgb>>16)&255)/255,CGFloat((rgb>>8)&255)/255,CGFloat(rgb&255)/255,alpha])!
    }
    static func shareFont(_ size:CGFloat,bold:Bool,containsCJK:Bool) -> NSFont {
        if bold && containsCJK {
            NativeTypography.register()
            if let font=NSFont(name:"NotoSansCJKsc-Bold",size:size) { return font }
        }
        return bold ? NativeTypography.androidBold(size) : NativeTypography.androidRegular(size)
    }
    /// Android's text labels use an end ellipsis at the requested size.
    /// Numeric labels have a separate fitting policy in number().
    static func textLine(_ value:String,size:CGFloat,rgb:UInt32,bold:Bool,maxWidth:CGFloat) -> CTLine {
        let font=shareFont(size,bold:bold,containsCJK:value.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) })
        let attrs:[NSAttributedString.Key:Any]=[
            .font:font,.foregroundColor:NSColor(cgColor:color(rgb)) ?? .white
        ]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:attrs))
        guard maxWidth>0 else { return CTLineCreateWithAttributedString(NSAttributedString(string:"")) }
        guard CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))>maxWidth else { return line }
        let token=CTLineCreateWithAttributedString(NSAttributedString(string:"…",attributes:attrs))
        return CTLineCreateTruncatedLine(line,Double(maxWidth),.end,token)
            ?? CTLineCreateWithAttributedString(NSAttributedString(string:""))
    }
    static func text(_ c:CGContext,_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ rgb:UInt32,
                     bold:Bool=false, align:CGFloat=0, maxWidth:CGFloat=940) {
        guard !value.isEmpty else { return }
        let line=textLine(value,size:size,rgb:rgb,bold:bold,maxWidth:maxWidth)
        let width=CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
        c.saveGState()
        c.translateBy(x:x-width*align,y:y)
        c.scaleBy(x:1,y:-1)
        c.textPosition = .zero
        CTLineDraw(line,c)
        c.restoreGState()
    }
    static func textWidth(_ value:String,size:CGFloat,bold:Bool) -> CGFloat {
        let font=shareFont(size,bold:bold,containsCJK:value.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) })
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:[.font:font]))
        return CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
    }
    static func rule(_ c:CGContext,_ x:CGFloat,_ y:CGFloat,_ end:CGFloat,_ dark:Bool) {
        c.setStrokeColor(color(dark ? 0xffffff : 0x000000,dark ? 0.133 : 0.086))
        c.setLineWidth(1.5)
        c.move(to:CGPoint(x:x,y:y)); c.addLine(to:CGPoint(x:end,y:y)); c.strokePath()
    }
    static func gradient(_ c:CGContext,_ rect:CGRect,_ colors:[CGColor],_ start:CGPoint,_ end:CGPoint) {
        guard let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors as CFArray,locations:nil) else { return }
        c.saveGState(); c.clip(to:rect)
        c.drawLinearGradient(g,start:start,end:end,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        c.restoreGState()
    }
    static func radial(_ c:CGContext,_ center:CGPoint,_ radius:CGFloat,_ colors:[CGColor],locations:[CGFloat]?=nil) {
        guard let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors as CFArray,locations:locations) else { return }
        c.drawRadialGradient(g,startCenter:center,startRadius:0,endCenter:center,endRadius:radius,options:[])
    }
    static func orbit(_ c:CGContext,at center:CGPoint,scale:CGFloat,dark:Bool) {
        c.saveGState()
        c.translateBy(x:center.x,y:center.y); c.scaleBy(x:scale,y:scale)
        c.rotate(by:-24 * .pi/180); c.scaleBy(x:1,y:0.48)
        c.saveGState()
        radial(c,CGPoint(x:80,y:0),860,dark
            ? [color(0x694327,0),color(0x583323,64/255.0),color(0x583323,0)]
            : [color(0xb08a64,0),color(0xc4a078,34/255.0),color(0xc4a078,0)],locations:[0,0.55,1])
        c.restoreGState()
        let sweep:[UInt32]=dark
            ? [0xe89250,0xffc387,0xd87a43,0xe89250,0xf6a466,0xe89250,0xe89250]
            : [0xa3784a,0xb38554,0x996e42,0xa3784a,0xa87d4e,0xa3784a,0xa3784a]
        let alpha:[CGFloat]=dark ? [21,192,48,5,121,5,21] : [24,153,40,8,85,8,24]
        for i in -14...14 {
            let a=CGFloat(i)*2.7
            let path=CGPath(ellipseIn:CGRect(x:-660+a,y:-427+a,width:1320,height:854-2*a),transform:nil)
            c.saveGState()
            c.addPath(path); c.setLineWidth(i == 0 ? 3 : 1.35)
            c.replacePathWithStrokedPath(); c.clip()
            let opacity=CGFloat(i == 0 ? 240 : 64-4*abs(i))/255
            let colors=zip(sweep,alpha).map {color($0.0,$0.1/255*opacity)}
            if let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors as CFArray,locations:nil) {
                CGContextDrawConicGradient(c,g,.zero,0)
            }
            c.restoreGState()
        }
        c.restoreGState()
    }
    static func background(_ c:CGContext,width:CGFloat=1080,height:CGFloat=1920,dark:Bool) {
        let rect=CGRect(x:0,y:0,width:width,height:height)
        if dark {
            c.setFillColor(color(0x0d0e10)); c.fill(rect)
            c.saveGState(); c.clip(to:rect)
            radial(c,CGPoint(x:width*0.81,y:0),width*0.69,[color(0x3f3129,0.22),color(0x443229,0)])
            c.restoreGState()
        } else {
            gradient(c,rect,[color(0xfafbfd),color(0xf2f5f9),color(0xeef1f6)],.zero,CGPoint(x:0,y:height))
            c.saveGState(); c.clip(to:rect)
            radial(c,CGPoint(x:width*0.81,y:0),width*0.72,[color(0xe4c8a6,0.157),color(0xe4c8a6,0)])
            c.restoreGState()
        }
        c.saveGState(); c.clip(to:rect)
        orbit(c,at:CGPoint(x:width*0.78,y:-width*0.055),scale:width/1800,dark:dark)
        c.restoreGState()
    }
    static func number(_ c:CGContext,_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ rgb:UInt32,
                       align:CGFloat=0,maxWidth:CGFloat=940) {
        guard !value.isEmpty else { return }
        func line(_ size:CGFloat) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:[
                .font:NativeTypography.androidMedium(size),.foregroundColor:NSColor(cgColor:color(rgb)) ?? .white
            ]))
        }
        var l=line(size)
        let w=CGFloat(CTLineGetTypographicBounds(l,nil,nil,nil))
        if w>maxWidth { l=line(size*maxWidth/w) }
        let width=CGFloat(CTLineGetTypographicBounds(l,nil,nil,nil))
        c.saveGState(); c.translateBy(x:x-width*align,y:y); c.scaleBy(x:1,y:-1)
        c.textPosition = .zero; CTLineDraw(l,c); c.restoreGState()
    }
    static func wordmark(_ c:CGContext,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ muted:UInt32,dark:Bool) {
        let font=NativeTypography.androidBold(size)
        var cursor=x
        for (part,tint) in [("Langl",muted),("i",dark ? UInt32(0xe8807a) : 0xce3e38),
                            ("ca",muted),("i",dark ? UInt32(0x7dcd9e) : 0x148e52)] {
            text(c,part,cursor,y,size,tint,bold:true)
            cursor+=(part as NSString).size(withAttributes:[.font:font]).width
        }
    }
    /// The logo is supplied by ArtworkBrandMark over the canvas.
    static func masthead(_ c:CGContext,left:CGFloat,top:CGFloat,logo:CGFloat,title:CGFloat,
                         white:UInt32,muted:UInt32,dark:Bool) {
        let baseline=top+logo*0.69, x=left+logo*1.30
        text(c,"浪理财",x,baseline,title,white,bold:true)
        let font=shareFont(title,bold:true,containsCJK:true)
        let width=("浪理财" as NSString).size(withAttributes:[.font:font]).width
        let divider=x+width+16
        c.setStrokeColor(color(muted,0.3)); c.setLineWidth(1.6)
        c.move(to:CGPoint(x:divider,y:top+logo*0.26)); c.addLine(to:CGPoint(x:divider,y:top+logo*0.76)); c.strokePath()
        wordmark(c,divider+16,baseline-1,title*0.76,muted,dark:dark)
    }
    static func percentage(_ c:CGContext,_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ rgb:UInt32,maxWidth:CGFloat) {
        guard value.hasSuffix("%") else { number(c,value,x,y,size,rgb,maxWidth:maxWidth); return }
        let body=String(value.dropLast())
        let sign=String(body.prefix {$0=="+" || $0=="−" || $0=="-"})
        let digits=String(body.dropFirst(sign.count))
        let split=digits.firstIndex(of:".")
        let whole=split.map {String(digits[..<$0])} ?? digits
        let decimal=split.map {String(digits[$0...])} ?? ""
        let parts:[(String,CGFloat)]=[(sign,0.74),(whole,1),(decimal,0.82),("%",0.58)]
        func width(_ text:String,_ size:CGFloat) -> CGFloat {
            (text as NSString).size(withAttributes:[.font:NativeTypography.androidMedium(size)]).width
        }
        let total=parts.reduce(CGFloat(0)) {$0+width($1.0,size*$1.1)}+size*0.05
        let scale=min(1,maxWidth/max(1,total))
        var left=x
        for (part,factor) in parts {
            if part=="%" { left+=size*0.05*scale }
            number(c,part,left,y,size*factor*scale,rgb)
            left+=width(part,size*factor*scale)
        }
    }
    static func card(_ c:CGContext,_ rect:CGRect,_ radius:CGFloat,_ dark:Bool,tinted:Bool=false) {
        let path=CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil)
        c.saveGState(); c.addPath(path); c.clip()
        gradient(c,rect,dark ? [color(tinted ? 0x262321 : 0x202022),color(0x171719)] : [color(tinted ? 0xfbf7f2 : 0xffffff),color(0xf6f8fb)],
                 rect.origin,CGPoint(x:rect.maxX,y:rect.maxY))
        c.restoreGState()
        c.saveGState(); c.addPath(path); c.setLineWidth(1.25); c.replacePathWithStrokedPath(); c.clip()
        let edge=dark ? [color(tinted ? 0xf6d6b6 : 0xeed7be,tinted ? 123/255.0 : 73/255.0),color(0xffffff,23/255.0),color(0xdcc5a9,50/255.0)]
            : [color(tinted ? 0xd7c2a8 : 0xdde2ea),color(0xe6ebf1),color(0xd3d9e2)]
        gradient(c,rect,edge,rect.origin,CGPoint(x:rect.maxX,y:rect.maxY))
        c.restoreGState()
    }
    static func canvas(_ draw:@escaping (CGContext)->Void) -> some View {
        Canvas { context,_ in
            context.withCGContext { c in
                c.saveGState(); c.scaleBy(x:0.5,y:0.5); draw(c); c.restoreGState()
            }
        }
    }
    static func stamp(_ date:Date=Date()) -> String {
        let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
        f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:date)
    }
}

extension ShareCanvas {
    static func paragraph(_ value:String,size:CGFloat,rgb:UInt32,bold:Bool,spacing:CGFloat,
                          width:CGFloat,lines:Int) -> (NSAttributedString,CGFloat) {
        let p=NSMutableParagraphStyle()
        p.lineSpacing=spacing
        p.lineBreakMode = .byWordWrapping
        let attrs:[NSAttributedString.Key:Any]=[
            .font:shareFont(size,bold:bold,containsCJK:value.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) }),
            .foregroundColor:NSColor(cgColor:color(rgb)) ?? .white,.paragraphStyle:p
        ]
        func measure(_ string:String) -> (NSAttributedString,CGFloat) {
            let a=NSAttributedString(string:string,attributes:attrs)
            let setter=CTFramesetterCreateWithAttributedString(a)
            let full=CTFramesetterSuggestFrameSizeWithConstraints(setter,CFRange(location:0,length:0),nil,
                                                                   CGSize(width:width,height:.greatestFiniteMagnitude),nil).height
            let path=CGPath(rect:CGRect(x:0,y:0,width:width,height:ceil(full)+4),transform:nil)
            let frame=CTFramesetterCreateFrame(setter,CFRange(location:0,length:0),path,nil)
            let n=max(1,CFArrayGetCount(CTFrameGetLines(frame)))
            let first=size*1.29
            let step=bold ? size*1.56 : size*1.12+spacing
            return (a,ceil(first+CGFloat(n-1)*step))
        }
        let measured=measure(value)
        let setter=CTFramesetterCreateWithAttributedString(measured.0)
        let path=CGPath(rect:CGRect(x:0,y:0,width:width,height:measured.1*3+100),transform:nil)
        let frame=CTFramesetterCreateFrame(setter,CFRange(location:0,length:0),path,nil)
        let rows=CTFrameGetLines(frame) as! [CTLine]
        guard rows.count>lines, lines>0 else { return measured }
        let range=CTLineGetStringRange(rows[lines-1])
        let ns=value as NSString
        let end=min(ns.length,range.location+range.length)
        let clipped=ns.substring(with:ns.rangeOfComposedCharacterSequences(for:NSRange(location:0,length:end)))
            .trimmingCharacters(in:.whitespacesAndNewlines)
        return measure(clipped+"…")
    }

    static func paragraphDraw(_ c:CGContext,_ paragraph:NSAttributedString,_ rect:CGRect) {
        guard paragraph.length>0 else { return }
        let font=paragraph.attribute(.font,at:0,effectiveRange:nil) as? NSFont
        let size=font?.pointSize ?? 52
        let bold=size>=45
        let step=bold ? size*1.56 : size*1.12+12
        let setter=CTFramesetterCreateWithAttributedString(paragraph)
        let path=CGPath(rect:CGRect(x:0,y:0,width:rect.width,height:rect.height*3+100),transform:nil)
        let frame=CTFramesetterCreateFrame(setter,CFRange(location:0,length:0),path,nil)
        let lines=CTFrameGetLines(frame) as! [CTLine]
        c.saveGState()
        c.translateBy(x:rect.minX,y:rect.minY+size*1.08); c.scaleBy(x:1,y:-1)
        for (index,line) in lines.enumerated() {
            c.textPosition=CGPoint(x:0,y:-CGFloat(index)*step)
            CTLineDraw(line,c)
        }
        c.restoreGState()
    }
}
