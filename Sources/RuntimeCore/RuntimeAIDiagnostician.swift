import Foundation

/// AI 诊断上下文快照（包含日志、工具链、运行配置与生命周期状态）
public struct RuntimeDiagnosticContext: Sendable, Equatable {
    public let lifecycleDescription: String
    public let statusMessage: String
    public let toolchain: ToolchainSnapshot
    public let config: RuntimeConfig
    public let recentLogs: [String]
    public let userQuestion: String?

    public struct ToolchainSnapshot: Sendable, Equatable {
        public let isArm64Host: Bool
        public let hasHypervisorSupport: Bool
        public let adbPath: String?
        public let emulatorPath: String?
        public let scrcpyPath: String?
        public let existingAVDs: [String]

        public init(from status: ToolchainStatus) {
            self.isArm64Host = status.isArm64Host
            self.hasHypervisorSupport = status.hasHypervisorSupport
            self.adbPath = status.adbPath
            self.emulatorPath = status.emulatorPath
            self.scrcpyPath = status.scrcpyPath
            self.existingAVDs = status.existingAVDs
        }

        public init(
            isArm64Host: Bool,
            hasHypervisorSupport: Bool,
            adbPath: String?,
            emulatorPath: String?,
            scrcpyPath: String?,
            existingAVDs: [String]
        ) {
            self.isArm64Host = isArm64Host
            self.hasHypervisorSupport = hasHypervisorSupport
            self.adbPath = adbPath
            self.emulatorPath = emulatorPath
            self.scrcpyPath = scrcpyPath
            self.existingAVDs = existingAVDs
        }
    }

    public init(
        lifecycleDescription: String,
        statusMessage: String,
        toolchain: ToolchainSnapshot,
        config: RuntimeConfig,
        recentLogs: [String],
        userQuestion: String? = nil
    ) {
        self.lifecycleDescription = lifecycleDescription
        self.statusMessage = statusMessage
        self.toolchain = toolchain
        self.config = config
        self.recentLogs = recentLogs
        self.userQuestion = userQuestion
    }
}

/// AI 诊断报告结果
public struct RuntimeDiagnosisReport: Sendable, Equatable {
    public let summary: String
    public let model: String
    public let createdAt: Date
    public let promptTokens: Int?
    public let completionTokens: Int?

    public init(
        summary: String,
        model: String,
        createdAt: Date = Date(),
        promptTokens: Int? = nil,
        completionTokens: Int? = nil
    ) {
        self.summary = summary
        self.model = model
        self.createdAt = createdAt
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
    }
}

/// AI 诊断错误
public enum RuntimeAIDiagnosisError: Error, LocalizedError, Sendable, Equatable {
    case missingAPIKey
    case invalidEndpoint(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先配置你的 DeepSeek API Key。"
        case .invalidEndpoint(let url):
            return "无效的 DeepSeek API 地址: \(url)"
        case .httpError(let code, let message):
            if code == 401 {
                return "DeepSeek API Key 无效或已过期 (HTTP 401)。"
            }
            if code == 402 {
                return "DeepSeek 账户余额不足 (HTTP 402)。"
            }
            if code == 429 {
                return "DeepSeek 请求过于频繁或额度受限 (HTTP 429)。"
            }
            return "DeepSeek 请求失败 (HTTP \(code)): \(message)"
        case .emptyResponse:
            return "DeepSeek 未返回诊断内容。"
        case .decodingFailed(let detail):
            return "解析 DeepSeek 响应失败: \(detail)"
        }
    }
}

/// DeepSeek AI 日志与运行时故障诊断引擎
public enum RuntimeAIDiagnostician {
    public static let defaultEndpoint = "https://api.deepseek.com/chat/completions"
    public static let defaultModel = "deepseek-chat"

