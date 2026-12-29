import LedgerCore
import SwiftUI

struct OneDriveView: View {
    @ObservedObject var store: LedgerStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cloud.onedrive.clientID") private var clientID = ""
    @AppStorage("quote.smartSession") private var smartSession = false
    @State private var client = OneDriveClient()
    @State private var backups: [OneDriveClient.Backup] = []
    @State private var challenge: OneDriveClient.SignIn?
    @State private var operation: Task<Void, Never>?
    @State private var status: String?
    @State private var error: String?
    @State private var confirmPublish = false
    @State private var pendingRestore: RestoreCandidate?

    private struct RestoreCandidate: Identifiable {
        let id = UUID()
        let existing: [Entry]
        let incoming: [Entry]
    }

    private var applicationID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("OneDrive 云备份").font(.title2.bold())
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("Microsoft 应用 ID", text: $clientID)
                .disabled(operation != nil)
            Text("使用已启用公共客户端流程的应用注册。使用 Android 同一应用注册和个人 Microsoft 账户可访问同一个应用文件夹。")
                .font(.caption).foregroundStyle(.secondary)
            if let challenge {
                HStack(spacing: 10) {
                    Text(challenge.userCode).font(.title3.monospaced()).textSelection(.enabled)
                    Link("在 Microsoft 完成授权", destination: challenge.verificationUri)
                    Button("取消") { operation?.cancel() }
                }
            }
            HStack {
                Button("登录") { signIn() }
                Button("刷新备份") { reload() }
                Button("退出") {
                    let id = applicationID
                    run {
                        try await client.signOut(client: id)
                        backups = []
                        status = "已退出 OneDrive。"
                    }
                }
                Spacer()
                if operation != nil { ProgressView().controlSize(.small) }
            }.disabled(operation != nil)
            HStack {
                Button("上传流水备份") { upload() }.disabled(store.entries.isEmpty)
                Button("同步持仓") { confirmPublish = true }.disabled(store.ledger == nil)
            }.disabled(operation != nil)
            if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
            if backups.isEmpty {
                ContentUnavailableView("暂无已加载的备份", systemImage: "externaldrive.badge.icloud",
                                       description: Text("登录后可刷新个人 OneDrive 的应用文件夹。"))
            } else {
                List(backups) { backup in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(backup.name).lineLimit(1).truncationMode(.middle)
                            if let date = backup.createdDateTime {
                                Text(date).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("下载并校验") { download(backup) }.disabled(operation != nil)
                    }
                }.listStyle(.plain)
            }
        }
        .padding(22)
        .frame(width: 620, height: 490)
        .onDisappear { operation?.cancel() }
        .confirmationDialog("同步持仓及现金至 OneDrive？", isPresented: $confirmPublish) {
            Button("同步持仓") { publish() }
        } message: {
            Text("将上传证券代码、数量及分币种现金，覆盖现有持仓快照。")
        }
        .sheet(item: $pendingRestore) { candidate in
            VStack(alignment: .leading, spacing: 14) {
                Text("云端恢复预览").font(.headline)
                Text("已验证备份。确认后会先保存本机快照，再用 \(candidate.incoming.count) 条云端流水替换本机 \(candidate.existing.count) 条流水。")
                HStack {
                    Button("取消") { pendingRestore = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("替换账本", role: .destructive) {
                        store.replace(candidate.incoming, expected: candidate.existing, preserveSnapshot: true)
                        if let failure = store.error {
                            error = failure
                        } else {
                            status = "已恢复云端备份。"
                        }
                        pendingRestore = nil
                    }
                }
            }.padding(24).frame(width: 420)
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard operation == nil else { return }
        error = nil
        status = nil
        operation = Task { @MainActor in
            defer { operation = nil; challenge = nil }
            do { try await work() }
            catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }

    private func signIn() {
        let id = applicationID
        run {
            let code = try await client.begin(client: id)
            challenge = code
            try await client.complete(code, client: id)
            challenge = nil
            status = "已登录 OneDrive。"
            backups = try await client.list(client: id)
        }
    }

    private func reload() {
        let id = applicationID
        run { backups = try await client.list(client: id) }
    }

    private func upload() {
        let snapshot = store.entries
        let id = applicationID
        run {
            try await client.upload(snapshot, client: id)
            status = "已上传校验过的流水备份。"
            backups = try await client.list(client: id)
        }
    }

    private func publish() {
        guard let ledger = store.ledger else { return }
        let id = applicationID
        let extended = smartSession
        run {
            try await client.publish(ledger, extended: extended, client: id)
            status = "已同步持仓及现金。"
        }
    }

    private func download(_ backup: OneDriveClient.Backup) {
        let existing = store.entries
        let id = applicationID
        run {
            let incoming = try await client.download(backup, client: id)
            pendingRestore = RestoreCandidate(existing: existing, incoming: incoming)
        }
    }
}
