import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum LedgerCSV {
    static let columns = ["version","id","sequence","kind","date","timestamp","symbol","name","shares","price","amount","note","isVoided","market","currency","marketVerified"]
    private static func decimalTimestamp(_ raw:String) -> Decimal? {
        guard raw.count<=80,
              raw.range(of:#"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#,options:.regularExpression) != nil,
              let value=Decimal(string:raw,locale:Locale(identifier:"en_US_POSIX")), !value.isNaN else { return nil }
        return value
    }
    /// Match Android's ISO instant and epoch-seconds agreement check.
    private static func readableTimestamp(_ raw:String,formatter:ISO8601DateFormatter) -> Decimal? {
        guard raw.count<=40,
              raw.range(of:#"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,9})?(?:Z|[+-][0-9]{2}:[0-9]{2})$"#,options:.regularExpression) != nil else { return nil }
        let head=String(raw.prefix(19)), tail=String(raw.dropFirst(19))
        var zone=tail, fraction=Decimal.zero
        if tail.first=="." {
            let digits=tail.dropFirst().prefix(while:{$0.isNumber})
            guard let part=decimalTimestamp("0."+String(digits)) else { return nil }
            fraction=part
            zone=String(tail.dropFirst(1+digits.count))
        }
        // ISO8601DateFormatter can normalize invalid calendar dates.
        let parts=head.split(whereSeparator:{"-T:".contains($0)}).compactMap {Int($0)}
        guard parts.count==6, let utc=TimeZone(secondsFromGMT:0) else { return nil }
        var calendar=Calendar(identifier:.gregorian); calendar.timeZone=utc
        let components=DateComponents(year:parts[0],month:parts[1],day:parts[2],
                                      hour:parts[3],minute:parts[4],second:parts[5])
        guard let local=calendar.date(from:components) else { return nil }
        let check=calendar.dateComponents([.year,.month,.day,.hour,.minute,.second],from:local)
        guard [check.year,check.month,check.day,check.hour,check.minute,check.second].compactMap({$0})==parts,
              let base=formatter.date(from:head+zone) else { return nil }
        return Decimal(base.timeIntervalSince1970)+fraction
    }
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
        let instantFormatter=ISO8601DateFormatter()
        instantFormatter.formatOptions=[.withInternetDateTime]
        var parsed: [(Int,Entry)] = [], ids = Set<UUID>(), seqs = Set<Int>()
        for row in rows.dropFirst() {
            guard row.count == header.count else { throw LedgerError.format }
            func get(_ key: String) -> String { indexes[key].map { row[$0] } ?? "" }
            guard get("version") == "1", let id = UUID(uuidString:get("id")), ids.insert(id).inserted,
                  let seq = Int(get("sequence")), seq > 0, seqs.insert(seq).inserted,
                  let kind = EntryKind(rawValue:get("kind")), let currency = Currency(rawValue:get("currency")),
                  let stamp = decimalTimestamp(get("timestamp")),
                  let readable=readableTimestamp(get("date"),formatter:instantFormatter),
                  absDecimal(readable-stamp)<Decimal(string:"0.002")!,
                  let amount = Decimal(string:get("amount"),locale:Locale(identifier:"en_US_POSIX")),
                  let shares = Decimal(string:get("shares")), let price = Decimal(string:get("price")),
                  ["true","false"].contains(get("isVoided")),
                  ["us","chinaA","hongKong"].contains(get("market")) else { throw LedgerError.format }
            if indexes["marketVerified"] != nil && !["true","false"].contains(get("marketVerified")) { throw LedgerError.format }
            let symbol = normalizeSymbol(get("symbol"))
            if kind.isTrade && (currencyForSymbol(symbol) != currency || currency.market != get("market")) { throw LedgerError.format }
            let seconds=NSDecimalNumber(decimal:stamp).doubleValue
            guard seconds.isFinite else { throw LedgerError.format }
            var entry = Entry(id:id,kind:kind,currency:currency,symbol:kind.isTrade ? symbol : "",name:get("name"),date:Date(timeIntervalSince1970:seconds),amount:amount,shares:shares,price:price,note:get("note"))
            entry.voided = get("isVoided") == "true"
            if get("market") != currency.market { entry.sourceMarket=get("market") }
            if get("marketVerified")=="false" { entry.marketVerified=false }
            if get("timestamp") != String(format:"%.3f",seconds) { entry.sourceTimestamp=get("timestamp") }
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
            let stamp:String
            if let original=e.sourceTimestamp, let value=decimalTimestamp(original),
               abs(NSDecimalNumber(decimal:value).doubleValue-e.date.timeIntervalSince1970)<0.000001 {
                stamp=original
            } else { stamp=String(format:"%.3f",e.date.timeIntervalSince1970) }
            let fields = ["1",e.id.uuidString,String(i+1),e.kind.rawValue,formatter.string(from:e.date),stamp,e.symbol,e.name,decimalText(e.shares),decimalText(e.price),decimalText(e.amount),e.note,e.voided ? "true" : "false",e.sourceMarket ?? e.currency.market,e.currency.rawValue,(e.marketVerified ?? true) ? "true" : "false"]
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
