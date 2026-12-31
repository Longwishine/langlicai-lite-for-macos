import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum LedgerCSV {
    static let columns = ["version","id","sequence","kind","date","timestamp","symbol","name","shares","price","amount","note","isVoided","market","currency","marketVerified"]
    static func records(_ text: String) throws -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false, closed = false
        let chars = Array(text.replacingOccurrences(of:"\u{feff}",with:"",options:.anchored))
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i+1 < chars.count && chars[i+1] == "\"" { field.append("\""); i += 1 }
                    else { quoted = false; closed = true }
                } else { field.append(c) }
            } else if c == "," {
                row.append(field); field = ""; closed = false
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field); rows.append(row); row = []; field = ""; closed = false
            } else if c == "\"" && field.isEmpty && !closed { quoted = true }
            else {
                guard !closed && c != "\"" else { throw LedgerError.format }
                field.append(c)
            }
            i += 1
        }
        guard !quoted else { throw LedgerError.format }
        if !field.isEmpty || !row.isEmpty || closed { row.append(field); rows.append(row) }
        return rows
    }
    static func decode(_ data: Data) throws -> [Entry] {
        guard data.count <= 50*1024*1024, let text = String(data:data,encoding:.utf8) else { throw LedgerError.format }
        let rows = try records(text)
        guard let header = rows.first, Set(header).count == header.count,
              columns.dropLast().allSatisfy({ header.contains($0) }) else { throw LedgerError.format }
        let indexes = Dictionary(uniqueKeysWithValues:header.enumerated().map { ($0.element,$0.offset) })
        var parsed: [(Int,Entry)] = [], ids = Set<UUID>(), seqs = Set<Int>()
        for row in rows.dropFirst() {
            guard row.count == header.count else { throw LedgerError.format }
            func get(_ key: String) -> String { indexes[key].map { row[$0] } ?? "" }
            guard get("version") == "1", let id = UUID(uuidString:get("id")), ids.insert(id).inserted,
                  let seq = Int(get("sequence")), seq > 0, seqs.insert(seq).inserted,
                  let kind = EntryKind(rawValue:get("kind")), let currency = Currency(rawValue:get("currency")),
                  let stamp = Double(get("timestamp")), stamp.isFinite, stamp >= 0,
                  let amount = Decimal(string:get("amount"),locale:Locale(identifier:"en_US_POSIX")),
                  let shares = Decimal(string:get("shares")), let price = Decimal(string:get("price")),
                  ["true","false"].contains(get("isVoided")),
                  ["us","chinaA","hongKong"].contains(get("market")) else { throw LedgerError.format }
            let symbol = normalizeSymbol(get("symbol"))
            if kind.isTrade && (currencyForSymbol(symbol) != currency || currency.market != get("market")) { throw LedgerError.format }
            var entry = Entry(id:id,kind:kind,currency:currency,symbol:kind.isTrade ? symbol : "",name:get("name"),date:Date(timeIntervalSince1970:stamp),amount:amount,shares:shares,price:price,note:get("note"))
            entry.voided = get("isVoided") == "true"
            parsed.append((seq,entry))
        }
        guard !parsed.isEmpty else { throw LedgerError.format }
        let entries = parsed.sorted {$0.0 < $1.0}.map(\.1)
        _ = try LedgerState.replay(entries)
        return entries
    }
    static func encode(_ entries: [Entry]) -> Data {
        func escape(_ s: String) -> String { "\"" + s.replacingOccurrences(of:"\"",with:"\"\"") + "\"" }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var lines = [columns.joined(separator:",")]
        for (i,e) in entries.enumerated() {
            let fields = ["1",e.id.uuidString,String(i+1),e.kind.rawValue,formatter.string(from:e.date),String(format:"%.3f",e.date.timeIntervalSince1970),e.symbol,e.name,decimalText(e.shares),decimalText(e.price),decimalText(e.amount),e.note,e.voided ? "true" : "false",e.currency.market,e.currency.rawValue,"true"]
            lines.append(fields.map(escape).joined(separator:","))
        }
        return Data(("\u{feff}" + lines.joined(separator:"\n") + "\n").utf8)
    }
}
struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
