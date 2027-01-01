import Foundation
import CoreFoundation

struct MarketIndex: Identifiable, Codable {
    var id: String
    var name: String
    var region: String
    var value: String
    var change: String
    var status: String
    var location:String? = nil
    var fetchedAt:Date? = nil
}
struct NewsItem: Identifiable, Codable {
    var id: String
    var title: String
    var source: String
    var url: URL
    var date: Date
    var symbol: String?
}
enum MarketService {
    static func code(_ symbol: String) -> String? {
        if symbol.range(of: "^HK[0-9]{5}$", options: .regularExpression) != nil { return "hk" + symbol.dropFirst(2) }
        if symbol.range(of: "^[0-9]{6}$", options: .regularExpression) != nil {
            return (symbol.hasPrefix("920") ? "bj" : ["5","6","9"].contains(String(symbol.prefix(1))) ? "sh" : "sz") + symbol
        }
        if validSymbol(symbol), symbol.first?.isLetter == true { return "us" + symbol }
        return nil
    }
    static func request(_ address: String, referer: String? = nil, headers: [String:String] = [:],
                        timeout:TimeInterval = 18) async throws -> Data {
        guard let url = URL(string: address), url.scheme == "https" else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        for (key,value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count <= 2_097_152 else { throw URLError(.badServerResponse) }
        return data
    }
    static func gbText(_ data: Data) -> String {
        let encoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: encoding)) ?? ""
    }
    static func parseQuotes(_ text: String, requested: [String:String], now: Date = Date()) -> [String:Quote] {
        var result: [String:Quote] = [:]
        // Formatters stay local to this batch and are never shared by quote tasks.
        var formatters:[Currency:DateFormatter]=[:]
        func formatter(_ currency:Currency) -> DateFormatter {
            if let existing=formatters[currency] { return existing }
            let f=DateFormatter()
            f.locale=Locale(identifier:"en_US_POSIX")
            f.timeZone=TimeZone(identifier:currency == .usd ? "America/New_York" : currency == .hkd ? "Asia/Hong_Kong" : "Asia/Shanghai")
            f.dateFormat=currency == .usd ? "yyyy-MM-dd HH:mm:ss" : currency == .hkd ? "yyyy/MM/dd HH:mm:ss" : "yyyyMMddHHmmss"
            formatters[currency]=f
            return f
        }
        for line in text.split(separator: ";") {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard parts.count >= 2 else { continue }
            let rawCode = String(parts[0]).trimmingCharacters(in: CharacterSet(charactersIn: " =\n\r")).replacingOccurrences(of: "v_", with: "", options: .anchored)
            guard let symbol = requested[rawCode] else { continue }
            let f = parts[1].components(separatedBy: "~")
            guard f.count > 32 else { continue }
            var actual = f[2].uppercased()
            if rawCode.hasPrefix("us") { actual = actual.replacingOccurrences(of: "\\.(OQ|N|AM)$", with: "", options: .regularExpression) }
            if rawCode.hasPrefix("hk") { actual = normalizeSymbol(actual) }
            guard actual == symbol, let price = Decimal(string: f[3]), price > 0 else { continue }
            if symbol == "ANT", (Decimal(string: f[6]) ?? 0) <= 0 { continue }
            let c = currencyForSymbol(symbol)
            guard let stamp = formatter(c).date(from:f[30]), stamp <= now.addingTimeInterval(120) else { continue }
            let prev = Decimal(string: f[4]).flatMap { $0 > 0 ? $0 : nil }
            result[symbol] = Quote(symbol: symbol, name: f[1], price: price, previousClose: prev, sourceTime: stamp, fetchedAt: now, capitalization: f.count > 45 ? Double(f[45]).map { $0 * 1e8 } : nil,
                fiveDay: (c == .usd ? 55 : c == .cny ? 63 : -1).flatMapIndex(f),
                tenDay: (c == .usd ? 59 : c == .cny ? 69 : -1).flatMapIndex(f),
                year: (c == .usd ? 54 : c == .cny ? 62 : -1).flatMapIndex(f), vendor:f[2],
                turnover:37.flatMapIndex(f).flatMap {$0>0 ? $0*(c == .cny ? 10000 : 1) : nil},
                fiveMinute:c == .cny ? 80.flatMapIndex(f) : nil)
        }
        return result
    }
    static func quotes(_ symbols: [String]) async throws -> [String:Quote] {
        let pairs = symbols.uniqued().compactMap { s in code(s).map { ($0,s) } }
        guard !pairs.isEmpty else { return [:] }
        let batches = stride(from:0,to:pairs.count,by:60).map { Array(pairs[$0..<min($0+60,pairs.count)]) }
        var found: [String:Quote] = [:], failures=0
        await withTaskGroup(of:([String:Quote]?,Int).self) { group in
            var next=0
            func start(_ index: Int) {
                let batch=batches[index]
                group.addTask {
                    guard let data=try? await request("https://qt.gtimg.cn/q=" + batch.map(\.0).joined(separator:",")) else { return (nil,index) }
                    return (parseQuotes(gbText(data),requested:Dictionary(uniqueKeysWithValues:batch)),index)
                }
            }
            while next<min(4,batches.count) { start(next); next += 1 }
            for await (result,_) in group {
                if let result { found.merge(result) { old,new in new.sourceTime >= old.sourceTime ? new : old } }
                else { failures += 1 }
                if next<batches.count && !Task.isCancelled { start(next); next += 1 }
            }
        }
        if found.isEmpty && failures>0 { throw URLError(.cannotLoadFromNetwork) }
        return found
    }
    static func historyCode(_ symbol:String,quoteHint:Quote?=nil) async -> String? {
        guard let basic=code(symbol) else { return nil }
        guard currencyForSymbol(symbol) == .usd else { return basic }
        func verified(_ quote:Quote?) -> String? {
            guard let quote, quote.symbol==symbol, let vendor=quote.vendor,
                  ["\(symbol).OQ","\(symbol).N","\(symbol).AM"].contains(vendor) else { return nil }
            return "us"+vendor
        }
        if let code=verified(quoteHint) { return code }
        return verified((try? await quotes([symbol]))?[symbol])
    }
    static func fx() async throws -> FX {
        let raw = gbText(try await request("https://qt.gtimg.cn/q=whUSDCNY,whUSDHKD"))
        var values: [String:(Decimal,Date)] = [:]
        let fmt = DateFormatter(); fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.timeZone = TimeZone(identifier:"Asia/Shanghai"); fmt.dateFormat = "yyyyMMddHHmmss"
        for line in raw.split(separator:";") {
            let f = line.components(separatedBy:"\"").dropFirst().first?.components(separatedBy:"~") ?? []
            if f.count > 5, let n = Decimal(string:f[3]), n > 0, let date = fmt.date(from:f[5]), date <= Date().addingTimeInterval(120) { values[f[2]] = (n,date) }
        }
        guard let c = values["USDCNY"], let h = values["USDHKD"] else { throw URLError(.cannotParseResponse) }
        return FX(cny:c.0,hkd:h.0,sourceTime:min(c.1,h.1))
    }
    static func indices() async throws -> [MarketIndex] {
        let data = try await request("https://proxy.finance.qq.com/ifzqgtimg/appstock/app/rank/indexRankDetail2", referer:"https://finance.qq.com/")
        guard let root = try JSONSerialization.jsonObject(with:data) as? [String:Any], let groups = root["data"] as? [String:Any] else { throw URLError(.cannotParseResponse) }
        var result: [MarketIndex] = []
        for region in ["america","europe","asia","other","common"] {
            for row in groups[region] as? [[String:Any]] ?? [] {
                guard let code = row["qtcode"] as? String, let name = row["name"] as? String, code != "ftXIN9" else { continue }
                result.append(MarketIndex(id:code,name:name,region:region,value:String(describing:row["zxj"] ?? "—"),change:String(describing:row["zdf"] ?? "—"),status:row["state"] as? String ?? "",location:row["location"] as? String))
            }
        }
        guard !result.isEmpty else { throw URLError(.cannotParseResponse) }
        return result.uniqued(by: \.id)
    }
    static func news(symbols: [String]) async throws -> [NewsItem] {
        var items: [NewsItem] = []
        if let data = try? await request("https://api-one-wscn.awtmt.com/apiv1/content/lives?channel=us-stock-channel&limit=100", referer:"https://wallstreetcn.com/live/us-stock"),
           let root = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let body = root["data"] as? [String:Any] {
            for row in body["items"] as? [[String:Any]] ?? [] {
                guard let id = row["id"], let title = (row["title"] as? String).flatMap({ $0.isEmpty || $0 == "null" ? nil : $0 }) ?? (row["content_text"] as? String),
                      let url = URL(string:row["uri"] as? String ?? ""), url.scheme == "https",
                      let seconds = row["display_time"] as? Double else { continue }
                let date = Date(timeIntervalSince1970:seconds)
                if date > Date().addingTimeInterval(300) || seconds < 946684800 { continue }
                items.append(NewsItem(id:"wscn:\(id)",title:cleanHTML(title),source:"华尔街见闻",url:url,date:date,symbol:nil))
            }
        }
        let stockItems=await withTaskGroup(of:[NewsItem].self,returning:[NewsItem].self) { group in
            let list=Array(symbols.uniqued().prefix(8))
            var next=0, result:[NewsItem]=[]
            func start(_ i:Int) { let symbol=list[i]; group.addTask { await stockNews(symbol) } }
            while next<min(4,list.count) { start(next); next += 1 }
            for await rows in group {
                result += rows
                if next<list.count && !Task.isCancelled { start(next); next += 1 }
            }
            return result
        }
        items += stockItems
        guard !items.isEmpty else { throw URLError(.cannotLoadFromNetwork) }
        return items.uniqued(by: \.id).sorted { $0.date > $1.date }
    }
    static func stockNews(_ symbol:String) async -> [NewsItem] {
        guard let code=code(symbol),
              let data=try? await request("https://proxy.finance.qq.com/ifzqgtimg/appstock/news/info/search?symbol=\(code)&page=1&n=6&type=3",referer:"https://gu.qq.com/"),
              let root=try? JSONSerialization.jsonObject(with:data) as? [String:Any], let body=root["data"] as? [String:Any] else { return [] }
        let fmt=DateFormatter(); fmt.locale=Locale(identifier:"en_US_POSIX"); fmt.timeZone=TimeZone(identifier:"Asia/Shanghai"); fmt.dateFormat="yyyy-MM-dd HH:mm:ss"
        return (body["data"] as? [[String:Any]] ?? []).compactMap { row in
            guard let title=row["title"] as? String, let url=DomesticNews.https(row["url"] as? String ?? ""),
                  let date=fmt.date(from:row["time"] as? String ?? ""), date<=Date().addingTimeInterval(300) else { return nil }
            let source=row["source"] as? String ?? "腾讯自选股"
            return NewsItem(id:"qq:" + String(describing:row["id"] ?? url.absoluteString),title:cleanHTML(title),
                source:source=="腾讯自选股" ? source : "自选股 · "+source,url:url,date:date,symbol:symbol)
        }
    }
    static func cleanHTML(_ s: String) -> String {
        s.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
            .replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&amp;",with:"&")
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
extension Array where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}
extension Array {
    func uniqued<Key:Hashable>(by key: (Element) -> Key) -> [Element] { var seen = Set<Key>(); return filter { seen.insert(key($0)).inserted } }
}

private extension Int {
    func flatMapIndex(_ fields: [String]) -> Double? { guard self >= 0, self < fields.count, let n = Double(fields[self]), n.isFinite else { return nil }; return n }
}
