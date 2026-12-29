import Foundation
import os.log

/// 浪理财 Lite 统一诊断与日志引擎
/// 基于 macOS 原生 Apple Unified Logging (os.Logger)，零运行时开销，
/// 日志可直接在 macOS 控制台 (Console.app) 或终端 `log stream --predicate 'subsystem == "com.longwishine.langlicai.lite"'` 实时查看。
public enum LiteLog {
    private static let subsystem = "com.longwishine.langlicai.lite"

    /// 常规行情与多周期网络请求
    public static let quote = Logger(subsystem: subsystem, category: "Quote")
    /// 美股延长时段与周末永续接力
    public static let extended = Logger(subsystem: subsystem, category: "Extended")
    /// 全市场高清热力图与方块布局
    public static let heatmap = Logger(subsystem: subsystem, category: "Heatmap")
    /// SQLite 独立账本与资产估值采样
    public static let ledger = Logger(subsystem: subsystem, category: "Ledger")
    /// OneDrive 端到端备份与跨端同步
    public static let sync = Logger(subsystem: subsystem, category: "Sync")
    /// DeepSeek 理财师与两阶段联网
    public static let advisor = Logger(subsystem: subsystem, category: "Advisor")
    /// 系统通用事件
    public static let general = Logger(subsystem: subsystem, category: "General")

    /// 便捷诊断追踪格式化
    public static func mark(_ tag: String, _ message: String) {
        general.debug("[\(tag, privacy: .public)] \(message, privacy: .public)")
    }
}
