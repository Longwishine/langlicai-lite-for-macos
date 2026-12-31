import Foundation
import CryptoKit
import SwiftUI

enum RecoveryScope:String,Codable {
    case ledger, full
    var title:String { self == .ledger ? "本机流水" : "本机全量" }
}
struct LocalRecoveryPayload:Codable {
    var version=1
    var scope:RecoveryScope
    var created=Date()
    var snapshot:NativeSnapshot
}
struct LocalRecoveryItem:Identifiable {
    let url:URL
    let date:Date
    let scope:RecoveryScope
    var id:URL { url }
}
struct LocalRecoveryRepository {
    let directory:URL
    private static let magic=Data("NATIVE-RECOVERY-1\n".utf8)
    private static let limit=55*1024*1024
    func list() -> [LocalRecoveryItem] {
        let urls=(try? FileManager.default.contentsOfDirectory(at:directory,
            includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey],
            options:[.skipsHiddenFiles])) ?? []
        return urls.compactMap { url in
            guard url.pathExtension=="nativerecovery", url.lastPathComponent.hasPrefix("snapshot-"),
                  let values=try? url.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                  values.isRegularFile==true, values.isSymbolicLink != true,
                  let scope=RecoveryScope(rawValue:String(url.deletingPathExtension().lastPathComponent.split(separator:"-").dropFirst().first ?? "")),
                  let date=values.contentModificationDate else { return nil }
            return LocalRecoveryItem(url:url,date:date,scope:scope)
        }.sorted { $0.date > $1.date }
    }
    @discardableResult
    func save(_ snapshot:NativeSnapshot,scope:RecoveryScope) throws -> URL {
        let payload=LocalRecoveryPayload(scope:scope,snapshot:snapshot)
        let body=try JSONEncoder().encode(payload)
        guard body.count<=Self.limit else { throw LedgerError.format }
        let bytes=Self.magic+Data(SHA256.hash(data:body))+body
        let fm=FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:directory.path)
        let url=directory.appendingPathComponent("snapshot-\(scope.rawValue)-\(UUID().uuidString).nativerecovery")
        do {
            try bytes.write(to:url,options:[.atomic,.completeFileProtectionUnlessOpen])
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
            let verified=try read(url)
            guard verified.scope==scope, verified.snapshot.portfolio.entries==snapshot.portfolio.entries else { throw LedgerError.format }
            return url
        } catch {
            try? fm.removeItem(at:url)
            throw error
        }
    }
    func read(_ url:URL) throws -> LocalRecoveryPayload {
        guard url.deletingLastPathComponent().standardizedFileURL==directory.standardizedFileURL,
              url.pathExtension=="nativerecovery" else { throw LedgerError.format }
        let values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard values.isRegularFile==true, values.isSymbolicLink != true,
              let size=values.fileSize, size<=Self.limit+Self.magic.count+32 else { throw LedgerError.format }
        let data=try Data(contentsOf:url)
        let start=Self.magic.count
        guard data.count>start+32, data.prefix(start)==Self.magic else { throw LedgerError.format }
        let body=Data(data.dropFirst(start+32))
        guard Data(data[start..<start+32])==Data(SHA256.hash(data:body)) else { throw LedgerError.format }
        let payload=try JSONDecoder().decode(LocalRecoveryPayload.self,from:body)
        guard payload.version==1 else { throw LedgerError.format }
        _ = try LedgerState.replay(payload.snapshot.portfolio.entries)
        return payload
    }
}

extension Notification.Name {
    static let showFullLocalBackup=Notification.Name("LangLiCai.showFullLocalBackup")
}
struct LocalRecoveryPanel:View {
    @EnvironmentObject var store:PortfolioStore
    let height:CGFloat
    let close:()->Void
    let restored:()->Void
    @State private var selected:LocalRecoveryPayload?
    @State private var selectedDate:Date?
    @State private var message:String?
    private var items:[LocalRecoveryItem] { store.localRecoveryItems }
    private func stamp(_ date:Date) -> String {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX"); f.dateFormat="yyyy-MM-dd HH:mm:ss"
        return f.string(from:date)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text(selected == nil ? "恢复前快照" : "恢复所选备份？")
                .font(.system(size:20,weight:.bold)).padding(.vertical,3)
            if let selected {
                Text((selectedDate.map(stamp) ?? "")+" · "+selected.scope.title)
                    .font(.system(size:13)).foregroundStyle(Ink.muted)
                Text(selected.scope == .ledger
                     ? "用备份中的 \(selected.snapshot.portfolio.entries.count) 条流水替换本机 \(store.data.entries.count) 条流水。"
                     : "恢复本机流水、自选、收藏、行情缓存和设置。")
                    .font(.system(size:14)).foregroundStyle(Ink.text)
                Text("替换前会自动保存本机快照。").font(.system(size:12)).foregroundStyle(Ink.muted)
                HStack(spacing:10) {
                    button("取消",primary:false) { self.selected=nil; selectedDate=nil }
                    button("确认替换",primary:true) {
                        do { try store.restoreRecovery(selected); close(); restored(); Task { await store.refresh() } }
                        catch { message=error.localizedDescription }
                    }
                }
            } else if items.isEmpty {
                Text("暂无恢复前快照").font(.system(size:14)).foregroundStyle(Ink.muted).padding(.vertical,12)
                button("取消",primary:false,run:close)
            } else {
                ScrollView {
                    VStack(spacing:8) {
                        ForEach(items) { item in
                            button(stamp(item.date)+" · "+item.scope.title,primary:false,leading:true) {
                                do {
                                    let payload=try store.readRecovery(item)
                                    if payload.scope == .ledger && payload.snapshot.portfolio.entries==store.data.entries {
                                        message="本机流水与备份一致，无需恢复"
                                    } else { selected=payload; selectedDate=item.date; message=nil }
                                } catch { message=error.localizedDescription }
                            }
                        }
                    }
                }.frame(height:min(CGFloat(items.count)*55,height*0.56))
                button("取消",primary:false,run:close)
            }
            if let message { Text(message).font(.caption).foregroundStyle(Ink.muted) }
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
    private func button(_ title:String,primary:Bool,leading:Bool=false,run:@escaping ()->Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15,weight:leading ? .regular : .bold))
                .foregroundStyle(primary ? Color(white:0.12) : Ink.text)
                .frame(maxWidth:.infinity,minHeight:47,alignment:leading ? .leading : .center)
                .padding(.horizontal,leading ? 14 : 0)
                .background(primary ? Color(white:0.92) : Ink.pill,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Ink.stroke,lineWidth:primary ? 0 : 0.8))
        }.buttonStyle(.plain)
    }
}
