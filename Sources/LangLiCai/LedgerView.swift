import Foundation
import LedgerCore
import SwiftUI
import SQLite3
import UniformTypeIdentifiers

@MainActor
final class LedgerStore: ObservableObject {
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var ledger: Ledger?
    @Published private(set) var error: String?
    private var database: OpaquePointer?

    init() {
        do {
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("LangLiCaiLite", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let path = directory.appendingPathComponent("ledger.sqlite3").path
            guard sqlite3_open(path, &database) == SQLITE_OK else { throw databaseError() }
            try execute("CREATE TABLE IF NOT EXISTS ledger (id INTEGER PRIMARY KEY CHECK(id = 1), payload TEXT NOT NULL)")
            let statement = try prepare("SELECT payload FROM ledger WHERE id = 1")
            defer { sqlite3_finalize(statement) }
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let payload = sqlite3_column_text(statement, 0) else { throw databaseError() }
                entries = try JSONDecoder().decode([Entry].self, from: Data(String(cString: payload).utf8))
            case SQLITE_DONE: break
            default: throw databaseError()
            }
            ledger = try Ledger(entries: entries)
        } catch {
            self.error = error.localizedDescription
        }
    }

    deinit { sqlite3_close(database) }

    func save(_ entry: Entry) {
        guard ledger != nil else { return }
        var updated = entries
        if let index = updated.firstIndex(where: { $0.id == entry.id }) {
            updated[index] = entry
        } else {
            updated.append(entry)
        }
        replace(updated, expected: entries)
    }

