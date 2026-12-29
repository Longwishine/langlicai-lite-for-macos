import Foundation
import LedgerCore
import Security

actor OneDriveClient {
    struct SignIn: Decodable, Sendable {
        let deviceCode: String
        let userCode: String
        let verificationUri: URL
        let expiresIn: Int
        let interval: Int
    }

    struct Backup: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let createdDateTime: String?
        private let file: [String: String]?
        var isBackup: Bool { file != nil && name.hasPrefix("LangLiCai-") && name.hasSuffix(".llbackup") }

        enum CodingKeys: String, CodingKey { case id, name, createdDateTime, file }
        init(from decoder: Decoder) throws {
            let row = try decoder.container(keyedBy: CodingKeys.self)
            id = try row.decode(String.self, forKey: .id)
            name = try row.decode(String.self, forKey: .name)
            createdDateTime = try row.decodeIfPresent(String.self, forKey: .createdDateTime)
            file = row.contains(.file) && ((try? row.decodeNil(forKey: .file)) == false) ? [:] : nil
        }
    }

    private struct Token: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let error: String?
    }

    private struct Folder: Decodable { let id: String }
    private struct Page: Decodable {
        let value: [Backup]
        let next: URL?
        enum CodingKeys: String, CodingKey { case value; case next = "@odata.nextLink" }
    }

    enum Failure: LocalizedError {
        case invalidClient, signInRequired, accessDenied, invalidResponse, service(Int), storage
        var errorDescription: String? {
            switch self {
            case .invalidClient: return "请输入已启用公共客户端流程的 Microsoft 应用 ID。"
            case .signInRequired: return "请先登录 OneDrive。"
            case .accessDenied: return "授权未完成，请确认应用注册和 OneDrive 权限。"
            case .invalidResponse: return "OneDrive 响应无效或超过大小限制。"
            case .service(let code): return "OneDrive 请求失败（HTTP \(code)）。"
            case .storage: return "无法保存 OneDrive 登录状态。"
            }
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    private let graph = "https://graph.microsoft.com/v1.0"
    private let authority = "https://login.microsoftonline.com/consumers/oauth2/v2.0"
    private let scope = "Files.ReadWrite.AppFolder offline_access"
    private var credentials: (client: String, token: String, expiration: Date)?

    func begin(client: String) async throws -> SignIn {
        try validate(client)
        let (data, response) = try await form("devicecode", ["client_id": client, "scope": scope])
        guard response.statusCode == 200 else { throw Failure.accessDenied }
        let signIn = try decoder().decode(SignIn.self, from: data)
        guard signIn.verificationUri.scheme == "https",
              ["microsoft.com", "www.microsoft.com", "login.microsoftonline.com", "aka.ms"].contains(signIn.verificationUri.host ?? ""),
              signIn.interval > 0, signIn.expiresIn > 0 else { throw Failure.invalidResponse }
        return signIn
    }

    func complete(_ signIn: SignIn, client: String) async throws {
        let end = Date.now.addingTimeInterval(Double(signIn.expiresIn))
        var delay = signIn.interval
        while Date.now < end {
            try await Task.sleep(for: .seconds(delay))
            let (data, _) = try await form("token", [
                "client_id": client, "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                "device_code": signIn.deviceCode
            ])
            let token = try decoder().decode(Token.self, from: data)
            if token.accessToken != nil {
                try accept(token, client: client)
                return
            }
            switch token.error {
            case "authorization_pending": continue
            case "slow_down": delay += 5
            default: throw Failure.accessDenied
            }
        }
        throw Failure.accessDenied
    }

    func list(client: String) async throws -> [Backup] {
        let token = try await access(client)
        let folder = try await folderPath(token)
        var next = URL(string: folder + "/children?$top=200&$select=id,name,createdDateTime,file")
        var items: [String: Backup] = [:]
        var pages = 0
        while let url = next {
            guard pages < 100, url.host == "graph.microsoft.com", url.scheme == "https",
                  url.user == nil, url.password == nil else { throw Failure.invalidResponse }
            let data = try await graphData(url.absoluteString, token: token)
            let page = try JSONDecoder().decode(Page.self, from: data)
            for item in page.value where item.isBackup { items[item.id] = item }
            next = page.next
            pages += 1
        }
        return items.values.sorted { ($0.createdDateTime ?? "") > ($1.createdDateTime ?? "") }
    }

    func upload(_ entries: [Entry], client: String) async throws {
        let snapshot = try LedgerBackup.encode(entries)
        let token = try await access(client)
        let folder = try await folderPath(token)
        let name = "LangLiCai-Lite-macOS-" + UUID().uuidString + ".llbackup"
        _ = try await graphData(folder + ":/" + name + ":/content", token: token,
                                method: "PUT", body: snapshot, contentType: "application/octet-stream")
    }

    func publish(_ ledger: Ledger, extended: Bool, client: String) async throws {
        let token = try await access(client)
        let folder = try await folderPath(token)
        let positions = ledger.positions.values.sorted { $0.symbol < $1.symbol }.map { position -> [String: Any] in
            let market = position.currency == .USD ? "US" : position.currency == .HKD ? "HK" : "CN"
            return ["market": market, "symbol": position.symbol, "quoteCurrency": position.currency.rawValue,
                    "quantity": position.shares.description,
                    "tencentQuoteCode": TencentQuotes.vendorCode(position.symbol).map { $0 as Any } ?? NSNull()]
        }
        let cash = Currency.allCases.compactMap { currency -> [String: String]? in
            ledger.cash[currency].map { ["currency": currency.rawValue, "amount": $0.description] }
        }
        let payload: [String: Any] = [
            "schemaVersion": 1, "kind": "stockAccountHoldings", "capturedAt": ISO8601DateFormatter().string(from: .now),
            "quoteMode": extended ? "extended" : "regular", "positions": positions, "cash": cash,
            "referenceValuation": NSNull()
        ]
        _ = try await graphData(folder + ":/portfolio-holdings-v1.json:/content", token: token,
                                method: "PUT", body: JSONSerialization.data(withJSONObject: payload),
                                contentType: "application/json")
    }

    func download(_ item: Backup, client: String) async throws -> [Entry] {
        let token = try await access(client)
        var url = try securedURL(graph + "/me/drive/items/" + path(item.id) + "/content")
        var request = URLRequest(url: url, timeoutInterval: 40)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        for _ in 0..<5 {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
            if [301, 302, 303, 307, 308].contains(http.statusCode), let address = http.value(forHTTPHeaderField: "Location") {
                url = try securedURL(address)
                request = URLRequest(url: url, timeoutInterval: 40)
                continue
            }
            guard http.statusCode == 200 else { throw Failure.service(http.statusCode) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < LedgerBackup.maximumBytes else { throw Failure.invalidResponse }
                data.append(byte)
            }
            return try LedgerBackup.decode(data)
        }
        throw Failure.invalidResponse
    }

    func signOut(client: String) throws {
        credentials = nil
        let status = SecItemDelete(keychain(client) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.storage }
    }

    private func folderPath(_ token: String) async throws -> String {
        let data = try await graphData(graph + "/me/drive/special/approot", token: token)
        let folder = try JSONDecoder().decode(Folder.self, from: data)
        return graph + "/me/drive/items/" + path(folder.id)
    }

    private func graphData(_ address: String, token: String, method: String = "GET",
                           body: Data? = nil, contentType: String? = nil) async throws -> Data {
        let url = try securedURL(address)
        guard url.host == "graph.microsoft.com" else { throw Failure.invalidResponse }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw Failure.service(http.statusCode) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_097_152 else { throw Failure.invalidResponse }
            data.append(byte)
        }
        return data
    }

    private func access(_ client: String) async throws -> String {
        try validate(client)
        if let current = credentials, current.client == client, current.expiration > .now { return current.token }
        var lookup = keychain(client)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let refresh = String(data: data, encoding: .utf8) else {
            throw Failure.signInRequired
        }
        let (response, http) = try await form("token", [
            "client_id": client, "grant_type": "refresh_token", "refresh_token": refresh, "scope": scope
        ])
        guard http.statusCode == 200 else { throw Failure.signInRequired }
        let token = try decoder().decode(Token.self, from: response)
        try accept(token, client: client)
        guard let access = token.accessToken else { throw Failure.signInRequired }
        return access
    }

    private func accept(_ token: Token, client: String) throws {
        guard let access = token.accessToken, !access.isEmpty else { throw Failure.signInRequired }
        if let refresh = token.refreshToken {
            let query = keychain(client)
            let attributes = [kSecValueData as String: Data(refresh.utf8)]
            var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(attributes) { _, value in value } as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw Failure.storage }
        }
        credentials = (client, access, .now.addingTimeInterval(Double(max(0, (token.expiresIn ?? 0) - 60))))
    }

    private func form(_ route: String, _ fields: [String: String]) async throws -> (Data, HTTPURLResponse) {
        let url = try securedURL(authority + "/" + route)
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { path($0.key) + "=" + path($0.value) }.joined(separator: "&").utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, data.count < 262_144 else { throw Failure.invalidResponse }
        return (data, http)
    }

    private func securedURL(_ address: String) throws -> URL {
        guard let url = URL(string: address), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { throw Failure.invalidResponse }
        return url
    }

    private func validate(_ client: String) throws {
        guard UUID(uuidString: client) != nil else { throw Failure.invalidClient }
    }

    private func keychain(_ client: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.longwishine.langlicai.lite.macos.OneDrive",
         kSecAttrAccount as String: client.lowercased()]
    }

    private func path(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
