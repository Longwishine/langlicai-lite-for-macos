import SwiftUI

enum WeatherArtworkLayout {
    /// Android's WeatherShare draws in a 1080 × 1920 coordinate space.
    static let orbCenter=CGPoint(x:540,y:660)
    static let orbRadius:CGFloat=330
    static let iconSize:CGFloat=340
    static func scope(title:String,holdings:Bool,globalRealtime:Bool) -> String? {
        guard !holdings else { return nil }
        switch title {
        case "市场天气": return "交易中"
        case "全球天气": return globalRealtime ? "交易中" : "最近交易日"
        default: return nil
        }
    }
    static func metadata(scope:String?,holdings:Bool,count:Int) -> String {
        [scope,holdings ? "市值加权 · \(count) 个持仓" : "等权 · \(count) 个样本"]
            .compactMap {$0}.joined(separator:" · ")
    }
}

struct WeatherArtwork:View {
    let title:String
    let score:WeatherScore
    let holdings:Bool
    let positive:Int
    let worst:Double
    let dispersion:Double
    let dark:Bool
    var scopeLabel:String?=nil
    var generatedAt:Date?=nil
    private var white:UInt32 { dark ? 0xf4f3f0 : 0x14171d }
    private var muted:UInt32 { dark ? 0xaaa9aa : 0x646c7a }
    private var up:UInt32 { dark ? 0x7dcd9e : 0x148e52 }
    private var down:UInt32 { dark ? 0xe8807a : 0xce3e38 }
    private func pct(_ x:Double) -> String { String(format:"%+.2f%%",locale:Locale(identifier:"en_US_POSIX"),x) }
    private func movement(_ x:Double) -> UInt32 { x>0 ? up : x<0 ? down : white }
    var body:some View {
        ZStack(alignment:.topLeading) {
            ShareCanvas.canvas { c in
                ShareCanvas.background(c,dark:dark)
                func t(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ col:UInt32,_ bold:Bool=false,_ align:CGFloat=0,_ max:CGFloat=936) {
                    ShareCanvas.text(c,s,x,y,size,col,bold:bold,align:align,maxWidth:max)
                }
                ShareCanvas.masthead(c,left:72,top:78,logo:56,title:32,white:white,muted:muted,dark:dark)
                ShareCanvas.number(c,ShareCanvas.stamp(generatedAt ?? Date()),1008,116,24,muted,align:1,maxWidth:420)
                ShareCanvas.rule(c,72,174,1008,dark)
                t(title,72,276,68,white,true)
                let scope=scopeLabel ?? WeatherArtworkLayout.scope(title:title,holdings:holdings,
                    globalRealtime:UserDefaults.standard.bool(forKey:"globalRealtime"))
                t(WeatherArtworkLayout.metadata(scope:scope,holdings:holdings,count:score.count),74,330,28,muted)
                let orb=WeatherArtworkLayout.orbCenter, radius=WeatherArtworkLayout.orbRadius
                c.saveGState(); c.clip(to:CGRect(x:orb.x-radius,y:orb.y-radius,width:radius*2,height:radius*2))
                ShareCanvas.radial(c,orb,radius,[ShareCanvas.color(dark ? 0xffffff : 0xd6dce6,0.157),
                    ShareCanvas.color(dark ? 0xffffff : 0xd6dce6,0.039),
                    ShareCanvas.color(dark ? 0xffffff : 0xd6dce6,0)],locations:[0,0.55,1])
                c.restoreGState()
                ShareCanvas.number(c,"\(score.temperature)°",540,950,136,white,align:0.5,maxWidth:520)
                t(score.title,540,1022,40,muted,true,0.5)
                let negative=max(0,score.count-positive)
                t("上涨或持平  \(positive)",72,1094,24,up,true)
                t("下跌  \(negative)",1008,1094,24,negative>0 ? down : muted,true,1)
                let w=936*CGFloat(positive)/CGFloat(max(1,score.count))
                if positive>0 {
                    c.setFillColor(ShareCanvas.color(up))
                    c.fillEllipse(in:CGRect(x:72,y:1110,width:14,height:14))
                    c.fill(CGRect(x:79,y:1110,width:max(0,w-7-(negative>0 ? 6 : 0)),height:14))
                }
                if negative>0 {
                    c.setFillColor(ShareCanvas.color(down))
                    c.fill(CGRect(x:72+w,y:1110,width:936-w-7,height:14))
                    c.fillEllipse(in:CGRect(x:994,y:1110,width:14,height:14))
                }
                func tile(_ x:CGFloat,_ y:CGFloat,_ name:String,_ value:String,_ col:UInt32) {
                    ShareCanvas.card(c,CGRect(x:x,y:y,width:456,height:196),26,dark)
                    t(name,x+32,y+64,24,muted)
                    ShareCanvas.number(c,value,x+32,y+142,52,col,maxWidth:392)
                }
                tile(72,1178,holdings ? "市值加权" : "等权平均",pct(score.average),movement(score.average))
                tile(552,1178,holdings ? "最弱样本" : "最弱指数",pct(worst),movement(worst))
                tile(72,1396,"上涨 / 总数","\(positive) / \(score.count)",white)
                tile(552,1396,"走势分化",String(format:"%.2f",locale:Locale(identifier:"en_US_POSIX"),dispersion),white)
                ShareCanvas.rule(c,72,1796,1008,dark)
                t("浪理财 · 个人投资组合看板",72,1848,22,muted)
                t("按当前可用行情计算，不预测未来走势",1008,1848,22,muted,false,1,470)
            }.frame(width:540,height:960)
            ArtworkBrandMark(size:28).position(x:50,y:53)
            WeatherGlyph(temperature:score.temperature)
                .frame(width:WeatherArtworkLayout.iconSize/2,height:WeatherArtworkLayout.iconSize/2)
                .position(x:WeatherArtworkLayout.orbCenter.x/2,y:WeatherArtworkLayout.orbCenter.y/2)
        }.frame(width:540,height:960)
            .environment(\.colorScheme,dark ? .dark : .light)
    }
}
