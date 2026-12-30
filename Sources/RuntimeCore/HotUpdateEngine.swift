import Foundation
#if canImport(CFNetwork)
import CFNetwork
#endif

/// 已安装的浪理财 Android 应用版本信息
public struct InstalledAppVersion: Codable, Sendable, Equatable {
    public let versionCode: Int
    public let versionName: String

    public init(versionCode: Int, versionName: String) {
        self.versionCode = versionCode
        self.versionName = versionName
    }
}

/// 历史版本更新日志条目
public struct ReleaseHistoryEntry: Codable, Sendable, Equatable {
    public let version: String
    public let notes: [String]

    public init(version: String, notes: [String]) {
        self.version = version
        self.notes = notes
    }
}

/// `.llpatch` 增量热更新补丁元数据
public struct PatchInfo: Codable, Sendable, Equatable {
    public let name: String
    public let from: String
    public let to: String
    public let tag: String
    public let size: Int
    public let url: URL
    public let notes: [String]?

    public init(
        name: String,
        from: String,
        to: String,
        tag: String,
        size: Int,
        url: URL,
        notes: [String]? = nil
    ) {
        self.name = name
        self.from = from
        self.to = to
        self.tag = tag
        self.size = size
        self.url = url
        self.notes = notes
    }
}

/// GitHub Releases `latest.json` 清单模型
public struct ReleaseInfo: Codable, Sendable, Equatable {
    public let latest: String
    public let tag: String
    public let notes: [String]
    public let history: [ReleaseHistoryEntry]
    public let patches: [PatchInfo]

    public init(
        latest: String,
        tag: String,
        notes: [String],
        history: [ReleaseHistoryEntry] = [],
        patches: [PatchInfo] = []
    ) {
        self.latest = latest
        self.tag = tag
        self.notes = notes
        self.history = history
        self.patches = patches
    }

    /// 对应版本的官方全量 APK 下载地址
    public var apkURL: URL {
        URL(string: "https://github.com/Longwishine/langlicai-lite-releases/releases/download/\(tag)/langlicai-lite-\(latest).apk")!
    }

    /// 查找从指定已安装版本直达最新版的 `.llpatch` 增量补丁
    public func patch(from installedVersion: String) -> PatchInfo? {
        patches.first { $0.from == installedVersion && $0.to == latest }
    }

    private enum CodingKeys: String, CodingKey {
        case latest
        case tag
        case notes
        case history
        case patches
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.latest = try container.decode(String.self, forKey: .latest)
        self.tag = try container.decode(String.self, forKey: .tag)
        self.notes = try container.decodeIfPresent([String].self, forKey: .notes) ?? []
        self.history = try container.decodeIfPresent([ReleaseHistoryEntry].self, forKey: .history) ?? []
        self.patches = try container.decodeIfPresent([PatchInfo].self, forKey: .patches) ?? []
    }
}

/// 热升级引擎错误
public enum HotUpdateError: Error, LocalizedError, Sendable, Equatable {
    case permissionGrantFailed(String)
    case versionQueryFailed(String)
    case networkError(String)
    case invalidManifest(String)
    case apkDownloadFailed(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionGrantFailed(let detail):
            return "预授权应用内热更新权限失败: \(detail)"
        case .versionQueryFailed(let detail):
            return "查询沙箱内应用版本失败: \(detail)"
        case .networkError(let detail):
            return "拉取更新清单失败: \(detail)"
        case .invalidManifest(let detail):
            return "解析 latest.json 失败: \(detail)"
        case .apkDownloadFailed(let detail):
            return "下载 APK 失败: \(detail)"
        case .installFailed(let detail):
            return "静默覆盖安装 APK 失败: \(detail)"
        }
    }
}

/// 浪理财热升级引擎（完整兼容应用内 `.llpatch` 增量热升级与宿主静默覆盖升级）
public enum HotUpdateEngine {
    public static let defaultPackageName = "com.langlicai.portfolio"

