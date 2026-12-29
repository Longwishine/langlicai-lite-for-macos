import Foundation
import os.log

/// Android App Runtime for macOS 统一诊断与日志
public enum RuntimeLog {
    private static let subsystem = "com.longwishine.langlicai.runtime"

    public static let host = Logger(subsystem: subsystem, category: "Host")
    public static let emulator = Logger(subsystem: subsystem, category: "Emulator")
    public static let adb = Logger(subsystem: subsystem, category: "ADB")
    public static let scrcpy = Logger(subsystem: subsystem, category: "Scrcpy")
    public static let network = Logger(subsystem: subsystem, category: "Network")
    public static let deployer = Logger(subsystem: subsystem, category: "Deployer")

    public static func info(_ category: Logger, _ message: String) {
        category.info("\(message, privacy: .public)")
    }

    public static func error(_ category: Logger, _ message: String) {
        category.error("\(message, privacy: .public)")
    }
}
