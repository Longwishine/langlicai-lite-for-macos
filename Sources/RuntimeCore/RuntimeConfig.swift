import Foundation

/// Android App Runtime for macOS 配置模型
/// 针对 MacBook Air M4 (Apple Silicon) 优化的沙箱参数
public struct RuntimeConfig: Codable, Sendable, Equatable {
    /// 目标应用包名与主入口
    public var targetPackage: String
    public var targetActivity: String
    public var appName: String

    /// 虚拟化硬件配置 (M4 性能调优)
    public var vm: VMProfile

    /// 显示与渲染参数
    public var display: DisplayProfile

    /// 网络模式 (直连 / Clash / 自定义代理)
    public var network: NetworkMode

    /// 热升级策略
    public var hotUpdate: HotUpdatePolicy

    public init(
        targetPackage: String = "com.langlicai.portfolio",
        targetActivity: String = "com.langlicai.portfolio.MainActivity",
        appName: String = "浪理财Lite",
        vm: VMProfile = VMProfile(),
        display: DisplayProfile = DisplayProfile(),
        network: NetworkMode = .direct,
        hotUpdate: HotUpdatePolicy = HotUpdatePolicy()
    ) {
        self.targetPackage = targetPackage
        self.targetActivity = targetActivity
        self.appName = appName
        self.vm = vm
        self.display = display
        self.network = network
        self.hotUpdate = hotUpdate
    }

    private enum CodingKeys: String, CodingKey {
        case targetPackage
        case targetActivity
        case appName
        case vm
        case display
        case network
        case hotUpdate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.targetPackage = try container.decodeIfPresent(String.self, forKey: .targetPackage) ?? "com.langlicai.portfolio"
        self.targetActivity = try container.decodeIfPresent(String.self, forKey: .targetActivity) ?? "com.langlicai.portfolio.MainActivity"
        self.appName = try container.decodeIfPresent(String.self, forKey: .appName) ?? "浪理财Lite"
        var decodedVM = try container.decodeIfPresent(VMProfile.self, forKey: .vm) ?? VMProfile()
        if decodedVM.cores < 4 {
            decodedVM.cores = 4
        }
        if decodedVM.memoryMB < 4096 {
            decodedVM.memoryMB = 4096
        }
        self.vm = decodedVM
        var decodedDisplay = try container.decodeIfPresent(DisplayProfile.self, forKey: .display) ?? DisplayProfile()
        if decodedDisplay.maxFps < 60 {
            decodedDisplay.maxFps = 60
        }
        self.display = decodedDisplay
        self.network = try container.decodeIfPresent(NetworkMode.self, forKey: .network) ?? .direct
        self.hotUpdate = try container.decodeIfPresent(HotUpdatePolicy.self, forKey: .hotUpdate) ?? HotUpdatePolicy()
    }

    public static let `default` = RuntimeConfig()
}

public struct VMProfile: Codable, Sendable, Equatable {
    /// AVD 虚拟机标识名称
    public var avdName: String
    /// 分配给虚拟机的 CPU 核心数 (推荐 4 核，流畅运行热力图、图表与视频编码)
    public var cores: Int
    /// 分配给虚拟机的内存大小 (MB，推荐 4096 MB)
    public var memoryMB: Int
    /// GPU 加速模式 (host: 直通主机 GPU，硬件加速)
    public var gpuMode: String
    /// 是否无窗口后台运行
    public var headless: Bool
    /// 快照名称 (支持 Quick Boot 快速恢复)
    public var snapshotName: String?

    public init(
        avdName: String = "LangLiCaiRuntime",
        cores: Int = 4,
        memoryMB: Int = 4096,
        gpuMode: String = "host",
        headless: Bool = true,
        snapshotName: String? = "QuickBoot"
    ) {
        self.avdName = avdName
        self.cores = cores
        self.memoryMB = memoryMB
        self.gpuMode = gpuMode
        self.headless = headless
        self.snapshotName = snapshotName
    }
}

/// 窗口缩放模式
public enum WindowScaleMode: String, Codable, Sendable, CaseIterable, Equatable {
    /// 无极自由缩放（无固定宽高比限制）
    case freeform
    /// 9:16 比例锁定
    case aspectLocked

    public var displayName: String {
        switch self {
        case .freeform: return "无极自由缩放"
        case .aspectLocked: return "9:16 比例锁定"
        }
    }

