import Foundation

public enum Currency: String, Codable, CaseIterable, Sendable {
    case CNY, HKD, USD

    public static func securityCurrency(_ symbol: String) -> Currency {
        if symbol.range(of: #"^HK[0-9]+$"#, options: .regularExpression) != nil { return .HKD }
        if symbol.range(of: #"^[0-9]{6}$"#, options: .regularExpression) != nil { return .CNY }
        return .USD
    }

    public static func normalize(_ input: String) -> String {
        let symbol = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard symbol.range(of: #"^(HK)?[0-9]{1,5}$"#, options: .regularExpression) != nil,
              let number = Int(symbol.hasPrefix("HK") ? String(symbol.dropFirst(2)) : symbol) else {
            return symbol
        }
        return String(format: "HK%05d", number)
    }
}

public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case deposit, withdrawal, buy, sell
        public var isTrade: Bool { self == .buy || self == .sell }
        public var title: String {
            switch self {
            case .deposit: return "入金"
            case .withdrawal: return "出金"
            case .buy: return "买入"
            case .sell: return "卖出"
            }
        }
    }

    public let id: UUID
    public var kind: Kind
    public var date: Date
    public var currency: Currency
    public var symbol: String
    public var amount: Decimal
    public var shares: Decimal
    public var price: Decimal
    public var name: String?
    public var sourceTimestamp: Decimal?
    public var sourceMarket: String?
    public var marketVerified: Bool?
    public var note: String
    public var voided: Bool

    public init(id: UUID = UUID(), kind: Kind, date: Date = .now, currency: Currency,
                symbol: String = "", amount: Decimal, shares: Decimal = 0, price: Decimal = 0,
                note: String = "", voided: Bool = false) {
        self.id = id
        self.kind = kind
        self.date = date
        self.currency = currency
        self.symbol = Currency.normalize(symbol)
        self.amount = amount
        self.shares = shares
        self.price = price
        self.note = note
        self.voided = voided
    }
}

public struct Position: Equatable, Sendable {
    public let symbol: String
    public let currency: Currency
    public fileprivate(set) var shares: Decimal = 0
    public fileprivate(set) var cost: Decimal = 0
    public fileprivate(set) var openedAt: Date?
}

public struct Sale: Identifiable, Sendable {
    public let entry: Entry
    public let releasedCost: Decimal
    public var id: UUID { entry.id }
    public var profit: Decimal { entry.amount - releasedCost }
}

public struct Ledger: Sendable {
    public enum Failure: LocalizedError {
        case invalidEntry, duplicateID, insufficientShares(String)

        public var errorDescription: String? {
            switch self {
            case .invalidEntry: return "请检查币种、金额、证券代码、数量和价格。"
            case .duplicateID: return "流水 ID 重复。"
            case .insufficientShares(let symbol): return "\(symbol) 的持仓数量不足。"
            }
        }
    }

    public private(set) var cash: [Currency: Decimal] = [:]
    public private(set) var positions: [String: Position] = [:]
    public private(set) var realized: [Currency: Decimal] = [:]
    public private(set) var sales: [Sale] = []

    public init(entries: [Entry]) throws {
        var seen: Set<UUID> = []
        // CSV sequence and insertion order define settlement. Dates are for reporting.
        for entry in entries {
            guard seen.insert(entry.id).inserted else { throw Failure.duplicateID }
            try Self.validate(entry)
            guard !entry.voided else { continue }
            try apply(entry)
        }
    }

    public static func validate(_ entry: Entry) throws {
        guard !entry.amount.isNaN, entry.amount > 0 else { throw Failure.invalidEntry }
        guard entry.kind.isTrade else { return }
        let gross = entry.shares * entry.price
        guard entry.symbol.range(of: #"^[A-Z0-9.\-]{1,20}$"#, options: .regularExpression) != nil,
              Currency.securityCurrency(entry.symbol) == entry.currency,
              !gross.isNaN, entry.shares > 0, entry.price > 0,
              abs(gross - entry.amount) <= max(gross / 100_000_000, Decimal(1) / 1_000_000)
        else { throw Failure.invalidEntry }
    }

    private mutating func apply(_ entry: Entry) throws {
        switch entry.kind {
        case .deposit: cash[entry.currency, default: 0] += entry.amount
        case .withdrawal: cash[entry.currency, default: 0] -= entry.amount
        case .buy, .sell:
            var position = positions[entry.symbol] ?? Position(symbol: entry.symbol, currency: entry.currency)
            if entry.kind == .buy {
                if position.shares == 0 { position.openedAt = entry.date }
                position.shares += entry.shares
                position.cost += entry.amount
                cash[entry.currency, default: 0] -= entry.amount
            } else {
                guard position.shares >= entry.shares else { throw Failure.insufficientShares(entry.symbol) }
                let cost = position.shares == entry.shares
                    ? position.cost : position.cost * entry.shares / position.shares
                position.shares -= entry.shares
                position.cost -= cost
                cash[entry.currency, default: 0] += entry.amount
                let sale = Sale(entry: entry, releasedCost: cost)
                sales.append(sale)
                realized[entry.currency, default: 0] += sale.profit
            }
            positions[entry.symbol] = position.shares == 0 ? nil : position
        }
    }
}