    /// 构建包含项目架构知识与故障排查规则的 System Prompt
    public static func buildSystemPrompt() -> String {
        """
        你是「浪理财Lite for macOS (Android App Runtime)」的内置系统级技术诊断专家。
        请根据用户提供的控制台日志、工具链状态和运行时配置，用简洁、精准、可执行的中文给出故障定位与修复建议。

        【项目架构背景】
        1. 技术路线：SwiftUI + AppKit 外壳 + Apple Silicon Hypervisor.framework (ARM64 Android 14 Emulator, 2核/2048MB/-gpu host) + ADB + scrcpy。
        2. 目标应用：com.langlicai.portfolio（浪理财 Lite 官方 APK），支持应用内 .llpatch 增量热升级（通过 adb shell appops set REQUEST_INSTALL_PACKAGES allow 预授权）与宿主 adb install -r -d 静默覆盖升级。
        3. 初始化脚本 (scripts/setup-runtime.sh)：
           - 通过 Homebrew 安装 android-platform-tools (adb)、scrcpy、android-commandlinetools (sdkmanager/avdmanager)、openjdk@17（sdkmanager 依赖 Java）。
           - 通过 sdkmanager 下载 system-images;android-34;google_apis;arm64-v8a (~1.5GB) 并创建 AVD LangLiCaiRuntime。
           - 支持 --proxy <host:port>，同时配置 http_proxy/https_proxy 与 sdkmanager --proxy=http --proxy_host=... --proxy_port=...。
        4. 网络代理：模拟器内通过 -http-proxy http://10.0.2.2:<port> 访问宿主 Mac 上的 Clash/Mihomo 代理；宿主机脚本初始化则使用 127.0.0.1:<port>。
        5. 显示与无极窗口：scrcpy 使用 --new-display=<w>x<h>/<dpi> --start-app=com.langlicai.portfolio --no-vd-system-decorations --max-fps=60，并支持窗口无极缩放。

        【常见故障排查指南】
        - Unable to locate a Java Runtime / JAVA_HOME：缺少 JDK 17+，需 brew install openjdk@17。
        - sdkmanager 卡在下载或 Connection timed out：未开启 Clash 代理或未传 --proxy_host/--proxy_port；可在面板切换至 Clash 代理模式后重试。
        - AVD 创建失败 / No system image：android-34;google_apis;arm64-v8a 未下载完成或 licenses 未同意。
        - adb device offline / wait-for-device 超时：模拟器首次冷启动较慢，或残留旧 qemu 进程锁住 AVD，可先停止沙箱再重启或清理 ~/.android/avd/*.lock。
        - scrcpy 无法连接或黑屏：确认 adb devices 已识别 emulator-5554 且 sys.boot_completed=1；检查 scrcpy 版本与 macOS 本地网络/辅助功能权限。

        【输出格式要求】
        1. **问题定位**：一句话指出最可能的根因。
        2. **原因分析**：结合日志关键行解释为什么发生。
        3. **解决步骤**：给出 1~3 条最直接的可执行操作或终端命令（用 ```bash 代码块包裹）。
        """
    }

