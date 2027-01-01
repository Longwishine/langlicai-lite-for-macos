import SwiftUI
import AuthenticationServices
import CryptoKit
import Security
import AppKit
import UniformTypeIdentifiers

struct NativeSnapshot: Codable {
    var version=1
    var savedAt=Date()
    var portfolio: SavedPortfolio
    var settings: NativeSettings? = nil
    static func capture(_ portfolio:SavedPortfolio) -> Self {
        Self(portfolio:portfolio,settings:NativeSettings.capture())
    }
}
struct NativeSettings: Codable {
    var currency:String
    var appearance:String
    var advanced:Bool
    var autoRefresh:Bool
    var poolMarket:String
    var weatherExcluded:String
    var newsPreferences:String
    var mapGrouping:String? = nil
    var mapArea:String? = nil
    var mapPrecise:Bool? = nil
    var mapHighlight:Bool? = nil
    var mapSmart:Bool? = nil
    var shareAmounts:Bool? = nil
    var marketWeatherSelection:String? = nil
    var globalRealtime:Bool? = nil
    var watchlistCompact:Bool? = nil
    var indexCompact:Bool? = nil
    var favoriteIndices:String? = nil
    var mapScope:String? = nil
    var mapPeriod:String? = nil
    var mapRoute:String? = nil
    static func capture() -> Self {
        let d=UserDefaults.standard
        return Self(currency:d.string(forKey:"currency") ?? "CNY",appearance:d.string(forKey:"appearance") ?? "system",
            advanced:d.object(forKey:"advanced") as? Bool ?? true,autoRefresh:d.object(forKey:"autoRefresh") as? Bool ?? true,
            poolMarket:d.string(forKey:"poolMarket") ?? "美股",weatherExcluded:d.string(forKey:"weatherExcluded") ?? "",
            newsPreferences:d.string(forKey:"newsPreferences") ?? "",
            mapGrouping:d.string(forKey:"mapGrouping"),mapArea:d.string(forKey:"mapArea"),
            mapPrecise:d.object(forKey:"mapPrecise") as? Bool,mapHighlight:d.object(forKey:"mapHighlight") as? Bool,
            mapSmart:d.object(forKey:"mapSmart") as? Bool,shareAmounts:d.object(forKey:"shareAmounts") as? Bool,
            marketWeatherSelection:d.string(forKey:"marketWeatherSelection"),
            globalRealtime:d.object(forKey:"globalRealtime") as? Bool,watchlistCompact:d.object(forKey:"watchlistCompact") as? Bool,
            indexCompact:d.object(forKey:"indexCompact") as? Bool,favoriteIndices:d.string(forKey:"favoriteIndices"),
            mapScope:d.string(forKey:"mapScope"),mapPeriod:d.string(forKey:"mapPeriod"),mapRoute:d.string(forKey:"mapRoute"))
    }
    var valid:Bool {
        Currency(rawValue:currency) != nil && ["system","light","dark"].contains(appearance) &&
        ["美股","港股","沪深"].contains(poolMarket) && weatherExcluded.count<10000 && newsPreferences.count<100000 &&
        (mapScope.map {["美股","沪深","持仓"].contains($0)} ?? true) &&
        (mapPeriod.map {["1D","5D","10D","5分钟","本周","本月","年初至今","开仓至今"].contains($0)} ?? true) &&
        (mapRoute.map {$0.count<100} ?? true) && (marketWeatherSelection.map {$0.count<10000} ?? true) && (favoriteIndices.map {$0.count<10000} ?? true) &&
        (mapGrouping.map {["一级行业","二级行业","不分行业"].contains($0)} ?? true) &&
        (mapArea.map {["总市值","成交额"].contains($0)} ?? true)
    }
}
enum CloudRestore {
    case ledger([Entry])
    case native(NativeSnapshot)
    case encrypted(Data)
    case preferences(AndroidCloudPreferences)
}
enum LedgerBackup {
    static let magic=Data("LANGLICAI\u{2}".utf8)
    static func encode(_ entries: [Entry]) -> Data {
        let csv=LedgerCSV.encode(entries)
        return magic + Data(SHA256.hash(data:csv)) + csv
    }
    static func decode(_ data: Data) throws -> [Entry] {
        let offset=magic.count
        guard data.count>offset+32, data.count<=50*1024*1024+offset+32,
              data.prefix(offset)==magic else { throw LedgerError.format }
        let digest=data.subdata(in:offset..<offset+32), csv=Data(data.dropFirst(offset+32))
        guard digest==Data(SHA256.hash(data:csv)) else { throw LedgerError.format }
        return try LedgerCSV.decode(csv)
    }
}
struct CloudItem: Identifiable, Decodable {
    let id: String
    let name: String
    let createdDateTime: String?
}
enum CloudBackupRetention {
    static func date(_ item:CloudItem) -> Date? {
        guard let value=item.createdDateTime else { return nil }
        let formatter=ISO8601DateFormatter()
        formatter.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        if let date=formatter.date(from:value) { return date }
        formatter.formatOptions=[.withInternetDateTime]
        return formatter.date(from:value)
    }
    static func expired(_ items:[CloudItem],now:Date) -> [CloudItem] {
        let dated=items.compactMap { item -> (CloudItem,Date)? in
            guard item.name.hasPrefix("LangLiCai-"),
                  item.name.hasSuffix(".llbackup") || item.name.hasSuffix(".llcloud"),
                  let date=Self.date(item), date<=now else { return nil }
            return (item,date)
        }.sorted { $0.1 == $1.1 ? $0.0.id > $1.0.id : $0.1 > $1.1 }
        return dated.dropFirst().filter { now.timeIntervalSince($0.1)>7*24*60*60 }.map {$0.0}
    }
    static func pairedSnapshot(_ item:CloudItem) -> String? {
        let prefix="LangLiCai-Native-", suffix=".llbackup"
        guard item.name.hasPrefix(prefix),item.name.hasSuffix(suffix) else { return nil }
        let id=String(item.name.dropFirst(prefix.count).dropLast(suffix.count))
        guard UUID(uuidString:id) != nil else { return nil }
        return "NativeLite-"+id+".json"
    }
}
private struct CloudTokens: Codable {
    var access_token: String
    var refresh_token: String?
    var expires: Date
}
@MainActor final class OneDrive: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared=OneDrive()
    typealias GraphTransport = @MainActor (URLRequest) async throws -> (Data,URLResponse)
    private let transport:GraphTransport?
    private let client="22e77069-0e76-493c-9540-9a3978caa050"
    private let redirect="com.langlicai.portfolio://auth"
    private let scope="Files.ReadWrite.AppFolder offline_access"
    private let login="https://login.microsoftonline.com/consumers/oauth2/v2.0/"
    private let graph="https://graph.microsoft.com/v1.0"
    private let vault="com.longwishine.langlicai.lite.native.onedrive"
    private var auth: ASWebAuthenticationSession?
    @Published var connected=false
    override init() { transport=nil; super.init(); connected=read() != nil }
    /// An isolated transport for exercising Graph requests without an account.
    init(transport:@escaping GraphTransport) {
        self.transport=transport
        super.init()
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSWindow()
    }
    private var query: [String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:vault] }
    private func read() -> CloudTokens? {
        var q=query; q[kSecReturnData as String]=true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value)==errSecSuccess, let data=value as? Data else { return nil }
        return try? JSONDecoder().decode(CloudTokens.self,from:data)
    }
    private func save(_ tokens: CloudTokens) throws {
        let data=try JSONEncoder().encode(tokens)
        let result=SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if result==errSecItemNotFound {
            let status=SecItemAdd(query.merging([kSecValueData as String:data]) {_,b in b} as CFDictionary,nil)
            guard status==errSecSuccess else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
        } else if result != errSecSuccess { throw NSError(domain:NSOSStatusErrorDomain,code:Int(result)) }
        connected=true
    }
    func disconnect() { SecItemDelete(query as CFDictionary); connected=false }
    private func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    private func form(_ fields: [String:String]) -> Data {
        let allowed=CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
        return Data(fields.sorted {$0.key<$1.key}.map {
            ($0.key.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")+"="+($0.value.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")
        }.joined(separator:"&").utf8)
    }
    func connect() async throws {
        let verifier=base64url(Data((0..<48).map {_ in UInt8.random(in:0...255)}))
        let challenge=base64url(Data(SHA256.hash(data:Data(verifier.utf8))))
        let state=UUID().uuidString
        var url=URLComponents(string:login+"authorize")!
        url.queryItems=["client_id":client,"response_type":"code","redirect_uri":redirect,"response_mode":"query",
                        "scope":scope,"state":state,"code_challenge":challenge,"code_challenge_method":"S256"]
            .map { URLQueryItem(name:$0.key,value:$0.value) }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session=ASWebAuthenticationSession(url:url.url!,callbackURLScheme:"com.langlicai.portfolio") { url,error in
                if let url { continuation.resume(returning:url) }
                else { continuation.resume(throwing:error ?? URLError(.userCancelledAuthentication)) }
            }
            session.presentationContextProvider=self; auth=session
            if !session.start() { auth=nil; continuation.resume(throwing:URLError(.cannotConnectToHost)) }
        }
        auth=nil
        let items=URLComponents(url:callback,resolvingAgainstBaseURL:false)?.queryItems ?? []
        guard items.first(where:{$0.name=="state"})?.value==state,
              let code=items.first(where:{$0.name=="code"})?.value else { throw URLError(.userAuthenticationRequired) }
        try await token(["grant_type":"authorization_code","code":code,"redirect_uri":redirect,"code_verifier":verifier])
    }
    private func token(_ fields: [String:String]) async throws {
        var req=URLRequest(url:URL(string:login+"token")!)
        req.httpMethod="POST"; req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        req.httpBody=form(fields.merging(["client_id":client,"scope":scope]) {_,b in b})
        let (data,res)=try await URLSession.shared.data(for:req)
        guard (res as? HTTPURLResponse)?.statusCode==200, let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let access=obj["access_token"] as? String, let seconds=obj["expires_in"] as? Double else { throw URLError(.userAuthenticationRequired) }
        try save(CloudTokens(access_token:access,refresh_token:(obj["refresh_token"] as? String) ?? read()?.refresh_token,expires:Date().addingTimeInterval(seconds-60)))
    }
    private func access() async throws -> String {
        guard let t=read() else { throw URLError(.userAuthenticationRequired) }
        if t.expires>Date() { return t.access_token }
        guard let refresh=t.refresh_token else { throw URLError(.userAuthenticationRequired) }
        try await token(["grant_type":"refresh_token","refresh_token":refresh])
        guard let next=read() else { throw URLError(.userAuthenticationRequired) }; return next.access_token
    }
    private func request(_ path: String, method: String="GET", body: Data?=nil) async throws -> Data {
        guard path.hasPrefix("/"), let url=URL(string:graph+path) else { throw URLError(.badURL) }
        var req=URLRequest(url:url,timeoutInterval:60); req.httpMethod=method
        if transport==nil {
            req.setValue("Bearer " + (try await access()),forHTTPHeaderField:"Authorization")
        }
        if let body { req.httpBody=body; req.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type") }
        let (data,res): (Data,URLResponse)
        if let transport { (data,res)=try await transport(req) }
        else { (data,res)=try await URLSession.shared.data(for:req) }
        if (res as? HTTPURLResponse)?.statusCode==404 { throw URLError(.fileDoesNotExist) }
        guard let status=(res as? HTTPURLResponse)?.statusCode, (200..<300).contains(status), data.count<=55*1024*1024 else { throw URLError(.badServerResponse) }
        return data
    }
    func list() async throws -> [CloudItem] {
        struct Page: Decodable {
            var value: [CloudItem]
            var next: String?
            enum CodingKeys: String,CodingKey { case value; case next = "@odata.nextLink" }
        }
        var path="/me/drive/special/approot/children?$top=200&$select=id,name,createdDateTime"
        var items: [CloudItem]=[], pages=0
        while pages<100 {
            let data=try await request(path)
            let page=try JSONDecoder().decode(Page.self,from:data)
            items += page.value.filter {
                ($0.name.hasPrefix("LangLiCai-") && ($0.name.hasSuffix(".llbackup") || $0.name.hasSuffix(".llcloud"))) ||
                ($0.name.hasPrefix("NativeLite-") && $0.name.hasSuffix(".json"))
            }
            pages += 1
            guard let next=page.next else { break }
            guard next.hasPrefix(graph+"/") else { throw URLError(.badServerResponse) }
            guard pages<100 else { throw URLError(.badServerResponse) }
            path=String(next.dropFirst(graph.count))
        }
        return items.uniqued(by:\.id).sorted { ($0.createdDateTime ?? "") > ($1.createdDateTime ?? "") }
    }
    @discardableResult func upload(_ saved:SavedPortfolio, quotes:[String:Quote], advanced:Bool) async throws -> Int {
        let id=UUID().uuidString
        let news=NewsPreferences.decode(UserDefaults.standard.string(forKey:"newsPreferences") ?? "")
        let prefs=AndroidCloudPreferences.capture(saved,news:news)
        try prefs.validate()
        let state=try LedgerState.replay(saved.entries)
        let asset=try AndroidPortfolioAsset.encode(state:state,quotes:quotes,fx:saved.fx,advanced:advanced)
        let snapshot=try JSONEncoder().encode(NativeSnapshot.capture(saved))
        _ = try await request("/me/drive/special/approot:/NativeLite-\(id).json:/content",method:"PUT",body:snapshot)
        if !saved.entries.isEmpty {
            _ = try await request("/me/drive/special/approot:/LangLiCai-Native-\(id).llbackup:/content",method:"PUT",body:LedgerBackup.encode(saved.entries))
        }
        do {
            _ = try await request("/me/drive/special/approot:/LangLiCai-Lite-Prefs.json:/content",method:"PUT",body:JSONEncoder().encode(prefs))
        } catch {
            throw NSError(domain:"浪理财Lite",code:1,userInfo:[NSLocalizedDescriptionKey:"备份已上传，自选与新闻规则同步失败，请重试。"])
        }
        do {
            _ = try await request("/me/drive/special/approot:/portfolio-holdings-v1.json:/content",method:"PUT",body:asset)
        } catch {
            throw NSError(domain:"浪理财Lite",code:2,userInfo:[NSLocalizedDescriptionKey:"备份和设置已上传，持仓快照同步失败，请重试。"])
        }
        return await pruneOldBackups(now:Date())
    }
    func pruneOldBackups(now:Date) async -> Int {
        guard let items=try? await list() else { return 0 }
        let nativeDates=items.filter {$0.name.hasPrefix("NativeLite-") && $0.name.hasSuffix(".json")}
            .compactMap { item in CloudBackupRetention.date(item).map {(item,$0)} }
            .filter {$0.1<=now}
        let newestNative=nativeDates.max {$0.1<$1.1}?.0.id
        func remove(_ item:CloudItem) async -> Bool {
            let allowed=CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"!_-"))
            guard let id=item.id.addingPercentEncoding(withAllowedCharacters:allowed) else { return false }
            return (try? await request("/me/drive/items/\(id)",method:"DELETE")) != nil
        }
        var count=0
        for item in CloudBackupRetention.expired(items,now:now) {
            guard await remove(item) else { continue }
            count += 1
            if let name=CloudBackupRetention.pairedSnapshot(item),let newestNative,
               let paired=nativeDates.first(where:{$0.0.name==name})?.0,paired.id != newestNative {
                _=await remove(paired)
            }
        }
        return count
    }
    func downloadPreferences() async throws -> AndroidCloudPreferences {
        let bytes=try await request("/me/drive/special/approot:/LangLiCai-Lite-Prefs.json:/content")
        return try AndroidCloudPreferences.decode(bytes)
    }
    func download(_ item: CloudItem) async throws -> CloudRestore {
        let allowed=CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"!_-"))
        guard let id=item.id.addingPercentEncoding(withAllowedCharacters:allowed) else { throw URLError(.badURL) }
        let data=try await request("/me/drive/items/\(id)/content")
        if item.name.hasPrefix("NativeLite-") && item.name.hasSuffix(".json") {
            return .native(try JSONDecoder().decode(NativeSnapshot.self,from:data))
        }
        if item.name.hasSuffix(".llcloud") {
            guard BackupCipher.isEncrypted(data) else { throw BackupCipherError.damaged }
            return .encrypted(data)
        }
        return .ledger(try LedgerBackup.decode(data))
    }
}
struct SnapshotDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data=Data()) { self.data=data }
    init(configuration: ReadConfiguration) throws { data=configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}
