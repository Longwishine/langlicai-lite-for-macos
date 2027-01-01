import SwiftUI
import AppKit

struct ShareCoin:View {
    let symbol:String
    let diameter:CGFloat
    var tilt:Double = -22
    var body:some View {
        ZStack {
            Circle().fill(.black.opacity(0.26)).blur(radius:diameter*0.035).offset(y:diameter*0.065)
            ZStack {
                Circle().fill(LinearGradient(colors:[Color(white:0.52),Color(red:0.89,green:0.80,blue:0.71),Color(red:0.47,green:0.39,blue:0.33),Color(white:0.83)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .offset(y:diameter*0.025)
                Circle().fill(AngularGradient(colors:[Color(white:0.7),Color(white:0.96),Color(white:0.60),Color(white:0.97),Color(white:0.7)],center:.center))
                Circle().fill(RadialGradient(colors:[.white,Color(red:0.97,green:0.95,blue:0.92)],center:.topLeading,startRadius:0,endRadius:diameter))
                    .padding(diameter*0.025)
                StockBadge(symbol:symbol,size:diameter*0.81)
                Circle().strokeBorder(Color.black.opacity(0.08),lineWidth:1).padding(diameter*0.038)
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
            StockBadge(symbol:symbol,size:diameter*(24.0/33.0))
            Circle().strokeBorder(.black.opacity(0.08),lineWidth:0.5).padding(diameter*0.045)
        }.frame(width:diameter,height:diameter)
    }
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
                t(sample ? "示例预览" : ShareCanvas.stamp(),1000,124,26,muted,false,1,420)
                ShareCanvas.rule(c,80,178,1000,dark)
                ShareCanvas.number(c,account ? title : symbol ?? title,76,304,account ? 74 : 90,white,maxWidth:690)
                let detail=account ? "浪理财 · 个人投资组合看板" : (title == symbol ? "" : title)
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
                t(footerLabel,80,1848,22,muted)
                t("行情数据仅供参考",1000,1848,22,muted,false,1)
            }.frame(width:540,height:960)
            if account {
                ArtworkBrandMark(size:195).frame(width:195,height:43).position(x:270,y:329)
            } else if let symbol {
                ShareCoin(symbol:symbol,diameter:260).position(x:267.5,y:407.5)
            }
            if !account {
                ArtworkBrandMark(size:29).position(x:54.5,y:56)
            }
        }.frame(width:540,height:960)
    }
}
