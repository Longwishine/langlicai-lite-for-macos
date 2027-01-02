import SwiftUI

enum RealizedArtworkLayout {
    static let settlementOrbit=CGPoint(x:540,y:825)
    static let settlementCoin=CGPoint(x:535,y:815)
    static let settlementCoinDiameter:CGFloat=520
}

struct RealizedArtwork:View {
    let title:String
    let currency:Currency
    let net:Decimal
    let gain:Decimal
    let loss:Decimal
    let wins:Int
    let losses:Int
    let showAmounts:Bool
    let dark:Bool
    var top:[RealizedShareRow]=[]
    var settlement:Sale?=nil
    private var white:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var muted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var up:UInt32 { dark ? 0x7dcd9e : 0x148e52 }
    private var down:UInt32 { dark ? 0xe8807a : 0xce3e38 }
    private func color(_ x:Decimal) -> UInt32 { x>0 ? up : x<0 ? down : white }
    private func amount(_ x:Decimal) -> String {
        showAmounts ? money(x,currency,signed:true) : (x>0 ? "盈利" : x<0 ? "亏损" : "持平")
    }
    private var rate:String {
        guard let sale=settlement else { return "" }
        return (sale.pnl>=0 ? "+" : "")+percent(sale.pnl,sale.releasedCost)
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ col:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=936) {
                    ShareCanvas.text(c,s,x,y,size,col,bold:bold,align:align,maxWidth:max)
                }
                if let sale=settlement {
                    ShareCanvas.orbit(c,at:RealizedArtworkLayout.settlementOrbit,scale:1.02,dark:dark)
                    ShareCanvas.masthead(c,left:80,top:84,logo:58,title:32,white:white,muted:muted,dark:dark)
                    t(ShareCanvas.stamp(),1000,124,26,muted,false,1,420)
                    ShareCanvas.rule(c,80,178,1000,dark)
                    ShareCanvas.number(c,sale.symbol,76,304,90,white,maxWidth:928)
                    t(title == sale.symbol ? "" : title.replacingOccurrences(of:" · "+sale.symbol,with:""),81,366,33,muted)
                    t("已实现收益率",81,1217,30,dark ? 0xeab78d : 0x8c6239)
                    ShareCanvas.percentage(c,rate,74,1365,148,white,maxWidth:925)
                    ShareCanvas.rule(c,80,1429,1000,dark)
                    t("已实现盈亏",81,1505,28,muted)
                    ShareCanvas.number(c,showAmounts ? money(net,currency,signed:true) : "••••",999,1508,49,white,align:1,maxWidth:675)
                    ShareCanvas.rule(c,80,1555,1000,dark)
                    c.setStrokeColor(ShareCanvas.color(white,0.2)); c.setLineWidth(1.5)
                    c.move(to:CGPoint(x:540,y:1599)); c.addLine(to:CGPoint(x:540,y:1691)); c.strokePath()
                    t("买入均价",81,1623,27,muted); t("卖出价",593,1623,27,muted)
                    ShareCanvas.number(c,showAmounts ? money(sale.averageCost,currency) : "••••",80,1689,44,white,maxWidth:405)
                    ShareCanvas.number(c,showAmounts ? money(sale.price,currency) : "••••",592,1689,44,white,maxWidth:405)
                    ShareCanvas.rule(c,80,1796,1000,dark)
                    t("浪理财 · 个人投资组合看板",80,1848,22,muted)
                    t("按卖出流水结转计算",1000,1848,22,muted,false,1)
                } else {
                    ShareCanvas.masthead(c,left:72,top:78,logo:56,title:32,white:white,muted:muted,dark:dark)
                    t(ShareCanvas.stamp(),1008,116,24,muted,false,1,420)
                    ShareCanvas.rule(c,72,174,1008,dark)
                    t("累计已实现收益",72,272,56,white,true); t("按卖出流水结转统计",74,326,26,muted)
                    ShareCanvas.card(c,CGRect(x:72,y:378,width:936,height:292),30,dark)
                    t("累计净盈亏",112,442,26,muted)
                    ShareCanvas.number(c,amount(net),112,558,96,color(net),maxWidth:856)
                    let wr=Double(wins)*100/Double(max(1,wins+losses))
                    t(String(format:"胜率 %.2f%%  (%d 盈 / %d 亏)",wr,wins,losses),112,626,26,muted)
                    ShareCanvas.card(c,CGRect(x:72,y:706,width:456,height:210),26,dark)
                    ShareCanvas.card(c,CGRect(x:552,y:706,width:456,height:210),26,dark)
                    t("盈利总计 · \(wins) 笔",106,770,24,muted); ShareCanvas.number(c,amount(gain),106,858,52,up,maxWidth:388)
                    t("亏损总计 · \(losses) 笔",586,770,24,muted); ShareCanvas.number(c,amount(loss),586,858,52,down,maxWidth:388)
                    if !top.isEmpty {
                        t("主要已结转标的",72,998,28,muted,true)
                        for (i,row) in top.prefix(4).enumerated() {
                            let y=1032+CGFloat(i)*176
                            ShareCanvas.card(c,CGRect(x:72,y:y,width:936,height:152),26,dark)
                            t(row.symbol,224,y+86,36,white,true,0,380)
                            let value=showAmounts ? money(row.pnl,row.currency,signed:true) : (row.pnl>0 ? "盈利" : row.pnl<0 ? "亏损" : "持平")
                            ShareCanvas.number(c,value,972,y+90,40,color(row.pnl),align:1,maxWidth:420)
                        }
                    }
                    ShareCanvas.rule(c,72,1796,1008,dark)
                    t("浪理财 · 个人投资组合看板",72,1848,22,muted)
                    t("按卖出流水结转计算 · 仅供参考",1008,1848,22,muted,false,1,450)
                }
            }.frame(width:540,height:960)
            if settlement != nil { ArtworkBrandMark(size:29).position(x:54.5,y:56) }
            else { ArtworkBrandMark(size:28).position(x:50,y:53) }
            if let sale=settlement {
                ShareCoin(symbol:sale.symbol,diameter:RealizedArtworkLayout.settlementCoinDiameter/2,dark:dark)
                    .position(x:RealizedArtworkLayout.settlementCoin.x/2,y:RealizedArtworkLayout.settlementCoin.y/2)
            } else {
                ForEach(Array(top.prefix(4).enumerated()),id:\.offset) { i,row in
                    ShareCoin(symbol:row.symbol,diameter:48,dark:dark).position(x:76,y:CGFloat(1108+i*176)/2)
                }
            }
        }.frame(width:540,height:960)
    }
}