    func replace(_ updated: [Entry], expected: [Entry], preserveSnapshot: Bool = false) {
        guard ledger != nil else { return }
        guard entries == expected else {
            error = "账本已变更，请重新预览。"
            return
        }
        do {
            let next = try Ledger(entries: updated)
            if preserveSnapshot, !entries.isEmpty { try writeRecoverySnapshot() }
            let data = try JSONEncoder().encode(updated)
            let statement = try prepare("INSERT OR REPLACE INTO ledger (id, payload) VALUES (1, ?)")
            defer { sqlite3_finalize(statement) }
            try String(decoding: data, as: UTF8.self).withCString { pointer in
                // The pointer remains valid until the statement is stepped and reset.
                defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
                guard sqlite3_bind_text(statement, 1, pointer, -1, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else { throw databaseError() }
            }
            entries = updated
            ledger = next
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func writeRecoverySnapshot() throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
        let directory = support.appendingPathComponent("LangLiCaiLite/Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshot = directory.appendingPathComponent(UUID().uuidString + ".llbackup")
        try LedgerBackup.encode(entries).write(to: snapshot, options: .atomic)
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw databaseError() }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { throw databaseError() }
        return statement
    }

    private func databaseError() -> NSError {
        let message = sqlite3_errmsg(database).map { String(cString: $0) } ?? "无法访问账本数据库"
        return NSError(domain: "LangLiCaiLite.Ledger", code: Int(sqlite3_errcode(database)),
                       userInfo: [NSLocalizedDescriptionKey: message])
    }
}

struct LedgerView: View {
    @ObservedObject var store: LedgerStore
    @State private var draft: Entry?
    @State private var voiceDraft: Entry?
    @State private var showsVoice = false
    @State private var showsRealized = false
    @State private var selection: UUID?
    @State private var importsCSV = false
    @State private var exportsCSV = false
    @State private var importsBackup = false
    @State private var exportsBackup = false
    @State private var backupDocument: BackupDocument?
    @State private var recovery: ImportPreview?
    @State private var legacy: LegacyCandidate?
    @State private var legacyPassword = ""
    @State private var legacyBusy = false

    private struct LegacyCandidate: Identifiable {
        let id = UUID()
        let original: [Entry]
        let encrypted: Data
    }
    @State private var showsOneDrive = false
    @State private var document: LedgerDocument?
    @State private var preview: ImportPreview?
    @State private var transferError: String?

    private struct ImportPreview: Identifiable {
        let id = UUID()
        let original: [Entry]
        let merged: [Entry]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("账本").liteHeading()
                Spacer()
                Button("已实现收益", systemImage: "chart.bar") { showsRealized = true }
                    .disabled(store.ledger == nil)
            }
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
            }
            if let ledger = store.ledger {
                HStack {
                    ForEach(Currency.allCases, id: \.self) { currency in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(currency.rawValue).font(.caption).foregroundStyle(.secondary)
                            Text((ledger.cash[currency] ?? 0).formatted()).monospacedDigit()
                            Text("已实现 " + (ledger.realized[currency] ?? 0).formatted())
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .litePanel(12)
                    }
                }
                HStack {
                    Button("新增流水", systemImage: "plus") {
                        draft = Entry(kind: .deposit, currency: .CNY, amount: 0)
                    }
                    Button("语音记账", systemImage: "mic") { showsVoice = true }
                    Button("导入 CSV", systemImage: "square.and.arrow.down") { importsCSV = true }
                    Button("导出 CSV", systemImage: "square.and.arrow.up") {
                        do {
                            document = LedgerDocument(data: try LedgerCSV.encode(store.entries))
                            exportsCSV = true
                        } catch { transferError = error.localizedDescription }
                    }.disabled(store.entries.isEmpty)
                    Menu("备份", systemImage: "externaldrive") {
                        Button("导出 .llbackup") {
                            do {
                                backupDocument = BackupDocument(data: try LedgerBackup.encode(store.entries))
                                exportsBackup = true
                            } catch { transferError = error.localizedDescription }
                        }.disabled(store.entries.isEmpty)
                        Button("恢复 .llbackup") { importsBackup = true }
                        Button("OneDrive 云备份") { showsOneDrive = true }
                    }
                    if let entry = store.entries.first(where: { $0.id == selection }) {
                        Button("编辑") { draft = entry }
                        Button(entry.voided ? "恢复" : "作废") {
                            var updated = entry
                            updated.voided.toggle()
                            store.save(updated)
                        }
                    }
                }
                Table(store.entries.sorted { $0.date > $1.date }, selection: $selection) {
                    TableColumn("日期") { Text($0.date, format: .dateTime.year().month().day().hour().minute()) }
                    TableColumn("类型") { Text($0.kind.title) }
                    TableColumn("代码", value: \.symbol)
                    TableColumn("金额") { Text("\($0.currency.rawValue) \($0.amount.formatted())") }
                    TableColumn("状态") { Text($0.voided ? "已作废" : "有效") }
                }
            }
        }
        .padding()
        .fileImporter(isPresented: $importsCSV, allowedContentTypes: [.commaSeparatedText]) { result in
            let original = store.entries
            Task { @MainActor in
                do {
                    let url = try result.get()
                    let merged = try await Task.detached(priority: .userInitiated) {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        let reader = try FileHandle(forReadingFrom: url)
                        defer { try? reader.close() }
                        let data = try reader.read(upToCount: LedgerCSV.maximumBytes + 1) ?? Data()
                        return try LedgerCSV.merge(original, with: LedgerCSV.decode(data))
                    }.value
                    preview = ImportPreview(original: original, merged: merged)
                } catch { transferError = error.localizedDescription }
            }
        }
        .fileExporter(isPresented: $exportsCSV, document: document, contentType: .commaSeparatedText,
                      defaultFilename: "LangLiCai-Ledger") { result in
            if case .failure(let error) = result { transferError = error.localizedDescription }
        }
        .fileImporter(isPresented: $importsBackup, allowedContentTypes: [BackupDocument.type, UTType(filenameExtension: "llcloud") ?? .data]) { result in
            let original = store.entries
            Task { @MainActor in
                do {
                    let url = try result.get()
                    let data = try await Task.detached(priority: .userInitiated) {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        let input = try FileHandle(forReadingFrom: url)
                        defer { try? input.close() }
                        return try input.read(upToCount: LegacyBackup.maximumBytes + 1) ?? Data()
                    }.value
                    if LegacyBackup.recognizes(data) {
                        legacyPassword = ""
                        legacy = LegacyCandidate(original: original, encrypted: data)
                    } else {
                        let restored = try await Task.detached(priority: .userInitiated) {
                            try LedgerBackup.decode(data)
                        }.value
                        recovery = ImportPreview(original: original, merged: restored)
                    }
                } catch { transferError = error.localizedDescription }
            }
        }
        .fileExporter(isPresented: $exportsBackup, document: backupDocument, contentType: BackupDocument.type,
                      defaultFilename: "LangLiCai-Ledger") { result in
            if case .failure(let error) = result { transferError = error.localizedDescription }
        }
        .sheet(isPresented: $showsRealized) {
            RealizedResultsView(sales: store.ledger?.sales ?? [])
        }
        .sheet(isPresented: $showsOneDrive) { OneDriveView(store: store) }
        .sheet(item: $legacy) { candidate in
            VStack(alignment: .leading, spacing: 14) {
                Text("解锁旧版备份").font(.headline)
                SecureField("原备份密码", text: $legacyPassword)
                HStack {
                    Button("取消") { legacyPassword = ""; legacy = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("校验备份") {
                        let password = legacyPassword
                        legacyPassword = ""
                        legacyBusy = true
                        Task { @MainActor in
                            defer { legacyBusy = false }
                            do {
                                let restored = try await Task.detached(priority: .userInitiated) {
                                    try LegacyBackup.decode(candidate.encrypted, password: password)
                                }.value
                                legacy = nil
                                recovery = ImportPreview(original: candidate.original, merged: restored)
                            } catch {
                                legacy = nil
                                transferError = error.localizedDescription
                            }
                        }
                    }.keyboardShortcut(.defaultAction).disabled(legacyPassword.isEmpty || legacyBusy)
                }
            }.padding(24).frame(width: 420).interactiveDismissDisabled(legacyBusy)
        }
        .sheet(item: $recovery) { proposed in
            VStack(alignment: .leading, spacing: 16) {
                Text("恢复预览").font(.headline)
                Text("校验已通过。备份中的 \(proposed.merged.count) 条流水会替换当前 \(proposed.original.count) 条流水。现有账本会先写入本地恢复目录。")
                HStack {
                    Button("取消") { recovery = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("替换账本", role: .destructive) {
                        store.replace(proposed.merged, expected: proposed.original, preserveSnapshot: true)
                        recovery = nil
                    }
                }
            }.padding(24).frame(width: 420)
        }
        .sheet(item: $preview) { preview in
            VStack(alignment: .leading, spacing: 16) {
                Text("合并预览").font(.headline)
                Text("当前 \(preview.original.count) 条，将新增 \(preview.merged.count - preview.original.count) 条流水。")
                HStack {
                    Button("取消") { self.preview = nil }
                    Spacer()
                    Button("确认合并") {
                        store.replace(preview.merged, expected: preview.original)
                        self.preview = nil
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width: 360)
        }
        .alert("流水传输失败", isPresented: Binding(get: { transferError != nil },
                                               set: { if !$0 { transferError = nil } })) {
            Button("好") { transferError = nil }
        } message: { Text(transferError ?? "") }
        .sheet(isPresented: $showsVoice, onDismiss: {
            if let voiceDraft { draft = voiceDraft; self.voiceDraft = nil }
        }) {
            VoiceLedgerDraftView { voiceDraft = $0 }
        }
        .sheet(item: $draft) { entry in
            LedgerEditor(entry: entry, onSave: store.save)
        }
    }
}

private struct BackupDocument: FileDocument {
    static var type: UTType { UTType(filenameExtension: "llbackup") ?? .data }
    static var readableContentTypes: [UTType] { [type] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LedgerBackup.Failure.corrupted }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct LedgerDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LedgerCSV.Failure.invalidFile }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct LedgerEditor: View {
    @State var entry: Entry
    let onSave: (Entry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Picker("类型", selection: $entry.kind) {
                ForEach(Entry.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            DatePicker("时间", selection: $entry.date)
            if entry.kind.isTrade {
                TextField("证券代码", text: $entry.symbol)
                TextField("数量", value: $entry.shares, format: .number)
                TextField("价格", value: $entry.price, format: .number)
            } else {
                Picker("币种", selection: $entry.currency) {
                    ForEach(Currency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                TextField("金额", value: $entry.amount, format: .number)
            }
            TextField("备注", text: $entry.note)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if entry.kind.isTrade {
                        entry.symbol = Currency.normalize(entry.symbol)
                        entry.currency = Currency.securityCurrency(entry.symbol)
                        entry.amount = entry.shares * entry.price
                    } else {
                        entry.symbol = ""
                        entry.shares = 0
                        entry.price = 0
                    }
                    entry.sourceTimestamp = nil
                    entry.sourceMarket = nil
                    entry.marketVerified = nil
                    onSave(entry)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
