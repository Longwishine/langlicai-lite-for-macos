import SwiftUI

enum IndexPresentation {
    static let priority=["s_usINX","s_usIXIC","s_usDJI","gzN225","sh000001","sh000300","hkHSI","hkHSTECH","sz399001","sh000688","sh000905","sz399006","ukUKX","ftDAX30","gzFCHI","gzTWII","gzENSEX","gzKS11","gzS51","ftE3X","gzGSPTSE","gzFTSTI","ftFTSEMIB","gzAEX","gzIBEX","gzMXX","ftFBMKLCI","gzPSI20"]
    static func flag(_ id:String) -> String {
        let map=["s_usINX":"US","s_usIXIC":"US","s_usDJI":"US","sh000001":"CN","sh000300":"CN","sz399001":"CN","sh000688":"CN","sh000905":"CN","sz399006":"CN","hkHSI":"HK","hkHSTECH":"HK","gzTWII":"TW","gzN225":"JP","gzKS11":"KR","gzENSEX":"IN","gzFTSTI":"SG","gzPSI20":"SG","ftFBMKLCI":"MY","ukUKX":"GB","ftDAX30":"DE","gzFCHI":"FR","ftFTSEMIB":"IT","gzAEX":"NL","gzIBEX":"ES","ftE3X":"EU","gzGSPTSE":"CA","gzMXX":"MX","gzS51":"AU"]
        return map[id] ?? ""
    }
    static func location(_ id:String) -> String {
        if id.hasPrefix("sh") { return "上海" }
        if id.hasPrefix("sz") { return "深圳" }
        let names=["US":"美国","HK":"香港","TW":"台湾","JP":"东京","KR":"韩国","IN":"印度","SG":"新加坡","MY":"马来西亚","GB":"伦敦","DE":"德国","FR":"法国","IT":"意大利","NL":"荷兰","ES":"西班牙","EU":"欧洲","CA":"加拿大","MX":"墨西哥","AU":"澳洲"]
        return names[flag(id)] ?? ""
    }
    static func group(_ i:MarketIndex) -> String {
        if i.id.hasPrefix("s_us") { return "美国" }
        if ["CN","HK","TW"].contains(flag(i.id)) { return "中国" }
        if i.id=="gzS51" { return "澳洲" }
        return ["america":"美洲","asia":"亚洲","europe":"欧洲","other":"澳洲"][i.region] ?? "其他"
    }
    static let groups=["美国","中国","美洲","亚洲","欧洲","澳洲","其他"]
    static func value(_ raw:String) -> String {
        guard let n=Decimal(string:raw), n.isFinite else { return raw }
        let f=NumberFormatter(); f.locale=Locale(identifier:"en_US_POSIX")
        f.numberStyle = .decimal; f.usesGroupingSeparator=true; f.groupingSeparator=","; f.groupingSize=3
        f.minimumFractionDigits=2; f.maximumFractionDigits=2
        return f.string(from:NSDecimalNumber(decimal:n)) ?? raw
    }
    static func change(_ raw:String) -> String {
        guard let n=Double(raw), n.isFinite else { return "—" }
        return String(format:"%+.2f%%",n)
    }
    static func status(_ status:String, fetched:Date?, now:Date) -> String {
        guard let fetched, now.timeIntervalSince(fetched) >= 0, now.timeIntervalSince(fetched)<=120 else { return "缓存行情" }
        switch status.lowercased() {
        case "open": return "交易中"
        case "close","closed": return "已休市"
        case "break": return "午间休市"
        case "open-delayed","delayed","delay","stale": return "行情延迟"
        default: return "状态未知"
        }
    }
}

