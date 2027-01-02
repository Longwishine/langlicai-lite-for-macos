import SwiftUI
import CoreImage.CIFilterBuiltins
import AppKit

struct NewsArtwork:View {
    let item:NewsItem
    var title:String? = nil
    var dark:Bool = true
    var related:[String]? = nil
    private var copy:NewsHeadline { NewsHeadline.split(title ?? item.title) }
    private var white:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var muted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var accent:UInt32 { dark ? 0xe7bc96 : 0x8a653e }
    private var tickers:[String] {
        Array((related ?? NewsTickerDirectory.tickers(item.title,fallback:item.symbol)).prefix(3))
    }
    var body:some View {
        let headline=ShareCanvas.paragraph(copy.title,size:52,rgb:white,bold:true,spacing:14,width:936,lines:7)
        let summary=ShareCanvas.paragraph(copy.summary,size:33,rgb:dark ? 0xb6bac4 : 0x4b525e,bold:false,spacing:12,width:936,lines:10)
        let titleBottom=318+headline.1
        let bodyTop=titleBottom+(copy.summary.isEmpty ? 0 : 42)
        let bodyBottom=bodyTop+(copy.summary.isEmpty ? 0 : summary.1)
        let tickerTop=bodyBottom+54
        let divider=bodyBottom+(tickers.isEmpty ? 0 : 194)+64
        let height=divider+178
        return ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,height:height,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ col:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=936) {
                    ShareCanvas.text(c,s,x,y,size,col,bold:bold,align:align,maxWidth:max)
                }
                t("浪理财",148,118,32,white,true); t("财经快讯",260,117,24,accent,true)
                let src=item.source.isEmpty ? "财经快讯" : item.source
                let font=NSFont.systemFont(ofSize:23,weight:.bold)
                let sw=min(420,(src as NSString).size(withAttributes:[.font:font]).width+40)
                let pill=CGPath(roundedRect:CGRect(x:1008-sw,y:84,width:sw,height:46),cornerWidth:23,cornerHeight:23,transform:nil)
                c.addPath(pill); c.setFillColor(ShareCanvas.color(dark ? 0xffffff : 0x000000,dark ? 0.14 : 0.06)); c.fillPath()
                c.addPath(pill); c.setStrokeColor(ShareCanvas.color(dark ? 0xffffff : 0x000000,dark ? 0.18 : 0.11))
                c.setLineWidth(1.2); c.strokePath()
                t(src,1008-sw/2,116,23,white,true,0.5,sw-32)
                ShareCanvas.rule(c,72,190,1008,dark)
                let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy.MM.dd  HH:mm"
                ShareCanvas.number(c,f.string(from:item.date),72,272,24,muted,maxWidth:460)
                ShareCanvas.paragraphDraw(c,headline.0,CGRect(x:72,y:318,width:936,height:headline.1))
                if !copy.summary.isEmpty {
                    ShareCanvas.paragraphDraw(c,summary.0,CGRect(x:72,y:bodyTop,width:936,height:summary.1))
                }
                if !tickers.isEmpty {
                    t("关联标的",72,tickerTop+26,22,muted,true)
                    let pw=min(236,(936-18*CGFloat(tickers.count-1))/CGFloat(tickers.count))
                    for (i,s) in tickers.enumerated() {
                        let x=72+CGFloat(i)*(pw+18)
                        ShareCanvas.card(c,CGRect(x:x,y:tickerTop+52,width:pw,height:88),22,dark)
                        t(s,x+88,tickerTop+106,28,white,true,0,pw-108)
                    }
                }
                ShareCanvas.rule(c,72,divider,1008,dark)
                t("浪理财",72,divider+80,25,white,true)
                ShareCanvas.wordmark(c,160,divider+79,22,muted,dark:dark)
                t("·  个人投资组合看板",268,divider+80,22,muted)
                t("资讯来自公开信源 · 内容仅供参考，不构成投资建议",72,divider+116,20,muted)
            }.frame(width:540,height:height/2)
            ArtworkBrandMark(size:29).position(x:50.5,y:53.5)
            let pw=min(CGFloat(236),(936-18*CGFloat(max(0,tickers.count-1)))/CGFloat(max(1,tickers.count)))
            ForEach(Array(tickers.enumerated()),id:\.offset) { i,s in
                StockBadge(symbol:s,size:26).position(x:(72+CGFloat(i)*(pw+18)+46)/2,y:(tickerTop+96)/2)
            }
            if let qr=Self.qr(item.url) {
                Image(nsImage:qr).resizable().interpolation(.none).frame(width:60,height:60)
                    .background(.white,in:RoundedRectangle(cornerRadius:2))
                    .clipShape(RoundedRectangle(cornerRadius:2))
                    .position(x:474,y:(divider+88)/2)
            }
        }.frame(width:540,height:height/2).environment(\.colorScheme,dark ? .dark : .light)
    }
    static func qr(_ url:URL) -> NSImage? {
        func fallback() -> NSImage? {
            guard let path=NativeResources.bundle.url(forResource:"share_brand_qr",withExtension:"png",subdirectory:"Artwork") else { return nil }
            return NSImage(contentsOf:path)
        }
        let value=url.absoluteString.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty, let data=value.data(using:.utf8) else { return fallback() }
        let filter=CIFilter.qrCodeGenerator()
        filter.message=data
        filter.correctionLevel=value.count>140 ? "L" : "M"
        guard let code=filter.outputImage else { return fallback() }
        let padded=code.applyingFilter("CIFalseColor",parameters:["inputColor0":CIColor(red:0.067,green:0.075,blue:0.09),"inputColor1":CIColor(red:1,green:1,blue:1)])
        let white=CIImage(color:.white).cropped(to:code.extent.insetBy(dx:-1,dy:-1))
        let enlarged=padded.composited(over:white).transformed(by:CGAffineTransform(scaleX:4,y:4))
        guard let cg=CIContext().createCGImage(enlarged,from:enlarged.extent) else { return nil }
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
}