    /// a) 预授权 `REQUEST_INSTALL_PACKAGES`，避免应用内 `.llpatch` 热升级首次弹出系统设置阻断
    public static func ensureInAppHotUpdatePermission(
        adbPath: String,
        serial: String? = nil,
        package: String = defaultPackageName,
        environment: [String: String]? = nil
    ) async throws {
        let args = EmulatorController.adbArguments(
            serial: serial,
            command: ["shell", "appops", "set", package, "REQUEST_INSTALL_PACKAGES", "allow"]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 15)
        guard result.succeeded else {
            throw HotUpdateError.permissionGrantFailed(
                result.stderr.isEmpty ? "exitCode=\(result.exitCode)" : result.stderr
            )
        }
        RuntimeLog.info(RuntimeLog.deployer, "Granted REQUEST_INSTALL_PACKAGES for \(package)")
    }

    /// b) 查询沙箱内已安装浪理财版本 (`dumpsys package`)
    public static func queryInstalledVersion(
        adbPath: String,
        serial: String? = nil,
        package: String = defaultPackageName,
        environment: [String: String]? = nil
    ) async throws -> InstalledAppVersion? {
        let args = EmulatorController.adbArguments(
            serial: serial,
            command: ["shell", "dumpsys", "package", package]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 15)
        guard result.succeeded else {
            throw HotUpdateError.versionQueryFailed(
                result.stderr.isEmpty ? "exitCode=\(result.exitCode)" : result.stderr
            )
        }
        return parseInstalledVersion(from: result.stdout)
    }

    /// 从 `dumpsys package` 输出中提取 `versionCode` 和 `versionName`
    public static func parseInstalledVersion(from dumpsysOutput: String) -> InstalledAppVersion? {
        var versionCode: Int?
        var versionName: String?

        for rawLine in dumpsysOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if versionCode == nil, let range = line.range(of: "versionCode=") {
                let tail = line[range.upperBound...]
                let digits = tail.prefix(while: { $0.isNumber })
                if let parsed = Int(digits) {
                    versionCode = parsed
                }
            }
            if versionName == nil, let range = line.range(of: "versionName=") {
                let tail = line[range.upperBound...]
                let value = tail.prefix(while: { !$0.isWhitespace })
                if !value.isEmpty {
                    versionName = String(value)
                }
            }
            if versionCode != nil && versionName != nil {
                break
            }
        }