    /// 目标宽高比（width / height），freeform 时为 nil
    public var aspectRatio: Double? {
        switch self {
        case .freeform: return nil
        case .aspectLocked: return 9.0 / 16.0
        }
    }
}

/// 窗口几何尺寸与位置记忆（最小 320x320，无上限无极调节）
public struct WindowGeometry: Codable, Sendable, Equatable {
    public static let minimumWidth: Double = 320
    public static let minimumHeight: Double = 320

    public var width: Double
    public var height: Double
    public var x: Double?
    public var y: Double?

    public init(
        width: Double = 800,
        height: Double = 600,
        x: Double? = nil,
        y: Double? = nil
    ) {
        self.width = max(Self.minimumWidth, width)
        self.height = max(Self.minimumHeight, height)
        self.x = x
        self.y = y
    }

    /// 按缩放模式规范化尺寸（最小 320x320，无上限）
    public func normalized(for scaleMode: WindowScaleMode) -> WindowGeometry {
        var w = max(Self.minimumWidth, width)
        var h = max(Self.minimumHeight, height)

        if case .aspectLocked = scaleMode {
            let ratio = 9.0 / 16.0
            let minH = max(Self.minimumHeight, 568)
            let candidateH = (w / ratio).rounded()
            if candidateH >= minH {
                h = candidateH
            } else {
                h = minH
                w = (h * ratio).rounded()
            }
            if w < Self.minimumWidth {
                w = Self.minimumWidth
                h = (w / ratio).rounded()
            }
        }

        return WindowGeometry(width: w, height: h, x: x, y: y)
    }

    private enum CodingKeys: String, CodingKey {
        case width
        case height
        case x
        case y
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let w = try container.decodeIfPresent(Double.self, forKey: .width) ?? 800
        let h = try container.decodeIfPresent(Double.self, forKey: .height) ?? 600
        let x = try container.decodeIfPresent(Double.self, forKey: .x)
        let y = try container.decodeIfPresent(Double.self, forKey: .y)
        self.init(width: w, height: h, x: x, y: y)
    }
}