private actor IndexTrendCache {
    static let shared=IndexTrendCache()
    private var cache:[String:([TrendBar],Date)]=[:]
    private var tasks:[String:Task<[TrendBar],Never>]=[:]
    private var active=0
    private var waiting:[CheckedContinuation<Void,Never>]=[]
    private func acquire() async {
        if active<4 { active+=1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func release() {
        if waiting.isEmpty { active-=1 } else { waiting.removeFirst().resume() }
    }
    private func fetch(_ id:String) async -> [TrendBar] {
        await acquire()
        let result=await IndexSeries.fetch(id,period:"today")
        release()
        return result
    }
    func bars(_ id:String) async -> [TrendBar] {
        if let (bars,date)=cache[id], Date().timeIntervalSince(date)<120 { return bars }
        if let task=tasks[id] { return await task.value }
        let task=Task { await self.fetch(id) }
        tasks[id]=task
        let result=await task.value
        tasks[id]=nil; cache[id]=(result,Date())
        return result
    }
}

private struct IndexSparkline:View {
    let index:MarketIndex
    var revision:Date? = nil
    @State private var bars:[TrendBar]=[]
    var tint:Color {
        guard let n=Double(index.change) else { return Ink.muted }
        return n>0 ? Ink.up : n<0 ? Ink.down : Ink.muted
    }
    var body:some View {
        Canvas { context,size in
            let values=bars.map(\.close)
            let low=values.min() ?? 0, high=values.max() ?? 0
            var guide=Path()
            guide.move(to:CGPoint(x:0,y:size.height*0.78)); guide.addLine(to:CGPoint(x:size.width,y:size.height*0.78))
            context.stroke(guide,with:.color(Ink.muted.opacity(0.35)),style:StrokeStyle(lineWidth:0.7,dash:[3,3]))
            if values.count>1 && high>low {
                var line=Path(), end=CGPoint.zero
                for (i,v) in values.enumerated() {
                    end=CGPoint(x:CGFloat(i)/CGFloat(values.count-1)*size.width,
                        y:2+CGFloat((high-v)/(high-low))*max(1,size.height-4))
                    if i==0 { line.move(to:end) } else { line.addLine(to:end) }
                }
                var area=line
                area.addLine(to:CGPoint(x:size.width,y:size.height)); area.addLine(to:CGPoint(x:0,y:size.height)); area.closeSubpath()
                context.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.2),tint.opacity(0.01)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                context.stroke(line,with:.color(tint),lineWidth:1.5)
                context.fill(Path(ellipseIn:CGRect(x:end.x-2,y:end.y-2,width:4,height:4)),with:.color(tint))
            }
        }.frame(height:36)
            .task(id:index.id+"|"+String(revision?.timeIntervalSince1970 ?? 0)) {
                let result=await IndexTrendCache.shared.bars(index.id)
                if !Task.isCancelled { bars=result }
            }
            .accessibilityHidden(true)
    }
}

struct IndexFlag:View {
    let code:String
    var width:CGFloat=24
    var body:some View {
        Canvas { context,size in
            var c=context
            c.scaleBy(x:size.width/24,y:size.height/16)
            func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:Color) {
                c.fill(Path(CGRect(x:x,y:y,width:w,height:h)),with:.color(color))
            }
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Color) {
                c.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(color))
            }
            let red=Color(red:0.86,green:0.17,blue:0.12), blue=Color(red:0.12,green:0.25,blue:0.61)
            switch code {
            case "CN","HK":
                rect(0,0,24,16,red)
                if code=="CN" {
                    circle(5.3,4.8,2.5,.yellow)
                    for (x,y) in [(9.0,2.8),(11,5),(10.5,8),(8.5,9)] { circle(x,y,0.7,.yellow) }
                } else {
                    for i in 0..<5 {
                        let a=Double(i)*Double.pi*2/5-Double.pi/2
                        circle(12+CGFloat(cos(a))*2.9,8+CGFloat(sin(a))*2.9,1.5,.white)
                    }
                    circle(12,8,1,red)
                }
            case "TW":
                rect(0,0,24,16,red); rect(0,0,12,8,blue); circle(6,4,2,.white)
            case "US":
                rect(0,0,24,16,.white)
                for i in 0..<7 { rect(0,CGFloat(i)*32/13,24,16/13,red) }
                rect(0,0,10.5,16*7/13,blue)
                for x in 0..<4 { for y in 0..<3 { circle(1.4+CGFloat(x)*2.5,1.4+CGFloat(y)*2.7,0.55,.white) } }
            case "JP": rect(0,0,24,16,.white); circle(12,8,4,red)
            case "KR":
                rect(0,0,24,16,.white); circle(12,8,4,blue)
                var half=Path(); half.move(to:CGPoint(x:8,y:8))
                half.addArc(center:CGPoint(x:12,y:8),radius:4,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
                half.closeSubpath(); c.fill(half,with:.color(red))
                for (x,y) in [(4.0,3.0),(18,3),(4,12),(18,12)] { rect(x,y,2,0.8,.black) }
            case "IN":
                rect(0,0,24,16,Color(red:0.8,green:0.44,blue:0.14)); rect(0,16/3,24,16/3,.white)
                rect(0,32/3,24,16/3,.green); circle(12,8,1.8,blue)
            case "SG":
                rect(0,0,24,8,red); rect(0,8,24,8,.white); circle(5.5,4,2.5,.white); circle(7,4,2.2,red)
            case "MY":
                rect(0,0,24,16,.white)
                for i in 0..<7 { rect(0,CGFloat(i)*16/7,24,8/7,red) }
                rect(0,0,12,9,blue); circle(5,4.5,2.5,.yellow); circle(6,4.5,2.2,blue)
            case "GB":
                rect(0,0,24,16,blue)
                for flip in [false,true] {
                    var p=Path(); p.move(to:CGPoint(x:0,y:flip ? 16 : 0)); p.addLine(to:CGPoint(x:24,y:flip ? 0 : 16))
                    c.stroke(p,with:.color(.white),lineWidth:3.8); c.stroke(p,with:.color(red),lineWidth:1.5)
                }
                rect(9,0,6,16,.white); rect(0,5,24,6,.white)
                rect(10.4,0,3.2,16,red); rect(0,6.4,24,3.2,red)
            case "DE":
                rect(0,0,24,16,.black); rect(0,16/3,24,16/3,red); rect(0,32/3,24,16/3,.yellow)
            case "FR","IT","MX":
                let first=code=="FR" ? blue : Color.green
                rect(0,0,8,16,first); rect(8,0,8,16,.white); rect(16,0,8,16,red)
                if code=="MX" { circle(12,8,1.6,.brown) }
            case "NL":
                rect(0,0,24,16,red); rect(0,16/3,24,16/3,.white); rect(0,32/3,24,16/3,blue)
            case "ES":
                rect(0,0,24,16,red); rect(0,4,24,8,.yellow)
            case "EU":
                rect(0,0,24,16,blue)
                for i in 0..<12 {
                    let a=Double(i)*Double.pi/6
                    circle(12+CGFloat(cos(a))*5,8+CGFloat(sin(a))*5,0.7,.yellow)
                }
            case "CA":
                rect(0,0,24,16,red); rect(6,0,12,16,.white); circle(12,8,2.5,red)
            case "AU":
                rect(0,0,24,16,blue); rect(4,0,2,8,.white); rect(0,3,11,2,.white)
                rect(4.5,0,1,8,red); rect(0,3.5,11,1,red)
                for (x,y) in [(18.0,4.0),(20,8),(17,12),(6,12)] { circle(x,y,0.9,.white) }
            default: rect(0,0,24,16,.gray)
            }
        }.frame(width:width,height:width*2/3).clipShape(RoundedRectangle(cornerRadius:2))
            .accessibilityHidden(true)
    }
}