struct SnapshotPage: View {
    @EnvironmentObject var store: PortfolioStore
    @Environment(\.dismiss) var dismiss
    @Environment(\.windowDismiss) private var windowDismiss
    @State private var importing=false
    @State private var exporting=false
    @State private var confirm=false
    @State private var incoming: NativeSnapshot?
    @State private var incomingPrefs: AndroidCloudPreferences?
    @State private var incomingLedger: [Entry]?
    @State private var document=SnapshotDocument()
    @State private var exportingPreferences=false
    @State private var status=""
    @State private var password=""
    @State private var repeated=""
    @State private var pending:Data?
    @State private var legacyLedger=false
    @State private var entering=false
    @State private var busy=false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text("本地全量备份").font(.title2.bold()); Spacer(); AndroidCloseButton { if windowDismiss.isPresented { windowDismiss() } else { dismiss() } } }
            Text("备份包含流水、自选、收藏、行情缓存和走势。请妥善保存备份密码。")
                .font(.callout).foregroundStyle(Ink.muted)
            if entering {
                SecureField("备份密码（12 至 256 个字符）",text:$password)
                    .textFieldStyle(.plain).padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
                if pending==nil {
                    SecureField("再次输入密码",text:$repeated)
                        .textFieldStyle(.plain).padding(12).background(Ink.pill,in:RoundedRectangle(cornerRadius:12))
                }
                HStack {
                    backupButton("取消") { clearPassword(); pending=nil; entering=false }
                    backupButton(pending==nil ? "加密并导出" : "解密并预览",primary:true) { process() }
                        .disabled(busy)
                }
            } else {
                backupButton("导出加密备份",primary:true) { pending=nil; entering=true; status="" }
                backupButton("导入备份") { importing=true }
                backupButton("导出自选与新闻规则（明文）") {
                    do {
                        let prefs=AndroidCloudPreferences.capture(store.data,news:NewsPreferences.decode(UserDefaults.standard.string(forKey:"newsPreferences") ?? ""))
                        document=SnapshotDocument(data:try JSONEncoder().encode(prefs))
                        exportingPreferences=true; exporting=true
                    } catch { status=error.localizedDescription }
                }
            }
            if busy { ProgressView().controlSize(.small) }
            Text(status).font(.caption).foregroundStyle(Ink.muted)
        }.padding(22).frame(maxWidth:420).disabled(busy)
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:exportingPreferences ? "LangLiCai-Lite-Prefs" : "浪理财Lite-加密全量备份") { result in
            if case .failure(let error)=result, (error as? CocoaError)?.code != .userCancelled {
                status=error.localizedDescription
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json,.data]) { result in
            do {
                let url=try result.get(), access=url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize
                guard let size, size<=80*1024*1024 else { throw LedgerError.format }
                let data=try Data(contentsOf:url)
                guard data.count<=80*1024*1024 else { throw LedgerError.format }
                incoming=nil; incomingPrefs=nil; incomingLedger=nil; legacyLedger=false
                if EncryptedNativeSnapshot.matches(data) {
                    pending=data; entering=true; status=""
                } else if BackupCipher.isEncrypted(data) {
                    pending=data; legacyLedger=true; entering=true; status=""
                } else if data.starts(with:LedgerBackup.magic) {
                    incomingLedger=try LedgerBackup.decode(data); status="流水备份"; confirm=true
                } else if let prefs=try? AndroidCloudPreferences.decode(data) {
                    incomingPrefs=prefs; status="自选与新闻规则备份"; confirm=true
                } else {
                    incoming=try JSONDecoder().decode(NativeSnapshot.self,from:data)
                    status="旧版未加密备份"; confirm=true
                }
            } catch {
                if (error as? CocoaError)?.code != .userCancelled { status=error.localizedDescription }
            }
        }
        .windowSheet(isPresented:$confirm,width:400,height:240,onDismiss:{ if !confirm { incoming=nil; incomingPrefs=nil; incomingLedger=nil } }) {
            WindowNoticeContent(title:incomingLedger != nil ? "恢复流水？" : incomingPrefs != nil ? "恢复自选与新闻规则？" : "恢复全量备份？",message:incomingLedger != nil ? "将替换本机流水，自选保持不变。替换前会自动保存流水快照。" : incomingPrefs != nil ? "将替换本机自选和新闻规则，流水保持不变。替换前会自动保存本机快照。" : "本机流水、自选、收藏和缓存将被替换。替换前会自动保存本机快照。",actions:[
                ("取消",{ confirm=false; incoming=nil; incomingPrefs=nil; incomingLedger=nil }),
                ("覆盖本机数据",{
                    do {
                        if let incomingLedger { try store.replaceEntries(incomingLedger,merge:false) }
                        else if let incomingPrefs { try store.restoreAndroidPreferences(incomingPrefs) }
                        else if let incoming { try store.restoreSnapshot(incoming) }
                        status="已恢复"; Task { await store.refresh() }
                    }
                    catch { status=error.localizedDescription }
                    incoming=nil; incomingPrefs=nil; incomingLedger=nil; confirm=false
                })])
        }
    }
    private func backupButton(_ title:String,primary:Bool=false,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(title).font(.system(size:15,weight:primary ? .bold : .medium))
                .foregroundStyle(primary ? Color(white:0.12) : Ink.text)
                .frame(maxWidth:.infinity,minHeight:44)
                .background(primary ? Color(white:0.92) : Ink.pill,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Ink.stroke,lineWidth:primary ? 0 : 0.8))
        }.buttonStyle(.plain)
    }
    private func clearPassword() { password=""; repeated="" }
    private func process() {
        guard (12...256).contains(password.utf16.count) else { status=BackupCipherError.password.localizedDescription; return }
        if pending==nil && password != repeated { status="两次输入的密码不一致"; return }
        let pass=password, encrypted=pending, legacy=legacyLedger, snapshot=NativeSnapshot.capture(store.data)
        clearPassword(); busy=true; status=""
        Task {
            do {
                if let encrypted {
                    if legacy {
                        incomingLedger=try await Task.detached { try LedgerCSV.decode(BackupCipher.open(encrypted,password:pass)) }.value
                    } else {
                        incoming=try await Task.detached { try EncryptedNativeSnapshot.decode(encrypted,password:pass) }.value
                    }
                    pending=nil; entering=false; confirm=true
                } else {
                    let data=try await Task.detached { try EncryptedNativeSnapshot.encode(snapshot,password:pass) }.value
                    document=SnapshotDocument(data:data); exportingPreferences=false; entering=false; exporting=true
                }
            } catch { status=error.localizedDescription }
            busy=false
        }
    }
}
