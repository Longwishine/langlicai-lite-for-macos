import SwiftUI

/// The same holdings must contribute to both ends of a return calculation.
enum PortfolioCoverage {
    /// The cost reference is known for the whole ledger even when a historical
    /// candle covers only some positions. Keep it visible on candle charts.
    static func chartCost(_ cost:Double?,candle:Bool,partial:Bool) -> Double? {
        partial && !candle ? nil : cost
    }
    static func candleSource(_ bars:[TrendBar]) -> String {
        var yahoo=false, other=false
        for bar in bars {
            let sources=bar.valuationInputs?.compactMap(\.source) ?? [bar.source].compactMap {$0}
            for source in sources where !source.contains("部分估值") {
                if source.contains("Yahoo") { yahoo=true } else { other=true }
            }
            if yahoo && other { return "腾讯 / Yahoo K 线加权" }
        }
        return yahoo ? "Yahoo K 线加权" : "腾讯 K 线加权"
    }
    static func indices(_ bar:TrendBar,expected:Int) -> Set<Int> {
        bar.valuationInputs.map { Set($0.map(\.positionIndex)) } ?? Set(0..<max(0,expected))
    }
    static func same(_ a:TrendBar,_ b:TrendBar,expected:Int) -> Bool {
        switch (a.valuationInputs,b.valuationInputs) {
        case (nil,nil): return true
        case (let inputs?,nil),(nil,let inputs?):
            return inputs.count==expected && Set(inputs.map(\.positionIndex))==Set(0..<max(0,expected))
        case (let left?,let right?):
            guard left.count==right.count else { return false }
            // Weighted history emits inputs in position order.
            if zip(left,right).allSatisfy({$0.0.positionIndex==$0.1.positionIndex}) { return true }
            return Set(left.map(\.positionIndex))==Set(right.map(\.positionIndex))
        }
    }
    static func latestSegment(_ bars:[TrendBar],expected:Int) -> ArraySlice<TrendBar> {
        guard let last=bars.last else { return bars[...] }
        var start=bars.count-1
        while start>0 && same(bars[start-1],last,expected:expected) { start-=1 }
        return bars[start...]
    }
}

struct PortfolioCoveragePanel:View {
    let bars:[TrendBar]
    let positions:[Position]
    let quotes:[String:Quote]
    let close:()->Void
    private var latest:TrendBar? { bars.last }
    private var covered:Set<Int> {
        latest.map {PortfolioCoverage.indices($0,expected:positions.count)} ?? []
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text("历史行情覆盖").font(.system(size:20,weight:.bold))
            Text("最新数据覆盖 \(covered.count)/\(positions.count) 个持仓。缺失标的未计入曲线，继承价格保留原始时间。")
                .font(.system(size:13)).foregroundStyle(Ink.muted)
            if let start=PortfolioCoverage.latestSegment(bars,expected:positions.count).first?.date,
               PortfolioCoverage.latestSegment(bars,expected:positions.count).count<bars.count {
                Text("同范围变化起点 · "+start.formatted(date:.abbreviated,time:.shortened))
                    .font(.system(size:12)).foregroundStyle(Ink.muted)
            }
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(positions.indices,id:\.self) { index in
                        let p=positions[index]
                        let input=latest?.valuationInputs?.first {$0.positionIndex==index}
                        HStack(spacing:10) {
                            StockBadge(symbol:p.symbol,size:32)
                            VStack(alignment:.leading,spacing:3) {
                                Text(SecuritySearch.resolvedName(p.symbol,position:p.name,quote:quotes[p.symbol]?.name))
                                    .font(.system(size:13,weight:.semibold)).lineLimit(1)
                                Text(p.symbol).font(.system(size:11)).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            VStack(alignment:.trailing,spacing:3) {
                                Text(!covered.contains(index) ? "缺少历史" : input?.backfilled == true ? "首期回填" :
                                     input?.carried == true ? "继承价格" : "已覆盖")
                                    .font(.system(size:12,weight:.medium))
                                if let input {
                                    Text(input.observedAt.formatted(date:.abbreviated,time:.shortened))
                                        .font(.system(size:10)).foregroundStyle(Ink.muted)
                                }
                            }
                        }.padding(.vertical,8)
                        Divider()
                    }
                }
            }
            AndroidActionButton(title:"关闭",action:close)
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
