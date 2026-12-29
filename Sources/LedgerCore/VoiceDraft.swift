import Foundation

public enum VoiceDraft {
    public enum Failure: LocalizedError {
        case unrecognized
        public var errorDescription: String? {
            "请核对转写。可输入「入金 1000 人民币」或「买入 AAPL 10 股 每股 150 美元」。"
        }
    }

    public static func parse(_ input: String) throws -> Entry {
        let text = input.uppercased().replacingOccurrences(of: "，", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "。.!！")))
        let scalar = #"(\d+(?:\.\d+)?)"#
        let currencies = #"(人民币|美元|港币|港元|CNY|USD|HKD)"#
        if let parts = match("^(入金|出金)\\s*" + scalar + "\\s*" + currencies + "$", text: text),
           let amount = decimal(parts[1]), let currency = currency(parts[2]) {
            let entry = Entry(kind: parts[0] == "入金" ? .deposit : .withdrawal, currency: currency, amount: amount)
            try Ledger.validate(entry)
            return entry
        }
        if let parts = match("^(买入|卖出)\\s*([A-Z0-9.\\-]{1,20})\\s+" + scalar
                             + "\\s*股\\s*(?:每股|价格|均价|@)\\s*" + scalar + "(?:\\s*" + currencies + ")?$", text: text),
           let shares = decimal(parts[2]), let price = decimal(parts[3]) {
            let symbol = Currency.normalize(parts[1])
            let inferred = Currency.securityCurrency(symbol)
            guard parts[4].isEmpty || currency(parts[4]) == inferred else { throw Failure.unrecognized }
            let entry = Entry(kind: parts[0] == "买入" ? .buy : .sell, currency: inferred, symbol: symbol,
                              amount: shares * price, shares: shares, price: price)
            try Ledger.validate(entry)
            return entry
        }
        throw Failure.unrecognized
    }

    private static func match(_ pattern: String, text: String) -> [String]? {
        let source = text as NSString
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : source.substring(with: range)
        }
    }

    private static func decimal(_ text: String) -> Decimal? {
        Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func currency(_ value: String) -> Currency? {
        switch value {
        case "人民币", "CNY": return .CNY
        case "美元", "USD": return .USD
        case "港币", "港元", "HKD": return .HKD
        default: return nil
        }
    }
}
