import SwiftUI

struct SecurityHit: Identifiable {
    let id: String
    let name: String
    let market: String
    let category: String
}

enum SecuritySearch {
    static let aliases: [String:[String]] = {
        guard let url=NativeResources.bundle.url(forResource:"security_aliases",withExtension:"json"),
              let data=try? Data(contentsOf:url),
              let values=try? JSONDecoder().decode([String:[String]].self,from:data) else { return [:] }
        return values
    }()
    static func market(_ symbol: String) -> String {
        switch currencyForSymbol(symbol) { case .usd: return "美股"; case .hkd: return "港股"; case .cny: return "A股" }
    }
    static let catalog: [SecurityHit] = {
        let mapped=(CatalogStock.us + CatalogStock.cn).map {
            SecurityHit(id:$0.id,name:$0.name,market:market($0.id),category:$0.group)
        }
        let extras=(TokenCatalog.hk + TokenCatalog.us + TokenCatalog.cn + aliases.keys.sorted()).map {
            SecurityHit(id:$0,name:aliases[$0]?.first ?? $0,market:market($0),category:"")
        }
        return (mapped + extras).uniqued(by:\.id).map {
            SecurityHit(id:$0.id,name:aliases[$0.id]?.first ?? $0.name,market:$0.market,category:$0.category)
        }
    }()
    private static let names=Dictionary(uniqueKeysWithValues:catalog.map {($0.id,$0.name)})
    static func displayName(_ symbol:String) -> String? {
        guard let name=names[symbol], !name.isEmpty, name != symbol else { return nil }
        return name
    }
    static func resolvedName(_ symbol:String,position:String,quote:String?) -> String {
        for candidate in [position,quote ?? ""] {
            let name=candidate.trimmingCharacters(in:.whitespacesAndNewlines)
            if !name.isEmpty && name != symbol { return name }
        }
        return displayName(symbol) ?? symbol
    }
    static func local(_ query: String) -> [SecurityHit] {
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let matches=catalog.filter {
            $0.id.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q) ||
                (aliases[$0.id] ?? []).contains { $0.localizedCaseInsensitiveContains(q) }
        }
        return Array((matches.filter {$0.id.caseInsensitiveCompare(q) == .orderedSame} +
            matches.filter {$0.id.caseInsensitiveCompare(q) != .orderedSame}).prefix(40))
    }
    static func parse(_ raw: String) -> [SecurityHit] {
        guard let first=raw.firstIndex(of:"\""), let last=raw.lastIndex(of:"\""), first < last else { return [] }
        let body=String(raw[raw.index(after:first)..<last])
        let decoded=(try? JSONDecoder().decode(String.self,from:Data(("\"" + body + "\"").utf8))) ?? body
        var result: [SecurityHit]=[]
        for entry in decoded.split(separator:"^") {
            let fields=entry.split(separator:"~",omittingEmptySubsequences:false).map(String.init)
            guard fields.count >= 5, !["ZS","QZ","NX","QH"].contains(fields[4].uppercased()) else { continue }
            let code=fields[1].uppercased(), kind=fields[4].uppercased()
            let symbol: String
            switch fields[0].lowercased() {
            case "us":
                if code.hasSuffix(".PS") || code.hasSuffix(".PK") { continue }
                symbol=code.replacingOccurrences(of:"\\.(OQ|N|AM|XQ)$",with:"",options:.regularExpression)
            case "hk": symbol=normalizeSymbol(code)
            case "sh","sz","bj": symbol=code
            default: continue
            }
            guard validSymbol(symbol), MarketService.code(symbol) != nil else { continue }
            result.append(SecurityHit(id:symbol,name:fields[2].isEmpty ? symbol : fields[2],
                                      market:market(symbol),category:kind.contains("ETF") ? "ETF" : ""))
        }
        return result.uniqued(by:\.id)
    }
    static func remote(_ query: String) async throws -> [SecurityHit] {
        var url=URLComponents(string:"https://smartbox.gtimg.cn/s3/")!
        url.queryItems=[URLQueryItem(name:"v",value:"2"),URLQueryItem(name:"q",value:query),URLQueryItem(name:"t",value:"all")]
        guard let address=url.url else { throw URLError(.badURL) }
        let data=try await MarketService.request(address.absoluteString)
        return parse(MarketService.gbText(data))
    }
}

struct WatchSearchPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.windowDismiss) private var dismiss
    @State private var query=""
    @State private var remote: [SecurityHit]=[]
    @State private var loading=false
    @State private var unavailable=false
    var results: [SecurityHit] {
        (SecuritySearch.local(query) + remote).uniqued(by:\.id)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("搜索加入自选").font(.title2.bold())
                Spacer()
                AndroidCloseButton { dismiss() }
            }
            TextField("搜索代码或名称，如 NVDA、腾讯、600519",text:$query)
                .textFieldStyle(.roundedBorder)
            if loading { ProgressView().controlSize(.small) }
            ScrollView {
                LazyVStack(spacing:8) {
                    if results.isEmpty && !query.isEmpty {
                        Text(unavailable ? "在线搜索暂不可用" : loading ? "正在搜索" : "暂无匹配标的")
                            .foregroundStyle(Ink.muted).padding(16)
                    }
                    ForEach(results) { hit in
                        HStack {
                            StockBadge(symbol:hit.id,size:38)
                            VStack(alignment:.leading,spacing:3) {
                                Text(hit.name).font(.system(size:15,weight:.semibold))
                                Text([hit.id,hit.market,hit.category].filter {!$0.isEmpty}.joined(separator:" · "))
                                    .font(.caption).foregroundStyle(Ink.muted)
                            }
                            Spacer()
                            Button {
                                store.toggleWatch(hit.id)
                                Task { await store.refresh() }
                            } label: {
                                Image(systemName:store.data.watchlist.contains(hit.id) ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.title3)
                            }.buttonStyle(.plain).help("加入或移除自选")
                        }.padding(10).surface(radius:12)
                    }
                }
            }
        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity)
        .task(id:query) {
            remote=[]; unavailable=false; loading=false
            let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !q.isEmpty else { return }
            do {
                try await Task.sleep(for:.milliseconds(350))
                loading=true
                let hits=try await SecuritySearch.remote(q)
                if !Task.isCancelled { remote=hits; loading=false }
            } catch {
                if !Task.isCancelled { unavailable=true; loading=false }
            }
        }
    }
}
