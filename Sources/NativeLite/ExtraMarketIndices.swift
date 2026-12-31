import Foundation

enum ExtraMarketIndices {
    static let parents=["sh000300":"sh000001","sh000688":"sh000001","sh000905":"sh000001","sz399006":"sz399001","hkHSTECH":"hkHSI"]
    static func parse(_ text:String,base:[MarketIndex],at date:Date) -> [MarketIndex] {
        let existing=Set(base.map(\.id))
        let byID=Dictionary(base.map { ($0.id,$0) },uniquingKeysWith:{a,_ in a})
        return text.split(separator:";").compactMap { line in
            let pair=line.split(separator:"=",maxSplits:1)
            guard pair.count==2 else { return nil }
            let raw=pair[0].trimmingCharacters(in:.whitespacesAndNewlines)
            let id=raw.hasPrefix("v_") ? String(raw.dropFirst(2)) : raw
            guard !existing.contains(id), let parent=parents[id], let market=byID[parent] else { return nil }
            let fields=pair[1].trimmingCharacters(in:CharacterSet(charactersIn:" \"\r\n")).components(separatedBy:"~")
            guard fields.count>32, !fields[1].isEmpty, let price=Decimal(string:fields[3]), price>0,
                  let change=Decimal(string:fields[32]) else { return nil }
            let location=id.hasPrefix("hk") ? "香港" : id.hasPrefix("sz") ? "深圳" : "上海"
            return MarketIndex(id:id,name:fields[1],region:"asia",value:NSDecimalNumber(decimal:price).stringValue,
                change:NSDecimalNumber(decimal:change).stringValue,status:market.status,location:location,fetchedAt:date)
        }
    }
    static func fetch(base:[MarketIndex]) async -> [MarketIndex]? {
        guard let data=try? await MarketService.request("https://qt.gtimg.cn/q=sh000300,sh000688,sh000905,sz399006,hkHSTECH") else { return nil }
        let rows=parse(MarketService.gbText(data),base:base,at:Date())
        return rows.isEmpty ? nil : rows
    }
}