struct MarketIndexPanel:View {
    let items:[MarketIndex]
    let grouped:Bool
    let wide:Bool
    let fetched:Date?
    var byPerformance=false
    let open:(MarketIndex)->Void
    @Environment(\.colorScheme) private var scheme
    @AppStorage("indexCompact") private var compact=true
    @AppStorage("favoriteIndices") private var favorites=""
    private var saved:Set<String> { WeatherPreferences.excluded(favorites) }
    private func toggle(_ id:String) {
        var ids=saved
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        favorites=ids.sorted().joined(separator:"|")
    }
    private var ordered:[MarketIndex] {
        items.sorted { a,b in
            if byPerformance {
                let x=Double(a.change) ?? -.infinity, y=Double(b.change) ?? -.infinity
                return x == y ? a.name < b.name : x > y
            }
            if saved.contains(a.id) != saved.contains(b.id) { return saved.contains(a.id) }
            let x=IndexPresentation.priority.firstIndex(of:a.id) ?? Int.max
            let y=IndexPresentation.priority.firstIndex(of:b.id) ?? Int.max
            return x==y ? a.name<b.name : x<y
        }
    }
    private var sections:[(String,[MarketIndex])] {
        if !grouped { return [("",ordered)] }
        return IndexPresentation.groups.compactMap { group in
            let rows=ordered.filter { IndexPresentation.group($0)==group }
            return rows.isEmpty ? nil : (group,rows)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:7) {
                Image(systemName:"chart.line.uptrend.xyaxis").font(.system(size:15,weight:.bold))
                    .foregroundStyle(Ink.background).frame(width:22,height:22)
                    .background(Ink.text,in:RoundedRectangle(cornerRadius:7))
                watchlistTitle("MarketIndex Watchlist").font(.system(size:15,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
                if !items.isEmpty {
                    ViewModeToggle(compact:$compact)
                    CopyImageButton { MarketIndicesArtwork(items:ordered,dark:scheme == .dark) }
                }
            }
            if items.isEmpty { Text("暂无指数数据").foregroundStyle(Ink.muted).padding(12) }
            ForEach(sections,id:\.0) { title,rows in
                section(title,rows:rows)
            }
            if let fetched {
                Text("腾讯指数 · "+fetched.formatted(date:.abbreviated,time:.shortened)+" · 部分海外指数走势来自 Yahoo Finance")
                    .font(.system(size:10)).foregroundStyle(Ink.muted)
            }
        }.foregroundStyle(Ink.text).padding(16).frame(maxWidth:.infinity,alignment:.leading).surface()
    }
    private func section(_ title:String,rows:[MarketIndex]) -> some View {
        VStack(alignment:.leading,spacing:0) {
            if !title.isEmpty {
                HStack {
                    Text(title).font(.system(size:14,weight:.bold)); Spacer()
                    Text("\(rows.count) 个指数").font(.system(size:11)).foregroundStyle(Ink.muted)
                        .padding(.horizontal,7).padding(.vertical,3).background(Ink.pill,in:RoundedRectangle(cornerRadius:7))
                }.padding(.horizontal,14).padding(.top,11).padding(.bottom,5)
            }
            if compact {
                if wide {
                    HStack(spacing:0) { header; header }
                } else { header }
                Divider()
                if wide {
                    ForEach(Array(stride(from:0,to:rows.count,by:2)),id:\.self) { n in
                        HStack(spacing:0) {
                            row(rows[n])
                            if n+1<rows.count { Divider().frame(height:42); row(rows[n+1]) }
                            else { Color.clear.frame(maxWidth:.infinity) }
                        }
                        if n+2<rows.count { Divider().padding(.horizontal,14) }
                    }
                } else {
                    ForEach(rows) { i in
                        row(i)
                        if i.id != rows.last?.id { Divider().padding(.leading,52).padding(.trailing,14) }
                    }
                }
            } else {
                if wide {
                    LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible(),spacing:10)],spacing:10) {
                        ForEach(rows) { card($0) }
                    }.padding(10)
                } else {
                    VStack(spacing:10) { ForEach(rows) { card($0) } }.padding(10)
                }
            }
        }.background(Ink.cardLow,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:1))
    }
    private var header:some View {
        HStack(spacing:4) {
            Text("指数名称").frame(maxWidth:.infinity,alignment:.leading)
            Text("分时走势").frame(width:wide ? 48 : 56)
            Text("点位 / 涨跌").frame(width:57,alignment:.trailing)
            Color.clear.frame(width:24,height:1)
        }.font(.system(size:10)).foregroundStyle(Ink.muted).padding(.horizontal,12).padding(.vertical,8)
            .frame(maxWidth:.infinity)
    }
    private func tint(_ i:MarketIndex) -> Color {
        guard let n=Double(i.change) else { return Ink.muted }
        return n>0 ? Ink.up : n<0 ? Ink.down : Ink.muted
    }
    private func star(_ i:MarketIndex) -> some View {
        Button { toggle(i.id) } label: {
            Image(systemName:saved.contains(i.id) ? "star.fill" : "star")
                .foregroundStyle(saved.contains(i.id) ? Color.orange : Ink.muted)
                .frame(width:24,height:38)
        }.buttonStyle(.plain).help(saved.contains(i.id) ? "取消置顶" : "置顶指数")
    }
    private func identity(_ i:MarketIndex) -> some View {
        HStack(spacing:8) {
            IndexFlag(code:IndexPresentation.flag(i.id))
            VStack(alignment:.leading,spacing:3) {
                Text(i.name).font(.system(size:14,weight:.semibold)).lineLimit(1)
                Text((i.location?.isEmpty == false ? i.location! : IndexPresentation.location(i.id))+" · "+IndexPresentation.status(i.status,fetched:i.fetchedAt ?? fetched,now:Date()))
                    .font(.system(size:10)).foregroundStyle(Ink.muted).lineLimit(1)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func row(_ i:MarketIndex) -> some View {
        HStack(spacing:4) {
            HStack(spacing:4) {
                identity(i)
                IndexSparkline(index:i,revision:fetched).frame(width:wide ? 48 : 56)
                VStack(alignment:.trailing,spacing:3) {
                    Text(IndexPresentation.value(i.value)).font(.system(size:14,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                    Text(IndexPresentation.change(i.change)).font(.system(size:10,weight:.semibold))
                        .foregroundStyle(tint(i)).padding(.horizontal,5).padding(.vertical,2)
                        .background(tint(i).opacity(0.12),in:RoundedRectangle(cornerRadius:6))
                }.frame(width:57,alignment:.trailing)
            }.contentShape(Rectangle()).onTapGesture { open(i) }
            star(i)
        }.padding(.leading,12).padding(.trailing,3).padding(.vertical,8).frame(maxWidth:.infinity,minHeight:62)
    }
    private func card(_ i:MarketIndex) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack { identity(i); star(i) }
            HStack(alignment:.bottom) {
                VStack(alignment:.leading,spacing:4) {
                    Text("最新点位").font(.caption).foregroundStyle(Ink.muted)
                    Text(IndexPresentation.value(i.value)).font(.system(size:21,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:4) {
                    Text("涨跌幅").font(.caption).foregroundStyle(Ink.muted)
                    Text(IndexPresentation.change(i.change)).font(.system(size:16,weight:.bold)).foregroundStyle(tint(i))
                }
            }
            Text("分时走势").font(.caption).foregroundStyle(Ink.muted)
            IndexSparkline(index:i,revision:fetched).frame(height:52)
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(Ink.cardLow,in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(Ink.stroke,lineWidth:1))
            .contentShape(Rectangle()).onTapGesture { open(i) }
    }
}

private struct MarketIndicesArtwork:View {
    let items:[MarketIndex]
    let dark:Bool
    private var fg:Color { dark ? Color(white:0.95) : Color(white:0.12) }
    private var muted:Color { fg.opacity(0.57) }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"waveform.path").font(.system(size:24,weight:.bold))
                Text("浪理财").font(.system(size:21,weight:.bold))
                Spacer()
                Text(stamp).font(.system(size:12)).foregroundStyle(muted)
            }
            Rectangle().fill(fg.opacity(0.15)).frame(height:1)
                watchlistTitle("MarketIndex Watchlist").font(.system(size:25,weight:.bold))
            Text("全球市场指数 · \(items.count) 个").font(.system(size:14)).foregroundStyle(muted)
            WorldMap(indices:items).frame(height:190)
            let up=items.filter {(Double($0.change) ?? 0)>0}.count
            let down=items.filter {(Double($0.change) ?? 0)<0}.count
            HStack {
                Text("上涨 \(up)").foregroundStyle(Ink.up)
                Spacer()
                Text("下跌 \(down)").foregroundStyle(Ink.down)
            }.font(.system(size:13,weight:.bold))
            Grid(alignment:.leading,horizontalSpacing:8,verticalSpacing:8) {
                ForEach(Array(stride(from:0,to:items.count,by:3)),id:\.self) { start in
                    GridRow {
                        ForEach(0..<3) { offset in
                            if start+offset < items.count {
                                let item=items[start+offset]
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:5) {
                            IndexFlag(code:IndexPresentation.flag(item.id))
                            Text(item.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                        }
                        Text(IndexPresentation.value(item.value)).font(.system(size:18,weight:.bold)).lineLimit(1).minimumScaleFactor(0.65)
                        Text(IndexPresentation.change(item.change)).font(.system(size:14,weight:.bold))
                            .foregroundStyle((Double(item.change) ?? 0)>=0 ? Ink.up : Ink.down)
                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                        .background(fg.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                            } else {
                                Color.clear.frame(maxWidth:.infinity)
                            }
                        }
                    }
                }
            }
            Rectangle().fill(fg.opacity(0.15)).frame(height:1)
            Text("浪理财 · 行情数据仅供参考").font(.system(size:12)).foregroundStyle(muted)
        }.padding(24).frame(width:600,alignment:.leading).foregroundStyle(fg)
            .background(dark ? Color(white:0.055) : Color(red:0.96,green:0.97,blue:0.99))
    }
    private var stamp:String {
        let f=DateFormatter(); f.timeZone=TimeZone(identifier:"Asia/Shanghai"); f.dateFormat="yyyy/MM/dd HH:mm"
        return f.string(from:Date())
    }
}
