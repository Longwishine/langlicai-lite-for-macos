import SwiftUI

struct CloudActionPanel:View {
    @EnvironmentObject var store:PortfolioStore
    @StateObject private var cloud=OneDrive.shared
    let height:CGFloat
    let close:()->Void
    @State private var showingList=false
    @State private var items:[CloudItem]=[]
    @State private var selected:CloudRestore?
    @State private var selectedName=""
    @State private var busy=false
    @State private var confirmUpload=false
    @State private var message:String?
    @State private var password=""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text(confirmUpload ? "上传云备份？" : selected != nil ? restoreTitle : showingList ? "下载备份" : "OneDrive 云备份")
                .font(.system(size:20,weight:.bold)).padding(.vertical,3)
            if confirmUpload {
                Text("上传流水和全量备份，并替换云端共享的自选、新闻规则和持仓快照。超过 7 天的旧流水备份及对应原生全量快照将自动清理，至少保留最新流水和原生快照。云端备份未使用独立密码加密。")
                    .font(.system(size:14)).foregroundStyle(Ink.muted)
                HStack(spacing:10) {
                    button("取消",primary:false) { confirmUpload=false }
                    button("确认上传",primary:true) {
                        confirmUpload=false
                        run {
                            guard !store.preview else { message="示例预览不能上传云备份"; return }
                            let removed=try await cloud.upload(store.data,quotes:store.valuationQuotes,advanced:store.advanced)
                            message=removed>0 ? "上传完成 · 已清理 \(removed) 份旧流水备份" : "上传完成"
                        }
                    }
                }
            } else if let selected {
                Text(selectedName).font(.system(size:13)).foregroundStyle(Ink.muted)
                if case .encrypted(let data)=selected {
                    SecureField("旧版备份密码",text:$password).textFieldStyle(.roundedBorder)
                    HStack(spacing:10) {
                        button("取消",primary:false) { password=""; self.selected=nil }
                        button("解密并预览",primary:true) {
                            let pass=password
                            password=""
                            run {
                                let entries=try await Task.detached {
                                    try LedgerCSV.decode(BackupCipher.open(data,password:pass))
                                }.value
                                if entries==store.data.entries { self.selected=nil; showingList=false; message="本机流水与备份一致，无需恢复" }
                                else { self.selected = .ledger(entries) }
                            }
                        }
                    }
                } else {
                    Text(restoreDescription(selected)).font(.system(size:14))
                    Text("替换前会自动保存本机快照。").font(.system(size:12)).foregroundStyle(Ink.muted)
                    HStack(spacing:10) {
                        button("取消",primary:false) { self.selected=nil }
                        button(isPreferences(selected) ? "一并恢复" : "确认替换",primary:true) { restore(selected) }
                    }
                }
            } else if showingList {
                if items.isEmpty && !busy {
                    Text("暂无云端备份").foregroundStyle(Ink.muted)
                } else {
                    ScrollView {
                        VStack(spacing:8) {
                            ForEach(items) { item in
                                button(item.name+"\n"+(item.createdDateTime ?? ""),primary:false,leading:true) {
                                    run {
                                        let result=try await cloud.download(item)
                                        if case .ledger(let entries)=result, entries==store.data.entries {
                                            message="本机流水与备份一致，无需恢复"
                                        } else { selectedName=item.name; selected=result; message=nil }
                                    }
                                }
                            }
                        }
                    }.frame(height:min(CGFloat(max(1,items.count))*60,height*0.56))
                }
                button("返回",primary:false) { showingList=false; message=nil }
            } else if cloud.connected {
                Text("上传备份包含流水、自选、收藏和设置，并同步安卓自选与新闻规则。上传后自动清理超过 7 天的旧流水备份，至少保留最新一份。云端备份未使用独立密码加密。").font(.system(size:14)).foregroundStyle(Ink.muted)
                button("上传备份",primary:false,leading:true) { confirmUpload=true }
                button("下载备份",primary:false,leading:true) {
                    run { items=try await cloud.list(); showingList=true; message=nil }
                }
                button("恢复安卓自选与新闻规则",primary:false,leading:true) {
                    run {
                        let prefs=try await cloud.downloadPreferences()
                        selectedName="LangLiCai-Lite-Prefs.json"
                        selected = .preferences(prefs)
                    }
                }
                button("断开 OneDrive",primary:false,leading:true) {
                    cloud.disconnect(); items=[]; message="已断开"
                }
                button("取消",primary:false,run:close)
            } else {
                Text("登录与 Mac 相同的个人 Microsoft 账户，即可备份和恢复流水。")
                    .font(.system(size:14)).foregroundStyle(Ink.muted)
                HStack(spacing:10) {
                    button("取消",primary:false,run:close)
                    button("登录",primary:true) { run { try await cloud.connect(); message="已连接" } }
                }
            }
            if busy { ProgressView().controlSize(.small) }
            if let message { Text(message).font(.caption).foregroundStyle(Ink.muted) }
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
            .frame(maxWidth:.infinity,alignment:.leading).disabled(busy)
    }
    private var restoreTitle:String {
        if let selected, isPreferences(selected) { return "同步恢复自选与新闻设置？" }
        return "恢复所选备份？"
    }
    private func isPreferences(_ value:CloudRestore) -> Bool {
        if case .preferences=value { return true }
        return false
    }
    private func restoreDescription(_ value:CloudRestore) -> String {
        switch value {
        case .ledger(let entries): return "用备份中的 \(entries.count) 条流水替换本机 \(store.data.entries.count) 条流水。"
        case .encrypted: return "此旧版备份需要创建时的密码。"
        case .native(let snapshot): return "恢复全量备份中的 \(snapshot.portfolio.entries.count) 条流水、自选、收藏、行情缓存和设置。"
        case .preferences(let prefs): return "用云端设置替换本机对应设置。流水保持不变。\n"+prefs.summary
        }
    }
    private func restore(_ value:CloudRestore) {
        do {
            let fetchPreferences:Bool
            switch value {
            case .ledger(let entries): try store.replaceEntries(entries,merge:false); fetchPreferences=true
            case .native(let snapshot): try store.restoreSnapshot(snapshot); fetchPreferences=false
            case .preferences(let prefs): try store.restoreAndroidPreferences(prefs); fetchPreferences=false
            case .encrypted: throw BackupCipherError.password
            }
            selected=nil; showingList=false; message="备份已恢复"
            Task { await store.refresh() }
            // Android offers the shared preferences after a cloud ledger restore.
            // Native full snapshots already contain their own preferences.
            if fetchPreferences {
                run {
                    do {
                        let prefs=try await cloud.downloadPreferences()
                        selectedName="LangLiCai-Lite-Prefs.json"
                        selected = .preferences(prefs)
                    } catch let error as URLError where error.code == .fileDoesNotExist {
                        message="流水已恢复"
                    } catch {
                        message="流水已恢复，读取云端自选与新闻设置失败。可稍后重试。"
                    }
                }
            }
        } catch { message=error.localizedDescription }
    }
    private func run(_ work:@escaping () async throws -> Void) {
        guard !busy else { return }
        busy=true; message=nil
        Task {
            do { try await work() } catch { message=error.localizedDescription }
            busy=false
        }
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
