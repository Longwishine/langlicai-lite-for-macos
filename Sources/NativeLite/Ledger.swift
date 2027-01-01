import Foundation

enum Currency: String, Codable, CaseIterable, Identifiable, Sendable {
    case usd = "USD", cny = "CNY", hkd = "HKD"
    var id: String { rawValue }
    var mark: String { self == .cny ? "¥" : self == .hkd ? "HK$" : "$" }
    var market: String { self == .cny ? "chinaA" : self == .hkd ? "hongKong" : "us" }
}
enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case buy, sell, deposit, withdrawal
    var id: String { rawValue }
    var title: String { switch self { case .buy: return "买入"; case .sell: return "卖出"; case .deposit: return "入金"; case .withdrawal: return "出金" } }
    var isTrade: Bool { self == .buy || self == .sell }
}
struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: EntryKind
    var currency: Currency
    var symbol: String = ""
    var name: String = ""
    var date: Date = Date()
    var amount: Decimal
    var shares: Decimal = 0
    var price: Decimal = 0
    var note: String = ""
    var voided: Bool = false
    // Older local ledgers did not store the Android market metadata.
    var sourceMarket:String? = nil
    var marketVerified:Bool? = nil
    var sourceTimestamp:String? = nil
}
struct Position: Identifiable {
    var symbol: String
    var name: String
    var currency: Currency
    var shares: Decimal = 0
    var cost: Decimal = 0
    var id: String { currency.rawValue + ":" + symbol }
    var average: Decimal { shares > 0 ? cost / shares : 0 }
}
struct Sale: Identifiable {
    var id: UUID
    var symbol: String
    var name: String
    var currency: Currency
    var date: Date
    var shares: Decimal
    var pnl: Decimal
    var releasedCost:Decimal
    var proceeds:Decimal
    var price:Decimal
    var averageCost:Decimal { shares>0 ? releasedCost/shares : 0 }
}
struct LedgerState {
    var cash: [Currency: Decimal] = [:]
    var positions: [String: Position] = [:]
    var sales: [Sale] = []
    var openedAt: [String: Date] = [:]
    var holdings: [Position] { positions.values.filter { $0.shares > 0 } }
    func heldDays(_ position:Position,now:Date=Date()) -> Int? {
        guard let date=openedAt[position.currency.rawValue+":"+position.symbol],
              date.timeIntervalSince1970>0, now>=date else { return nil }
        return Int(now.timeIntervalSince(date)/86400)
    }
    static func replay(_ entries: [Entry]) throws -> LedgerState {
        var state = LedgerState()
        for e in entries {
            guard e.amount > 0 else { throw LedgerError.invalid }
            if e.kind.isTrade {
                guard validSymbol(e.symbol), currencyForSymbol(e.symbol) == e.currency,
                      e.shares > 0, e.price > 0,
                      absDecimal(e.shares * e.price - e.amount) <= max(Decimal(string: "0.000001")!, e.amount * Decimal(string: "0.00000001")!) else { throw LedgerError.invalid }
            }
            if e.voided { continue }
            var cash = state.cash[e.currency, default: 0]
            switch e.kind {
            case .deposit: cash += e.amount
            case .withdrawal: cash -= e.amount
            case .buy, .sell:
                let key = e.currency.rawValue + ":" + e.symbol
                var p = state.positions[key] ?? Position(symbol: e.symbol, name: e.name.isEmpty ? e.symbol : e.name, currency: e.currency)
                if e.kind == .buy {
                    if !e.name.isEmpty { p.name = e.name }
                    if p.shares == 0 { state.openedAt[key]=e.date }
                    cash -= e.amount; p.shares += e.shares; p.cost += e.amount
                } else {
                    guard p.shares >= e.shares else { throw LedgerError.insufficient }
                    let released = p.shares == e.shares ? p.cost : p.cost * e.shares / p.shares
                    state.sales.append(Sale(id: e.id, symbol: e.symbol, name: e.name.isEmpty ? p.name : e.name, currency: e.currency, date: e.date, shares: e.shares, pnl: e.amount - released, releasedCost:released, proceeds:e.amount, price:e.price))
                    cash += e.amount; p.shares -= e.shares; p.cost -= released
                    if p.shares == 0 { state.openedAt[key]=nil }
                }
                state.positions[key] = p
            }
            state.cash[e.currency] = cash
        }
        return state
    }
}
enum LedgerError: LocalizedError {
    case invalid, insufficient, format
    var errorDescription: String? {
        switch self {
        case .invalid: return "金额、证券代码、币种或成交数量无效"
        case .insufficient: return "持仓数量不足"
        case .format: return "流水文件格式无效"
        }
    }
}
func absDecimal(_ n: Decimal) -> Decimal { n < 0 ? -n : n }
func normalizeSymbol(_ raw: String) -> String {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let digits = s.hasPrefix("HK") ? String(s.dropFirst(2)) : s
    if (s.hasPrefix("HK") || s.count <= 5), !digits.isEmpty, digits.allSatisfy(\.isNumber), let n = Int(digits), n <= 99999 {
        return "HK" + String(format: "%05d", n)
    }
    return s
}
func validSymbol(_ s: String) -> Bool { s.range(of: "^[A-Z0-9.\\-]{1,20}$", options: .regularExpression) != nil }
func currencyForSymbol(_ s: String) -> Currency {
    if s.range(of: "^HK[0-9]{5}$", options: .regularExpression) != nil { return .hkd }
    if s.range(of: "^[0-9]{6}$", options: .regularExpression) != nil { return .cny }
    return .usd
}
func money(_ n: Decimal, _ currency: Currency, signed: Bool = false) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.numberStyle = .decimal; f.usesGroupingSeparator = true; f.groupingSize = 3; f.groupingSeparator = ","
    f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; f.roundingMode = .halfUp
    let amount = f.string(from: NSDecimalNumber(decimal: absDecimal(n))) ?? "—"
    if n < 0 && !signed { return currency.mark + "-" + amount }
    return (n < 0 ? "−" : signed && n > 0 ? "+" : "") + currency.mark + amount
}
func percent(_ n: Decimal, _ base: Decimal) -> String {
    guard base > 0 else { return "—" }
    return String(format: "%.2f%%", NSDecimalNumber(decimal: n / base * 100).doubleValue)
}
func decimalText(_ n: Decimal) -> String { NSDecimalNumber(decimal: n).stringValue }
func quoteMoney(_ n:Decimal,_ currency:Currency) -> String {
    let formatter=NumberFormatter()
    formatter.locale=Locale(identifier:"en_US_POSIX")
    formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator=true
    formatter.minimumFractionDigits=2
    formatter.maximumFractionDigits=6
    formatter.roundingMode = .halfUp
    return (n<0 ? "−" : "")+currency.mark+(formatter.string(from:NSDecimalNumber(decimal:absDecimal(n))) ?? "—")
}