        guard let versionCode, let versionName else {
            return nil
        }
        return InstalledAppVersion(versionCode: versionCode, versionName: versionName)
    }

    /// c) 从 GitHub Releases 获取 `latest.json` 最新版本信息与更新日志
    public static func fetchLatestReleaseInfo(
        manifestURL: URL = HotUpdatePolicy.defaultManifestURL,
        proxy: (host: String, port: Int)? = nil,
        session: URLSession? = nil
    ) async throws -> ReleaseInfo {
        let activeSession = session ?? makeURLSession(proxy: proxy, timeout: 20)
        var request = URLRequest(url: manifestURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await activeSession.data(for: request)
        } catch {
            throw HotUpdateError.networkError(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HotUpdateError.networkError("HTTP \(http.statusCode)")
        }

        return try decodeReleaseInfo(from: data)
    }

    /// 解码 `latest.json` 数据
    public static func decodeReleaseInfo(from data: Data) throws -> ReleaseInfo {
        do {
            return try JSONDecoder().decode(ReleaseInfo.self, from: data)
        } catch {
            throw HotUpdateError.invalidManifest(error.localizedDescription)
        }
    }

    /// d) 宿主静默覆盖升级：下载 APK 并执行 `adb install -r -d` 保留 SQLite 账本与登录态
    public static func performHostSilentUpgrade(
        adbPath: String,
        serial: String? = nil,
        apkURL: URL,
        package: String = defaultPackageName,
        ensureHotUpdatePermission: Bool = true,
        proxy: (host: String, port: Int)? = nil,
        session: URLSession? = nil,
        environment: [String: String]? = nil
    ) async throws {
        let activeSession = session ?? makeURLSession(proxy: proxy, timeout: 120)

        let tempFileURL: URL
        let response: URLResponse
        do {
            (tempFileURL, response) = try await activeSession.download(from: apkURL)
        } catch {
            throw HotUpdateError.apkDownloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: tempFileURL)
            throw HotUpdateError.apkDownloadFailed("HTTP \(http.statusCode)")
        }

        let stagedAPK = FileManager.default.temporaryDirectory
            .appendingPathComponent("langlicai-upgrade-\(UUID().uuidString).apk")

        do {
            if FileManager.default.fileExists(atPath: stagedAPK.path) {
                try FileManager.default.removeItem(at: stagedAPK)
            }
            try FileManager.default.moveItem(at: tempFileURL, to: stagedAPK)
        } catch {
            try? FileManager.default.removeItem(at: tempFileURL)
            throw HotUpdateError.apkDownloadFailed("暂存 APK 失败: \(error.localizedDescription)")
        }

        defer {
            try? FileManager.default.removeItem(at: stagedAPK)
        }

        let args = EmulatorController.adbArguments(
            serial: serial,
            command: ["install", "-r", "-d", stagedAPK.path]
        )
        let result = try await ProcessRunner.run(executable: adbPath, arguments: args, environment: environment, timeout: 120)
        guard result.succeeded else {
            let detail = result.stderr.isEmpty ? result.stdout : result.stderr
            throw HotUpdateError.installFailed(detail)
        }

        if ensureHotUpdatePermission {
            try await ensureInAppHotUpdatePermission(adbPath: adbPath, serial: serial, package: package, environment: environment)
        }
        RuntimeLog.info(RuntimeLog.deployer, "Silent upgrade completed from \(apkURL.lastPathComponent)")
    }

    /// 判断远端最新版本是否高于本地已安装版本
    public static func isUpdateAvailable(installed: InstalledAppVersion?, latest: ReleaseInfo) -> Bool {
        guard let installed else { return true }
        return compareVersions(installed.versionName, latest.latest) == .orderedAscending
    }

    /// 版本号比较（支持 `1.3.12fix2`、`1.3.9-r6`、`1.3.13` 等浪理财版本格式）
    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }

        let leftTokens = tokenizeVersion(lhs)
        let rightTokens = tokenizeVersion(rhs)
        let maxCount = max(leftTokens.count, rightTokens.count)

        for index in 0..<maxCount {
            let left = index < leftTokens.count ? leftTokens[index] : .number(0)
            let right = index < rightTokens.count ? rightTokens[index] : .number(0)

            switch (left, right) {
            case (.number(let l), .number(let r)):
                if l != r { return l < r ? .orderedAscending : .orderedDescending }
            case (.suffix(let l), .suffix(let r)):
                if l != r { return l < r ? .orderedAscending : .orderedDescending }
            case (.number, .suffix):
                // 带后缀（如 1.3.12fix）高于无后缀同数字前缀（1.3.12）
                return .orderedAscending
            case (.suffix, .number):
                return .orderedDescending
            }
        }

        return .orderedSame
    }

    private enum VersionToken {
        case number(Int)
        case suffix(String)
    }

    private static func tokenizeVersion(_ version: String) -> [VersionToken] {
        var tokens: [VersionToken] = []
        var currentDigits = ""
        var currentLetters = ""

        func flushDigits() {
            if let num = Int(currentDigits) {
                tokens.append(.number(num))
            }
            currentDigits.removeAll(keepingCapacity: true)
        }

        func flushLetters() {
            if !currentLetters.isEmpty {
                tokens.append(.suffix(currentLetters.lowercased()))
                currentLetters.removeAll(keepingCapacity: true)
            }
        }

        for char in version {
            if char.isNumber {
                flushLetters()
                currentDigits.append(char)
            } else if char.isLetter {
                flushDigits()
                currentLetters.append(char)
            } else {
                flushDigits()
                flushLetters()
            }
        }
        flushDigits()
        flushLetters()
        return tokens
    }

    private static func makeURLSession(
        proxy: (host: String, port: Int)?,
        timeout: TimeInterval
    ) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = max(timeout, 120)

        #if os(macOS)
        if let proxy {
            let proxyHost = proxy.host == "10.0.2.2" ? "127.0.0.1" : proxy.host
            configuration.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 1,
                kCFNetworkProxiesHTTPProxy as String: proxyHost,
                kCFNetworkProxiesHTTPPort as String: proxy.port,
                kCFNetworkProxiesHTTPSEnable as String: 1,
                kCFNetworkProxiesHTTPSProxy as String: proxyHost,
                kCFNetworkProxiesHTTPSPort as String: proxy.port
            ]
        }
        #endif

        return URLSession(configuration: configuration)
    }
}
