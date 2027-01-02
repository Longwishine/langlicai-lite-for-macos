import Foundation

/// The Android CloudPrefsBackup v1 JSON format.
struct AndroidCloudPreferences: Codable {
    struct Watch: Codable {
        var symbol:String
        var name:String
        var currency:String
        var addedPrice:String?
        var addedAt:Int64
        var addedPriceSource:String?
        private enum CodingKeys:String,CodingKey {
            case symbol,name,currency,addedPrice,addedAt,addedPriceSource
        }
        init(symbol:String,name:String,currency:String,addedPrice:String?,addedAt:Int64,addedPriceSource:String?) {
            self.symbol=symbol; self.name=name; self.currency=currency
            self.addedPrice=addedPrice; self.addedAt=addedAt; self.addedPriceSource=addedPriceSource
        }
        init(from decoder:Decoder) throws {
            let c=try decoder.container(keyedBy:CodingKeys.self)
            symbol=normalizeSymbol(try c.decode(String.self,forKey:.symbol))
            let rawName=try c.decodeIfPresent(String.self,forKey:.name)?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            name=rawName.isEmpty ? symbol : rawName
            let rawCurrency=try c.decodeIfPresent(String.self,forKey:.currency)?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
            currency=rawCurrency.isEmpty ? currencyForSymbol(symbol).rawValue : rawCurrency
            addedAt=try c.decodeIfPresent(Int64.self,forKey:.addedAt) ?? 0
            if let raw=try? c.decodeIfPresent(String.self,forKey:.addedPrice) {
                let trimmed=raw.trimmingCharacters(in:.whitespacesAndNewlines)
                addedPrice=trimmed.isEmpty ? nil : trimmed
            } else if c.contains(.addedPrice), !((try? c.decodeNil(forKey:.addedPrice)) ?? false) {
                // Android normally writes a decimal string. Older numeric JSON
                // values can be decoded without passing through a binary float.
                let value=try c.decode(Decimal.self,forKey:.addedPrice)
                addedPrice=decimalText(value)
            } else { addedPrice=nil }
            let source=try c.decodeIfPresent(String.self,forKey:.addedPriceSource)?.trimmingCharacters(in:.whitespacesAndNewlines)
            addedPriceSource=source.flatMap {$0.isEmpty ? nil : $0}
        }
    }
    var version:Int
    var updatedAt:Int64
    var watchlist:[Watch]
    var newsKeywordsCustom:[String]
    var newsKeywordsHidden:[String]
    var newsBlockedWords:[String]
    var newsBlockedMedia:[String]