public struct DisplayProfile: Codable, Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var dpi: Int
    public var maxFps: Int
    public var videoBitRate: String
    public var noAudio: Bool
    public var alwaysOnTop: Bool
    public var scaleMode: WindowScaleMode
    public var windowGeometry: WindowGeometry

    public var windowWidth: Int {
        get { Int(windowGeometry.width.rounded()) }
        set { windowGeometry.width = max(WindowGeometry.minimumWidth, Double(newValue)) }
    }

    public var windowHeight: Int {
        get { Int(windowGeometry.height.rounded()) }
        set { windowGeometry.height = max(WindowGeometry.minimumHeight, Double(newValue)) }
    }

    public init(
        width: Int = 1600,
        height: Int = 1200,
        dpi: Int = 300,
        maxFps: Int = 60,
        videoBitRate: String = "8M",
        noAudio: Bool = true,
        alwaysOnTop: Bool = false,
        windowWidth: Int = 800,
        windowHeight: Int = 600,
        scaleMode: WindowScaleMode = .freeform,
        windowGeometry: WindowGeometry? = nil
    ) {
        self.width = width
        self.height = height
        self.dpi = dpi
        self.maxFps = maxFps
        self.videoBitRate = videoBitRate
        self.noAudio = noAudio
        self.alwaysOnTop = alwaysOnTop
        self.scaleMode = scaleMode
        self.windowGeometry = windowGeometry ?? WindowGeometry(
            width: Double(windowWidth),
            height: Double(windowHeight)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case width
        case height
        case dpi
        case maxFps
        case videoBitRate
        case noAudio
        case alwaysOnTop
        case scaleMode
        case windowGeometry
        case windowWidth
        case windowHeight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.width = try container.decodeIfPresent(Int.self, forKey: .width) ?? 1600
        self.height = try container.decodeIfPresent(Int.self, forKey: .height) ?? 1200
        self.dpi = try container.decodeIfPresent(Int.self, forKey: .dpi) ?? 300
        self.maxFps = try container.decodeIfPresent(Int.self, forKey: .maxFps) ?? 30
        self.videoBitRate = try container.decodeIfPresent(String.self, forKey: .videoBitRate) ?? "8M"
        self.noAudio = try container.decodeIfPresent(Bool.self, forKey: .noAudio) ?? true
        self.alwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
        self.scaleMode = try container.decodeIfPresent(WindowScaleMode.self, forKey: .scaleMode) ?? .freeform

        if let geometry = try container.decodeIfPresent(WindowGeometry.self, forKey: .windowGeometry) {
            self.windowGeometry = geometry
        } else {
            let legacyW = try container.decodeIfPresent(Int.self, forKey: .windowWidth) ?? 800
            let legacyH = try container.decodeIfPresent(Int.self, forKey: .windowHeight) ?? 600
            self.windowGeometry = WindowGeometry(width: Double(legacyW), height: Double(legacyH))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(width, forKey: .width)
        try container.encode(height, forKey: .height)
        try container.encode(dpi, forKey: .dpi)
        try container.encode(maxFps, forKey: .maxFps)
        try container.encode(videoBitRate, forKey: .videoBitRate)
        try container.encode(noAudio, forKey: .noAudio)
        try container.encode(alwaysOnTop, forKey: .alwaysOnTop)
        try container.encode(scaleMode, forKey: .scaleMode)
        try container.encode(windowGeometry, forKey: .windowGeometry)
        try container.encode(windowWidth, forKey: .windowWidth)
        try container.encode(windowHeight, forKey: .windowHeight)
    }
}

/// 热更新下载通道
public enum HotUpdateChannel: String, Codable, Sendable, CaseIterable, Equatable {
    /// 直连 GitHub Releases
    case direct
    /// 通过本地 Clash / Mihomo 代理通道下载
    case clash

    public var displayName: String {
        switch self {
        case .direct: return "直连通道 (Direct)"
        case .clash: return "Clash 代理通道"
        }
    }
}

/// 浪理财热升级策略配置
public struct HotUpdatePolicy: Codable, Sendable, Equatable {
    public static let defaultManifestURL = URL(
        string: "https://github.com/Longwishine/langlicai-lite-releases/releases/latest/download/latest.json"
    )!

    /// 启动时自动检查 GitHub 最新版本
    public var autoCheckOnLaunch: Bool
    /// 预授权应用内 .llpatch 增量热升级（REQUEST_INSTALL_PACKAGES）
    public var allowInAppOverlayUpdate: Bool
    /// 下载通道 (direct / clash)
    public var downloadChannel: HotUpdateChannel
    /// 版本清单地址
    public var releaseManifestURL: URL

    public init(
        autoCheckOnLaunch: Bool = true,
        allowInAppOverlayUpdate: Bool = true,
        downloadChannel: HotUpdateChannel = .direct,
        releaseManifestURL: URL = HotUpdatePolicy.defaultManifestURL
    ) {
        self.autoCheckOnLaunch = autoCheckOnLaunch
        self.allowInAppOverlayUpdate = allowInAppOverlayUpdate
        self.downloadChannel = downloadChannel
        self.releaseManifestURL = releaseManifestURL
    }

    private enum CodingKeys: String, CodingKey {
        case autoCheckOnLaunch
        case allowInAppOverlayUpdate
        case downloadChannel
        case releaseManifestURL
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.autoCheckOnLaunch = try container.decodeIfPresent(Bool.self, forKey: .autoCheckOnLaunch) ?? true
        self.allowInAppOverlayUpdate = try container.decodeIfPresent(Bool.self, forKey: .allowInAppOverlayUpdate) ?? true
        self.downloadChannel = try container.decodeIfPresent(HotUpdateChannel.self, forKey: .downloadChannel) ?? .direct
        self.releaseManifestURL = try container.decodeIfPresent(URL.self, forKey: .releaseManifestURL) ?? Self.defaultManifestURL
    }
}

public enum NetworkMode: Codable, Sendable, Equatable {
    /// 虚拟网络 NAT 直连互联网
    case direct
    /// 接入 macOS 宿主上的 Clash / Mihomo 代理 (10.0.2.2 为宿主回环 IP)
    case clash(port: Int)
    /// 自定义代理主机与端口
    case custom(host: String, port: Int)

    public var isProxyEnabled: Bool {
        switch self {
        case .direct: return false
        case .clash, .custom: return true
        }
    }

    public var proxyAddress: (host: String, port: Int)? {
        switch self {
        case .direct: return nil
        case .clash(let port): return ("10.0.2.2", port)
        case .custom(let host, let port): return (host, port)
        }
    }

    public var description: String {
        switch self {
        case .direct: return "直连网络 (NAT)"
        case .clash(let port): return "Clash 代理 (10.0.2.2:\(port))"
        case .custom(let host, let port): return "代理 (\(host):\(port))"
        }
    }
}
