import SwiftUI

enum MarketMapLayout {
    static func height(width:CGFloat,wide:Bool,split:Bool) -> CGFloat {
        if split { return min(360,max(240,width*0.4)) }
        return wide ? 196.875 : 140.625
    }
}

struct MarketPage: View {
    @EnvironmentObject var store: PortfolioStore
    var open: (String)->Void
    var wide=false
    @State private var region = "全部"
    @State private var now=Date()
    @AppStorage("globalRealtime") private var liveOnly = false
    @State private var selectedIndex: MarketIndex?
    @State private var weatherScope: String?
    @AppStorage("marketWeatherSelection") private var marketWeatherSelection = "s_usINX|s_usIXIC|s_usDJI"
    @State private var measuredWidth:CGFloat=0
    private let regions = ["全部","美洲","欧洲","亚洲","其他","表现"]
    private let keys = ["美洲":"america","欧洲":"europe","亚洲":"asia","其他":"other"]
    private func fresh(_ i:MarketIndex,at date:Date) -> Bool {
        (i.fetchedAt ?? store.indicesFetched).map { (0...120).contains(date.timeIntervalSince($0)) } ?? false
    }
    private var split:Bool { LiteContentLayout.isSplit(measuredWidth) }
    private func visible(at date:Date) -> [MarketIndex] {
        store.indices.filter {
            (keys[region] == nil || keys[region] == $0.region) &&
            (!liveOnly || (fresh($0,at:date) && ["open","open-delayed","delayed","delay","stale"].contains($0.status.lowercased())))
        }
    }
    var body: some View {
        let date=max(now,Date())
        let selection=WeatherPreferences.excluded(marketWeatherSelection)
        let localWeather=store.indices.filter { fresh($0,at:date) && selection.contains($0.id) && $0.status.lowercased()=="open" }
        let globalWeather=store.indices.filter { !liveOnly || (fresh($0,at:date) && $0.status.lowercased()=="open") }
        let visible=self.visible(at:date)
        let breadth=MarketMapBreadth(changes:visible.map(\.change))
        VStack(alignment:.leading,spacing:14) {
        HStack {
            Text("市场").font(NativeTypography.heading(23)).frame(height:30,alignment:.leading)
            Spacer()
            MarketModePicker(liveOnly:$liveOnly)
        }
        if split {
            HStack(alignment:.top,spacing:12) {
                weatherCards(local:localWeather,global:globalWeather,selectedCount:selection.count)
                    .frame(width:(measuredWidth-12)*0.61)
                TradingClock().frame(maxWidth:.infinity)
            }
        } else {
            weatherCards(local:localWeather,global:globalWeather,selectedCount:selection.count)
                .padding(.top,1).padding(.bottom,-4.5)
            TradingClock().padding(.bottom,-1)
        }
        HStack(spacing:5.625) {
            ForEach(regions,id:\.self) { r in
                Button { region=r } label: {
                    Text(r).font(.system(size:12.2,weight:.bold))
                        .foregroundStyle(region == r ? Ink.background : Ink.muted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth:.infinity,minHeight:37.5)
                        .background {
                            let shape=RoundedRectangle(cornerRadius:12.2)
                            if region == r {
                                shape.fill(LinearGradient(colors:[Ink.adaptive(0xf2f3f5,0x22252b),Ink.adaptive(0xe4e6ea,0x16191f)],
                                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                            } else {
                                shape.fill(LinearGradient(colors:[Ink.glassPillTop,Ink.glassPillBottom],
                                                          startPoint:.topLeading,endPoint:.bottomTrailing))
                                    .overlay(shape.strokeBorder(Ink.stroke,lineWidth:0.75))
                            }
                        }
                }.buttonStyle(.plain)
            }
        }.padding(.trailing,5.625).padding(.bottom,1)
        if !visible.isEmpty {
            VStack(spacing:0) {
                InteractiveWorldMap(indices:visible,height:MarketMapLayout.height(width:measuredWidth,wide:wide,split:split))
                if breadth.total>0 {
                    HStack {
                        Text("上涨  \(breadth.up)").foregroundStyle(Ink.up); Spacer()
                        Text("持平  \(breadth.flat)").foregroundStyle(Ink.muted); Spacer()
                        Text("下跌  \(breadth.down)").foregroundStyle(Ink.down)
                    }.font(.system(size:12,weight:.bold))
                        .padding(.horizontal,12).padding(.top,8)
                    BreadthBar(breadth:breadth).frame(height:6).padding(.horizontal,12).padding(.top,4)
                }
            }.padding(.bottom,14).surface().clipShape(RoundedRectangle(cornerRadius:20))
        }
        MarketIndexPanel(items:visible,grouped:region == "全部",wide:wide,split:split,fetched:store.indicesFetched,
                         freshnessMinute:Int(date.timeIntervalSince1970/60),
                         byPerformance:region == "表现",scope:region,liveOnly:liveOnly,allIndices:store.indices) { selectedIndex=$0 }
            .equatable()
            .task {
                while !Task.isCancelled {
                    if store.indicesFetched == nil || Date().timeIntervalSince(store.indicesFetched ?? .distantPast)>60 {
                        await store.refreshIndices()
                        now=Date()
                    }
                    try? await Task.sleep(for:.seconds(60))
                    now=Date()
                    if !store.autoRefresh { break }
                }
            }
            .windowSheet(item:$selectedIndex,width:500,height:590) { IndexDetail(index:$0) }
            .windowSheet(isPresented:Binding(get:{weatherScope != nil},set:{if !$0 { weatherScope=nil }}),width:460,height:580) {
                let local=weatherScope == "市场天气"
                let items=local ? localWeather : globalWeather
                WeatherDetail(title:weatherScope ?? "市场天气",
                    samples:items.compactMap {Double($0.change).map {($0,1.0)}},holdings:false,
                    indices:local ? store.indices : [],marketSelection:local)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { measuredWidth=geometry.size.width }
                    .onChange(of:geometry.size.width) { _,width in measuredWidth=width }
            }.allowsHitTesting(false)
        }
    }
    private func weatherCards(local:[MarketIndex],global:[MarketIndex],selectedCount:Int) -> some View {
        HStack(spacing:8) {
            weather("市场天气",items:local,caption:"交易中 \(local.count)/\(selectedCount) · 指数设置")
            weather("全球天气",items:global,caption:"\(liveOnly ? "交易中" : "最近交易日") · \(global.count) 个指数")
        }
    }
    func weather(_ name: String, items: [MarketIndex], caption:String) -> some View {
        let score = WeatherScore.calculate(items.compactMap { Double($0.change).map { ($0,1.0) } },holdings:false)
        return Button { weatherScope=name } label: {
          VStack(alignment:.leading,spacing:0) {
            HStack { Text(name).font(.system(size:12.2,weight:.bold)); Spacer(); Text("›").font(.system(size:16.9)) }.foregroundStyle(Ink.muted)
            HStack {
                Text(score.map { "\($0.temperature)°" } ?? "--°")
                    .font(.system(size:score == nil ? 30 : 31.9,weight:.bold))
                    .foregroundStyle(score == nil ? Ink.muted : Ink.text).lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                WeatherGlyph(temperature:score?.temperature).frame(width:54.4,height:54.4)
            }.frame(height:56.25).padding(.top,2).offset(y:-1.5)
            HStack {
                Text(score?.title ?? "暂无数据").font(.system(size:13.1,weight:.bold))
                    .foregroundStyle(score == nil ? Ink.muted : Ink.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:2)
                if let score {
                    let tint=score.average>0 ? Ink.up : score.average<0 ? Ink.down : Ink.muted
                    Text(String(format:"%+.2f%%",score.average)).font(.system(size:10.8,weight:.bold))
                        .foregroundStyle(tint).padding(.horizontal,6).padding(.vertical,2)
                        .background(tint.opacity(0.12),in:RoundedRectangle(cornerRadius:7))
                } else {
                    Text("暂无行情").font(.system(size:10.5,weight:.bold)).foregroundStyle(Ink.muted)
                        .padding(.horizontal,6).padding(.vertical,2).background(Ink.pill,in:RoundedRectangle(cornerRadius:7))
                }
            }.padding(.top,6)
            Text(caption).font(.system(size:10.3)).foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.7).padding(.top,9.5)
          }.foregroundStyle(Ink.text).frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,13.1).padding(.vertical,12)
            .frame(minHeight:152,alignment:.leading).surface()
        }.buttonStyle(.plain)
    }
}
private struct MarketModePicker:View {
    @Binding var liveOnly:Bool
    var body:some View {
        HStack(spacing:0) {
            mode("最近交易日",live:false,width:80)
            mode("交易中",live:true,width:55)
        }.padding(2.8).background(Ink.pill,in:RoundedRectangle(cornerRadius:12.2))
    }
    private func mode(_ title:String,live:Bool,width:CGFloat) -> some View {
        Button { liveOnly=live } label: {
            Text(title).font(.system(size:13,weight:.bold))
                .foregroundStyle(liveOnly==live ? Ink.text : Ink.muted)
                .frame(width:width,height:32)
                .background(liveOnly==live ? Ink.primaryTile : .clear,in:RoundedRectangle(cornerRadius:15))
        }.buttonStyle(.plain)
    }
}
struct MarketMapBreadth {
    let up:Int
    let flat:Int
    let down:Int
    var total:Int { up+flat+down }
    init(changes:[String]) {
        let values=changes.compactMap { Double($0) }.filter(\.isFinite)
        up=values.filter {$0>0}.count
        flat=values.filter {$0==0}.count
        down=values.filter {$0<0}.count
    }
}
private struct BreadthBar:View {
    let breadth:MarketMapBreadth
    var body:some View {
        GeometryReader { geo in
            let segments=[(breadth.up,Ink.up),(breadth.flat,Ink.muted),(breadth.down,Ink.down)].filter {$0.0>0}
            let width=max(0,geo.size.width-CGFloat(max(0,segments.count-1))*3)
            HStack(spacing:3) {
                ForEach(Array(segments.enumerated()),id:\.offset) { _,segment in
                    Capsule().fill(segment.1).frame(width:width*CGFloat(segment.0)/CGFloat(max(1,breadth.total)))
                }
            }
        }
    }
}