    private enum CodingKeys:String,CodingKey {
        case version,updatedAt,watchlist,newsKeywordsCustom,newsKeywordsHidden,newsBlockedWords,newsBlockedMedia
    }
    init(version:Int,updatedAt:Int64,watchlist:[Watch],newsKeywordsCustom:[String],newsKeywordsHidden:[String],
         newsBlockedWords:[String],newsBlockedMedia:[String]) {
        self.version=version; self.updatedAt=updatedAt; self.watchlist=watchlist
        self.newsKeywordsCustom=newsKeywordsCustom; self.newsKeywordsHidden=newsKeywordsHidden
        self.newsBlockedWords=newsBlockedWords; self.newsBlockedMedia=newsBlockedMedia
    }
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        version=try c.decode(Int.self,forKey:.version)
        updatedAt=try c.decodeIfPresent(Int64.self,forKey:.updatedAt) ?? 0
        // An absent list must never be interpreted as an instruction to clear it.
        let decoded=try c.decode([Watch].self,forKey:.watchlist)
        guard decoded.count<=10000 else { throw LedgerError.format }
        var seen=Set<String>()
        watchlist=decoded.filter { seen.insert($0.symbol).inserted }
        func rules(_ key:CodingKeys) throws -> [String] {
            let values=try c.decodeIfPresent([String].self,forKey:key) ?? []
            guard values.count<=10000 else { throw LedgerError.format }
            var seen=Set<String>()
            return values.compactMap {
                let value=$0.trimmingCharacters(in:.whitespacesAndNewlines)
                return !value.isEmpty && seen.insert(value).inserted ? value : nil
            }
        }
        newsKeywordsCustom=try rules(.newsKeywordsCustom)
        newsKeywordsHidden=try rules(.newsKeywordsHidden)
        newsBlockedWords=try rules(.newsBlockedWords)
        newsBlockedMedia=try rules(.newsBlockedMedia)
        // Validate every input row, including duplicates, before accepting it.
        guard decoded.allSatisfy({ Self.validWatch($0) }) else { throw LedgerError.format }
    }

    static func capture(_ portfolio:SavedPortfolio, news:NewsPreferences, now:Date=Date()) -> Self {
        let watches=portfolio.watchlist.map { symbol in
            let record=portfolio.watchRecords?[symbol]
            return Watch(symbol:symbol,name:record?.name ?? symbol,currency:currencyForSymbol(symbol).rawValue,
                addedPrice:record?.addedPrice.map { decimalText($0) },
                addedAt:Int64((record?.addedAt ?? now).timeIntervalSince1970 * 1000),
                addedPriceSource:record?.priceSource)
        }
        return Self(version:1,updatedAt:Int64(now.timeIntervalSince1970*1000),watchlist:watches,
            newsKeywordsCustom:news.custom.sorted(),newsKeywordsHidden:news.suppressed.sorted(),
            newsBlockedWords:news.blockedWords.sorted(),newsBlockedMedia:news.blockedMedia.sorted())
    }
    static func decode(_ bytes:Data) throws -> Self {
        guard !bytes.isEmpty, bytes.count<=2*1024*1024,
              let prefs=try? JSONDecoder().decode(Self.self,from:bytes) else { throw LedgerError.format }
        try prefs.validate()
        return prefs
    }
    func validate() throws {
        let symbols=watchlist.map { normalizeSymbol($0.symbol) }
        let rules=[newsKeywordsCustom,newsKeywordsHidden,newsBlockedWords,newsBlockedMedia]
        guard version==1, watchlist.count<=10000, Set(symbols).count==symbols.count,
              watchlist.allSatisfy(Self.validWatch),
              rules.allSatisfy({$0.count<=10000 && $0.allSatisfy {$0.count<=500}}) else { throw LedgerError.format }
    }
    private static func validWatch(_ watch:Watch) -> Bool {
        let symbol=normalizeSymbol(watch.symbol)
        return validSymbol(symbol) && MarketService.code(symbol) != nil &&
            watch.currency==currencyForSymbol(symbol).rawValue && watch.name.count<=500 &&
            watch.addedAt>=0 && watch.addedAt<=4_102_444_800_000 &&
            (watch.addedPrice.map { raw in
                raw.count<=64 && raw.range(of:"^[0-9]+(\\.[0-9]+)?$",options:.regularExpression) != nil &&
                Decimal(string:raw,locale:Locale(identifier:"en_US_POSIX")).map {$0>0} == true
            } ?? true) && (watch.addedPriceSource?.count ?? 0)<=200
    }
    func applying(to portfolio:SavedPortfolio) throws -> SavedPortfolio {
        try validate()
        var next=portfolio
        next.watchlist=watchlist.map {normalizeSymbol($0.symbol)}
        next.watchRecords=Dictionary(uniqueKeysWithValues:zip(next.watchlist,watchlist).map { symbol,watch in
            (symbol,WatchRecord(name:watch.name.isEmpty ? symbol : watch.name,
                addedAt:Date(timeIntervalSince1970:Double(watch.addedAt)/1000),
                addedPrice:watch.addedPrice.flatMap {Decimal(string:$0,locale:Locale(identifier:"en_US_POSIX"))},
                priceSource:watch.addedPriceSource))
        })
        next.regularOnlyWatchlist=(next.regularOnlyWatchlist ?? []).filter {next.watchlist.contains($0)}
        return next
    }
    var news:NewsPreferences {
        NewsPreferences(custom:Set(newsKeywordsCustom),suppressed:Set(newsKeywordsHidden),
            blockedWords:Set(newsBlockedWords),blockedMedia:Set(newsBlockedMedia))
    }
    var summary:String {
        "自选 \(watchlist.count) 只 · 关注词配置 \(Set(newsKeywordsCustom).count+Set(newsKeywordsHidden).count) 项 · 屏蔽规则 \(Set(newsBlockedWords).count+Set(newsBlockedMedia).count) 项"
    }
}
