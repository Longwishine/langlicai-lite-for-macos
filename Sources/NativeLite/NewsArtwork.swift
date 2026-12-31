import SwiftUI
import CoreImage.CIFilterBuiltins
import AppKit

struct NewsArtwork: View {
    let item:NewsItem
    var title:String? = nil
    var dark:Bool = true
    var related:[String]? = nil
    private var copy:NewsHeadline { NewsHeadline.split(title ?? item.title) }
    private var paper:Color { dark ? Color(red:0.09,green:0.10,blue:0.12) : Color(red:0.97,green:0.98,blue:0.99) }
    private var ink:Color { dark ? Color(white:0.96) : Color(red:0.09,green:0.10,blue:0.12) }
    private var secondary:Color { dark ? Color(red:0.71,green:0.73,blue:0.77) : Color(red:0.29,green:0.32,blue:0.37) }
    private var line:Color { ink.opacity(0.14) }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                ArtworkBrandTitle(foreground:ink,secondary:secondary)
                Text("财经快讯").font(.system(size:13,weight:.semibold)).foregroundStyle(secondary)
                Spacer()
                Text(item.source).font(.system(size:12,weight:.semibold))
                    .padding(.horizontal,10).padding(.vertical,5)
                    .background(ink.opacity(0.08),in:Capsule())
            }
            Rectangle().fill(line).frame(height:1).padding(.top,22)
            Text(stamp).font(.system(size:12,weight:.medium)).foregroundStyle(secondary)
                .padding(.top,19).padding(.bottom,12)
            Text(copy.title).font(.system(size:26,weight:.bold)).lineLimit(7)
                .fixedSize(horizontal:false,vertical:true)
            if !copy.summary.isEmpty {
                Text(copy.summary).font(.system(size:16)).foregroundStyle(secondary)
                    .lineLimit(7).fixedSize(horizontal:false,vertical:true).padding(.top,20)
            }
            let tickers=related ?? NewsTickerDirectory.tickers(item.title,fallback:item.symbol)
            if !tickers.isEmpty {
                Text("关联标的").font(.system(size:11,weight:.semibold)).foregroundStyle(secondary).padding(.top,24)
                HStack(spacing:8) {
                    ForEach(tickers,id:\.self) { symbol in
                        HStack(spacing:8) {
                            StockBadge(symbol:symbol,size:26)
                            Text(symbol).font(.system(size:15,weight:.bold))
                        }.padding(9).padding(.horizontal,4).background(ink.opacity(0.07),in:RoundedRectangle(cornerRadius:11))
                    }
                }.padding(.top,7)
            }
            Rectangle().fill(line).frame(height:1).padding(.top,31).padding(.bottom,16)
            HStack(alignment:.center,spacing:8) {
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:5) {
                        Text("浪理财").font(.system(size:13,weight:.bold))
                        Text("Langlicai · 个人投资组合看板").font(.system(size:11)).foregroundStyle(secondary)
                    }
                    Text("资讯来自公开信源 · 内容仅供参考，不构成投资建议")
                        .font(.system(size:10)).foregroundStyle(secondary)
                }
                Spacer(minLength:0)
                if let qr=Self.qr(item.url) {
                    Image(nsImage:qr).resizable().interpolation(.none).frame(width:58,height:58)
                }
            }
        }.padding(36).frame(width:540,alignment:.leading).foregroundStyle(ink)
            .background(paper).environment(\.colorScheme,dark ? .dark : .light)
    }
    private var stamp:String {
        let f=DateFormatter()
        f.timeZone=TimeZone(identifier:"Asia/Shanghai")
        f.dateFormat="yyyy.MM.dd  HH:mm"
        return f.string(from:item.date)
    }
    static func qr(_ url:URL) -> NSImage? {
        guard url.scheme=="https", let data=url.absoluteString.data(using:.utf8) else { return nil }
        let filter=CIFilter.qrCodeGenerator()
        filter.message=data
        filter.correctionLevel="M"
        guard let code=filter.outputImage else { return nil }
        let enlarged=code.transformed(by:CGAffineTransform(scaleX:4,y:4))
        guard let cg=CIContext().createCGImage(enlarged,from:enlarged.extent) else { return nil }
        return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
    }
}