struct Quote: Codable, Sendable {
    var symbol: String
    var name: String
    var price: Decimal
    var previousClose: Decimal?
    var sourceTime: Date
    var fetchedAt: Date
    var capitalization: Double? = nil
    var fiveDay: Double? = nil
    var tenDay: Double? = nil
    var year: Double? = nil
    var vendor: String? = nil
    var turnover: Double? = nil
    var fiveMinute: Double? = nil
    var displaySource:String {
        guard let vendor, !vendor.isEmpty else { return "腾讯行情" }
        if ["TradingView","BOATS"].contains(vendor) { return vendor }
        if vendor.unicodeScalars.contains(where:{(0x4e00...0x9fff).contains($0.value)}) { return vendor }
        return "腾讯行情"
    }
}
struct FX: Codable {
    var cny: Decimal
    var hkd: Decimal
    var sourceTime: Date
    func convert(_ value: Decimal, from: Currency, to: Currency) -> Decimal {
        if from == to { return value }
        let usd = from == .cny ? value / cny : from == .hkd ? value / hkd : value
        return to == .cny ? usd * cny : to == .hkd ? usd * hkd : usd
    }
}
struct Valuation {
    var cash: Decimal = 0
    var market: Decimal = 0
    var cost: Decimal = 0
    var day: Decimal = 0
    var opening: Decimal = 0
    var complete = true
    var dayComplete = true
    var dayUnavailable = 0
    var hasData = false
    var total: Decimal? { complete && hasData ? cash + market : nil }
    var profit: Decimal? { complete && hasData ? market - cost : nil }
    static func calculate(_ state: LedgerState, quotes: [String: Quote], fx: FX?, currency: Currency) -> Valuation {
        var v = Valuation()
        v.hasData = !state.cash.isEmpty || !state.holdings.isEmpty
        func convert(_ x: Decimal, _ from: Currency) -> Decimal? {
            if x == 0 || from == currency { return x }
            return fx?.convert(x, from: from, to: currency)
        }
        for (c, value) in state.cash {
            if let x = convert(value, c) { v.cash += x } else { v.complete = false }
        }
        for p in state.holdings {
            guard let q = quotes[p.symbol], let value = convert(p.shares * q.price, p.currency),
                  let cost = convert(p.cost, p.currency) else { v.complete = false; v.dayComplete = false; continue }
            v.market += value; v.cost += cost
            if let prev = q.previousClose, let base = convert(p.shares * prev, p.currency) {
                v.day += value - base; v.opening += base
            } else { v.dayComplete = false }
        }
        return v
    }
}
