import Foundation

public enum LedgerCSV {
    public static let maximumBytes = 50 * 1024 * 1024
    private static let columns = ["version", "id", "sequence", "kind", "date", "timestamp",
                                  "symbol", "name", "shares", "price", "amount", "note",
                                  "isVoided", "market", "currency", "marketVerified"]

    public enum Failure: LocalizedError {
        case invalidFile, invalidRecord(Int), conflict(UUID)
        public var errorDescription: String? {
            switch self {
            case .invalidFile: return "CSV 格式无效、为空或超过 50 MB。"
            case .invalidRecord(let row): return "CSV 第 \(row) 条流水无效。"
            case .conflict(let id): return "流水 ID \(id) 的内容冲突。"
            }
        }
    }

    public static func decode(_ data: Data) throws -> [Entry] {
        guard data.count <= maximumBytes, let input = String(data: data, encoding: .utf8) else {
            throw Failure.invalidFile
        }
        var records = Records(input.unicodeScalars)
        guard let header = try records.next(), Set(header).count == header.count,
              Set(columns.dropLast()).isSubset(of: Set(header)) else { throw Failure.invalidFile }
        let indexes = Dictionary(uniqueKeysWithValues: header.enumerated().map { ($0.element, $0.offset) })
        let formatter = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions.insert(.withFractionalSeconds)
        var entries: [(sequence: Int64, entry: Entry)] = []
        var ids: Set<UUID> = []
        var sequences: Set<Int64> = []
        while let row = try records.next() {
            func field(_ key: String) -> String { indexes[key].map { row[$0] } ?? "" }
            guard row.count == header.count,
                  field("version") == "1",
                  let id = UUID(uuidString: field("id")), ids.insert(id).inserted,
                  let sequence = Int64(field("sequence")), sequence > 0, sequences.insert(sequence).inserted,
                  let kind = Entry.Kind(rawValue: field("kind")),
                  let currency = Currency(rawValue: field("currency")),
                  let timestamp = decimal(field("timestamp")),
                  let readable = fractional.date(from: field("date")) ?? formatter.date(from: field("date")),
                  let amount = decimal(field("amount")), amount > 0,
                  let shares = decimal(field("shares")), shares >= 0,
                  let price = decimal(field("price")), price >= 0,
                  let voided = flag(field("isVoided")),
                  let verified = indexes["marketVerified"] == nil ? true : flag(field("marketVerified")),
                  ["us", "chinaA", "hongKong"].contains(field("market")),
                  abs(readable.timeIntervalSince1970 - NSDecimalNumber(decimal: timestamp).doubleValue) < 0.002
            else { throw Failure.invalidRecord(entries.count + 1) }
            let date = Date(timeIntervalSince1970: (NSDecimalNumber(decimal: timestamp).doubleValue * 1000).rounded() / 1000)
            let symbol = field("symbol").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            var entry = Entry(id: id, kind: kind, date: date, currency: currency, symbol: symbol,
                              amount: amount, shares: shares, price: price, note: field("note"), voided: voided)
            entry.symbol = symbol
            entry.name = field("name").isEmpty ? nil : field("name")
            entry.sourceTimestamp = timestamp
            entry.sourceMarket = field("market")
            entry.marketVerified = verified
            guard !kind.isTrade || field("market") == market(for: Currency.securityCurrency(symbol)) else {
                throw Failure.invalidRecord(entries.count + 1)
            }
            try Ledger.validate(entry)
            entries.append((sequence, entry))
        }
        guard !entries.isEmpty else { throw Failure.invalidFile }
        return entries.sorted { $0.sequence < $1.sequence }.map(\.entry)
    }