    /// 构建包含运行时上下文与日志的 User Prompt
    public static func buildUserPrompt(context: RuntimeDiagnosticContext, maxLogLines: Int = 120) -> String {
        let logs = context.recentLogs.suffix(maxLogLines).joined(separator: "\n")
        let avds = context.toolchain.existingAVDs.isEmpty ? "无" : context.toolchain.existingAVDs.joined(separator: ", ")
        let question = (context.userQuestion?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "请分析当前运行状态与最近日志，指出是否存在异常、卡顿原因或需要修复的问题。"

        return """
        【当前运行状态】
        - 生命周期：\(context.lifecycleDescription)
        - 状态提示：\(context.statusMessage)

        【宿主环境与工具链】
        - ARM64 宿主 (M系列)：\(context.toolchain.isArm64Host ? "是" : "否")
        - Hypervisor 支持：\(context.toolchain.hasHypervisorSupport ? "是" : "否")
        - adb：\(context.toolchain.adbPath ?? "未找到")
        - emulator：\(context.toolchain.emulatorPath ?? "未找到")
        - scrcpy：\(context.toolchain.scrcpyPath ?? "未找到")
        - 已存在 AVD：\(avds)

        【运行时配置】
        - 目标包名：\(context.config.targetPackage)
        - AVD 名称：\(context.config.vm.avdName)（\(context.config.vm.cores) 核 / \(context.config.vm.memoryMB) MB / GPU=\(context.config.vm.gpuMode)）
        - 网络模式：\(context.config.network.description)
        - 窗口模式：\(context.config.display.scaleMode.displayName)（\(context.config.display.windowGeometry.width)x\(context.config.display.windowGeometry.height)）

        【最近控制台日志（最多 \(maxLogLines) 行）】
        ```text
        \(logs.isEmpty ? "(暂无日志)" : logs)
        ```

        【用户问题】
        \(question)
        """
    }

    /// 构造 DeepSeek Chat Completions 请求体
    public static func makeRequestBody(
        context: RuntimeDiagnosticContext,
        model: String = defaultModel
    ) throws -> Data {
        let payload = ChatCompletionRequest(
            model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultModel : model,
            messages: [
                .init(role: "system", content: buildSystemPrompt()),
                .init(role: "user", content: buildUserPrompt(context: context))
            ],
            temperature: 0.2,
            maxTokens: 1600,
            stream: false
        )
        return try JSONEncoder().encode(payload)
    }

    /// 解析 DeepSeek Chat Completions 响应
    public static func parseResponse(data: Data, defaultModel: String = defaultModel) throws -> RuntimeDiagnosisReport {
        let decoded: ChatCompletionResponse
        do {
            decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        } catch {
            throw RuntimeAIDiagnosisError.decodingFailed(error.localizedDescription)
        }

        guard let content = decoded.choices.first?.message.content?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw RuntimeAIDiagnosisError.emptyResponse
        }

        return RuntimeDiagnosisReport(
            summary: content,
            model: decoded.model ?? defaultModel,
            promptTokens: decoded.usage?.promptTokens,
            completionTokens: decoded.usage?.completionTokens
        )
    }

    /// 调用 DeepSeek API 进行实时日志诊断
    public static func diagnose(
        apiKey: String,
        context: RuntimeDiagnosticContext,
        model: String = defaultModel,
        endpoint: String = defaultEndpoint,
        session: URLSession = .shared
    ) async throws -> RuntimeDiagnosisReport {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw RuntimeAIDiagnosisError.missingAPIKey
        }
        guard let url = URL(string: endpoint), url.scheme == "https" || url.scheme == "http" else {
            throw RuntimeAIDiagnosisError.invalidEndpoint(endpoint)
        }

        var request = URLRequest(url: url, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try makeRequestBody(context: context, model: model)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw RuntimeAIDiagnosisError.emptyResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let errorMessage = extractAPIErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw RuntimeAIDiagnosisError.httpError(statusCode: httpResponse.statusCode, message: errorMessage)
        }

        return try parseResponse(data: data, defaultModel: model)
    }

    private static func extractAPIErrorMessage(from data: Data) -> String? {
        if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data),
           let message = envelope.error?.message,
           !message.isEmpty {
            return message
        }
        let raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : String(raw.prefix(300))
    }

    // MARK: - Codable DTOs

    private struct ChatCompletionRequest: Encodable {
        let model: String
        let messages: [Message]
        let temperature: Double
        let maxTokens: Int
        let stream: Bool

        enum CodingKeys: String, CodingKey {
            case model, messages, temperature, stream
            case maxTokens = "max_tokens"
        }

        struct Message: Encodable {
            let role: String
            let content: String
        }
    }

    private struct ChatCompletionResponse: Decodable {
        let model: String?
        let choices: [Choice]
        let usage: Usage?

        struct Choice: Decodable {
            let message: Message
        }

        struct Message: Decodable {
            let content: String?
        }

        struct Usage: Decodable {
            let promptTokens: Int?
            let completionTokens: Int?

            enum CodingKeys: String, CodingKey {
                case promptTokens = "prompt_tokens"
                case completionTokens = "completion_tokens"
            }
        }
    }

    private struct APIErrorEnvelope: Decodable {
        let error: APIErrorDetail?

        struct APIErrorDetail: Decodable {
            let message: String?
        }
    }
}
