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
    }
    var version:Int
    var updatedAt:Int64
    var watchlist:[Watch]
    var newsKeywordsCustom:[String]
    var newsKeywordsHidden:[String]
    var newsBlockedWords:[String]
    var newsBlockedMedia:[String]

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
              zip(symbols,watchlist).allSatisfy({ symbol,watch in
                  validSymbol(symbol) && MarketService.code(symbol) != nil &&
                  watch.currency==currencyForSymbol(symbol).rawValue && watch.name.count<=500 &&
                  watch.addedAt>=0 && watch.addedAt<=4_102_444_800_000 &&
                  (watch.addedPrice.map { raw in
                      raw.count<=64 && raw.range(of:"^[0-9]+(\\.[0-9]+)?$",options:.regularExpression) != nil &&
                      Decimal(string:raw,locale:Locale(identifier:"en_US_POSIX")).map {$0>0} == true
                  } ?? true) && (watch.addedPriceSource?.count ?? 0)<=200
              }),
              rules.allSatisfy({$0.count<=10000 && $0.allSatisfy {$0.count<=500}}) else { throw LedgerError.format }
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
