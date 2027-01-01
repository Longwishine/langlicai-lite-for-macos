import SwiftUI

struct WeatherDetail: View {
    @Environment(\.windowDismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let title: String
    let samples: [(Double,Double)]
    let holdings: Bool
    var indices: [MarketIndex] = []
    var marketSelection=false
    @State private var choosing = false
    var score: WeatherScore? { WeatherScore.calculate(samples,holdings:holdings) }
    var valid: [(Double,Double)] { samples.filter {$0.0.isFinite && $0.1.isFinite && $0.1>0} }
    var positive: Int { valid.filter {$0.0>=0}.count }
    var dispersion: Double {
        guard let score, let maxWeight=valid.map(\.1).max() else { return 0 }
        let total=valid.reduce(0.0) {$0+$1.1/maxWeight}
        return sqrt(valid.reduce(0.0) {$0+pow($1.0-score.average,2)*$1.1/maxWeight}/total)
    }
    var body: some View {
        ScrollView {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(title).font(.title2.bold())
                Spacer()
                if let score {
                    CopyImageButton {
                        WeatherArtwork(title:title,score:score,holdings:holdings,positive:positive,
                                       worst:valid.map(\.0).min() ?? 0,dispersion:dispersion,dark:scheme == .dark)
                    }
                }
                AndroidCloseButton { dismiss() }
            }
            if let score {
                HStack(spacing:14) {
                    WeatherGlyph(temperature:score.temperature).frame(width:48,height:48)
                    VStack(alignment:.leading,spacing:3) {
                        Text("\(score.temperature)° · \(score.title)").font(.title2.bold())
                        Text("\(score.count) 个有效样本").font(.caption).foregroundStyle(Ink.muted)
                    }
                    Spacer()
                }.padding(14).frame(maxWidth:.infinity).surface(radius:14)
                HStack {
                    Text("上涨或持平  \(positive)").foregroundStyle(Ink.up)
                    Spacer()
                    Text("下跌  \(valid.count-positive)").foregroundStyle(Ink.down)
                }.font(.caption.bold())
                GeometryReader { g in
                    HStack(spacing:2) {
                        if positive>0 { Ink.up.frame(width:max(0,(g.size.width-2)*CGFloat(positive)/CGFloat(max(1,valid.count)))) }
                        if positive<valid.count { Ink.down }
                    }.clipShape(Capsule())
                }.frame(height:6)
                HStack {
                    tile(holdings ? "市值加权" : "等权平均",String(format:"%+.2f%%",score.average),score.average >= 0 ? Ink.up : Ink.down)
                    let worst=valid.map(\.0).min() ?? 0
                    tile(holdings ? "最弱样本" : "最弱指数",String(format:"%+.2f%%",worst),worst >= 0 ? Ink.up : Ink.down)
                }
                HStack {
                    tile("上涨 / 总数","\(positive) / \(valid.count)",Ink.text)
                    tile("走势分化",String(format:"%.2f",dispersion),Ink.text)
                }
                if holdings {
                    let maxWeight=valid.map(\.1).max() ?? 0
                    let total=valid.reduce(0.0) {$0+$1.1/max(1,maxWeight)}
                    let largest=total>0 ? (maxWeight/max(1,maxWeight))/total*100 : 0
                    tile("最大单一仓位",String(format:"%.1f%%",largest),Ink.text)
                }
            } else {
                Text("暂无有效行情，暂不计算天气。").foregroundStyle(Ink.muted).padding(14).surface()
            }
            Text("按当前可用行情计算，不预测未来走势。").font(.caption).foregroundStyle(Ink.muted)
            if !indices.isEmpty { Button("选择指数") { choosing=true } }
        }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .windowSheet(isPresented:$choosing,width:400,height:520) { WeatherIndexSelection(indices:indices,marketSelection:marketSelection) }
    }
    func tile(_ title:String,_ value:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).font(.caption).foregroundStyle(Ink.muted)
            Text(value).font(.headline).foregroundStyle(color)
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
    }
}

enum WeatherPreferences {
    static func excluded(_ raw:String) -> Set<String> { Set(raw.split(separator:"|").map(String.init)) }
    static func filtered(_ indices:[MarketIndex], raw:String) -> [MarketIndex] {
        let hidden=excluded(raw)
        return indices.filter {!hidden.contains($0.id)}
    }
}
struct WeatherIndexSelection: View {
    @Environment(\.windowDismiss) private var dismiss
    @AppStorage("weatherExcluded") private var excluded=""
    @AppStorage("marketWeatherSelection") private var selected="s_usINX|s_usIXIC|s_usDJI"
    let indices:[MarketIndex]
    var marketSelection=false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text("选择指数").font(.title2.bold()); Spacer(); AndroidInlineButton(title:"完成") { dismiss() } }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(indices) { index in
                        Toggle(index.name,isOn:Binding(get:{
                            marketSelection ? WeatherPreferences.excluded(selected).contains(index.id) : !WeatherPreferences.excluded(excluded).contains(index.id)
                        },set:{ enabled in
                            var ids=WeatherPreferences.excluded(marketSelection ? selected : excluded)
                            if enabled == marketSelection { ids.insert(index.id) } else { ids.remove(index.id) }
                            if marketSelection { selected=ids.sorted().joined(separator:"|") }
                            else { excluded=ids.sorted().joined(separator:"|") }
                        })).toggleStyle(AndroidLabeledToggleStyle())
                    }
                }
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