struct CatalogStock: Identifiable {
    var id: String
    var name: String
    var group: String
    var parent: String = ""
    var leaf: String = ""
    var groupCode: String = ""
    var leafCode: String = ""
    var parentCode:String { String(groupCode.prefix(2)) }
    static func load(_ file: String) -> [CatalogStock] {
        guard let url = NativeResources.bundle.url(forResource:file,withExtension:"json"),
              let data = try? Data(contentsOf:url), let rows = try? JSONDecoder().decode([[String]].self,from:data) else { return [] }
        return rows.filter {$0.count >= 5}.map {
            CatalogStock(id:$0[0],name:$0[1],group:$0[4],parent:$0[3],leaf:$0.count>6 ? $0[6] : $0[4],
                groupCode:$0[2],leafCode:$0.count>5 ? $0[5] : $0[2])
        }
    }
    static let us = load("heatmap_stocks")
    static let cn = load("heatmap_csi300")
}

struct MapTile {
    var stock: CatalogStock
    var rect: CGRect
}
enum HeatmapViewport {
    static func screenRect(_ rect:CGRect, zoom:CGFloat, pan:CGSize) -> CGRect {
        CGRect(x:rect.minX*zoom+pan.width,y:rect.minY*zoom+pan.height,
               width:rect.width*zoom,height:rect.height*zoom)
    }
    static func inset(_ rect:CGRect) -> CGRect {
        let gap=min(0.55*HeatmapTileStack.pointsPerDP,max(0,min(rect.width,rect.height))*0.08)
        return rect.insetBy(dx:gap,dy:gap)
    }
}
func tileLayout(_ input: [(CatalogStock,Double)], in bounds: CGRect) -> [MapTile] {
    guard bounds.width > 0, bounds.height > 0, !input.isEmpty else { return [] }
    let fallback=(input.map(\.1).filter {$0.isFinite && $0>0}.min() ?? 4)/4
    let sorted = input.map {($0.0,$0.1.isFinite && $0.1>0 ? $0.1 : fallback)}.sorted {$0.1 > $1.1}
    let total = sorted.reduce(0) { $0 + $1.1 }
    let ratio=bounds.width*bounds.height/total
    let areas = sorted.map { $0.1 * ratio }
    var rem = bounds, first = 0, out: [MapTile] = []
    while first < sorted.count && rem.width > 0 && rem.height > 0 {
        let vertical = rem.width >= rem.height, side = min(rem.width,rem.height)
        func worst(_ sum: Double, _ last: Int) -> Double {
            let k = sum*sum/(side*side)
            return max(areas[first]/k,k/areas[last])
        }
        var end = first, sum = areas[first]
        while end+1 < sorted.count && worst(sum+areas[end+1],end+1) <= worst(sum,end) {
            end += 1; sum += areas[end]
        }
        let extent = vertical ? rem.width : rem.height
        let length = end == sorted.count-1 ? extent : min(sum/side,extent)
        var offset = 0.0
        for i in first...end {
            let size = i == end ? side-offset : min(areas[i]/length,side-offset)
            let r = vertical ? CGRect(x:rem.minX,y:rem.minY+offset,width:length,height:size)
                             : CGRect(x:rem.minX+offset,y:rem.minY,width:size,height:length)
            out.append(MapTile(stock:sorted[i].0,rect:r)); offset += size
        }
        rem = vertical ? CGRect(x:rem.minX+length,y:rem.minY,width:rem.width-length,height:rem.height)
                       : CGRect(x:rem.minX,y:rem.minY+length,width:rem.width,height:rem.height-length)
        first = end+1
    }
    return out
}