    public static func encode(_ entries: [Entry]) throws -> Data {
        _ = try Ledger(entries: entries)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        var csv = "\u{FEFF}" + record(columns)
        for (index, entry) in entries.enumerated() {
            let millis = (entry.date.timeIntervalSince1970 * 1000).rounded()
            let date = Date(timeIntervalSince1970: millis / 1000)
            let stamp = entry.sourceTimestamp ?? Decimal(millis) / 1000
            csv += record([
                "1", entry.id.uuidString, String(index + 1), entry.kind.rawValue, formatter.string(from: date),
                stamp.description, entry.symbol, entry.name ?? "", entry.shares.description,
                entry.price.description, entry.amount.description, entry.note,
                String(entry.voided), entry.sourceMarket ?? market(for: entry.currency),
                entry.currency.rawValue, String(entry.marketVerified ?? true)
            ])
        }
        let data = Data(csv.utf8)
        guard data.count <= maximumBytes else { throw Failure.invalidFile }
        return data
    }

    public static func merge(_ existing: [Entry], with incoming: [Entry]) throws -> [Entry] {
        _ = try Ledger(entries: existing)
        var indexed = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        var merged = existing
        var incomingIDs: Set<UUID> = []
        for entry in incoming {
            guard incomingIDs.insert(entry.id).inserted else { throw Ledger.Failure.duplicateID }
            if let previous = indexed[entry.id] {
                guard equivalent(previous, entry) else { throw Failure.conflict(entry.id) }
            } else {
                merged.append(entry)
                indexed[entry.id] = entry
            }
        }
        _ = try Ledger(entries: merged)
        return merged
    }

    private static func equivalent(_ first: Entry, _ second: Entry) -> Bool {
        var first = first
        var second = second
        let lhs = first.sourceTimestamp ?? Decimal((first.date.timeIntervalSince1970 * 1000).rounded()) / 1000
        let rhs = second.sourceTimestamp ?? Decimal((second.date.timeIntervalSince1970 * 1000).rounded()) / 1000
        guard abs(lhs - rhs) < Decimal(1) / 1000 else { return false }
        first.date = second.date
        if first.kind.isTrade || (first.marketVerified != false && second.marketVerified != false) {
            guard (first.sourceMarket ?? market(for: first.currency))
                == (second.sourceMarket ?? market(for: second.currency)) else { return false }
        }
        first.sourceMarket = nil
        second.sourceMarket = nil
        first.sourceTimestamp = nil
        second.sourceTimestamp = nil
        first.marketVerified = nil
        second.marketVerified = nil
        return first == second
    }

    private static func decimal(_ value: String) -> Decimal? {
        guard value.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?$"#,
                          options: .regularExpression) != nil,
              let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
              !decimal.isNaN else { return nil }
        return decimal
    }

    private static func flag(_ value: String) -> Bool? {
        switch value {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    private static func market(for currency: Currency) -> String {
        switch currency {
        case .CNY: return "chinaA"
        case .HKD: return "hongKong"
        case .USD: return "us"
        }
    }

    private static func record(_ fields: [String]) -> String {
        fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            .joined(separator: ",") + "\r\n"
    }

    private struct Records {
        var remaining: String.UnicodeScalarView.SubSequence

        init(_ scalars: String.UnicodeScalarView) {
            remaining = scalars[...]
            if remaining.first == "\u{FEFF}" { remaining.removeFirst() }
        }

        mutating func next() throws -> [String]? {
            while !remaining.isEmpty {
                var row: [String] = []
                var field = ""
                var quoted = false
                var closed = false
                while let scalar = remaining.popFirst() {
                    if quoted {
                        if scalar == "\"" && remaining.first == "\"" {
                            field.unicodeScalars.append(remaining.removeFirst())
                        } else if scalar == "\"" {
                            quoted = false
                            closed = true
                        } else {
                            field.unicodeScalars.append(scalar)
                        }
                    } else if scalar == "," {
                        row.append(field)
                        field = ""
                        closed = false
                    } else if scalar == "\r" || scalar == "\n" {
                        if scalar == "\r" && remaining.first == "\n" { remaining.removeFirst() }
                        break
                    } else if scalar == "\"" && field.isEmpty && !closed {
                        quoted = true
                    } else {
                        guard !closed, scalar != "\"" else { throw Failure.invalidFile }
                        field.unicodeScalars.append(scalar)
                    }
                }
                guard !quoted else { throw Failure.invalidFile }
                row.append(field)
                if row != [""] { return row }
            }
            return nil
        }
    }
}
