import Foundation

/// 宿主工具链与环境探测器
public struct ToolchainStatus: Sendable {
    public var adbPath: String?
    public var emulatorPath: String?
    public var scrcpyPath: String?
    public var scrcpyServerPath: String?
    public var scrcpyVersion: String?
    public var isArm64Host: Bool
    public var hasHypervisorSupport: Bool
    public var existingAVDs: [String]

    public var isReady: Bool {
        adbPath != nil && emulatorPath != nil && scrcpyPath != nil
    }

    public var missingTools: [String] {
        var missing: [String] = []
        if adbPath == nil { missing.append("adb") }
        if emulatorPath == nil { missing.append("emulator") }
        if scrcpyPath == nil { missing.append("scrcpy") }
        return missing
    }
}

public enum ToolchainLocator {
    /// 自动在 macOS 标准目录与环境变量中探测工具链
    public static func detect() -> ToolchainStatus {
        let fileManager = FileManager.default
        let homeDir = fileManager.homeDirectoryForCurrentUser.path

        // 探测 adb
        let adbCandidates = [
            ProcessInfo.processInfo.environment["ADB_PATH"],
            ProcessInfo.processInfo.environment["ANDROID_HOME"].map { "\($0)/platform-tools/adb" },
            ProcessInfo.processInfo.environment["ANDROID_SDK_ROOT"].map { "\($0)/platform-tools/adb" },
            "\(homeDir)/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            Bundle.main.resourcePath.map { "\($0)/bin/adb" }
        ].compactMap { $0 }
        let adbPath = adbCandidates.first { fileManager.isExecutableFile(atPath: $0) }

        // 探测 emulator
        let emulatorCandidates = [
            ProcessInfo.processInfo.environment["EMULATOR_PATH"],
            ProcessInfo.processInfo.environment["ANDROID_HOME"].map { "\($0)/emulator/emulator" },
            ProcessInfo.processInfo.environment["ANDROID_SDK_ROOT"].map { "\($0)/emulator/emulator" },
            "\(homeDir)/Library/Android/sdk/emulator/emulator",
            "/opt/homebrew/share/android-commandlinetools/emulator/emulator",
            "/usr/local/share/android-commandlinetools/emulator/emulator",
            "/opt/homebrew/bin/emulator",
            "/usr/local/bin/emulator"
        ].compactMap { $0 }
        let emulatorPath = emulatorCandidates.first { fileManager.isExecutableFile(atPath: $0) }

        // 探测 scrcpy
        let scrcpyCandidates = [
            ProcessInfo.processInfo.environment["SCRCPY_PATH"],
            "/opt/homebrew/bin/scrcpy",
            "/usr/local/bin/scrcpy",
            "\(homeDir)/.local/bin/scrcpy",
            Bundle.main.resourcePath.map { "\($0)/bin/scrcpy" }
        ].compactMap { $0 }
        let scrcpyPath = scrcpyCandidates.first { fileManager.isExecutableFile(atPath: $0) }

        // 探测 scrcpy-server（用于原生 VideoToolbox 直连渲染）
        var serverCandidates: [String] = []
        if let envServer = ProcessInfo.processInfo.environment["SCRCPY_SERVER_PATH"] {
            serverCandidates.append(envServer)
        }
        if let scrcpyPath {
            let resolvedDir = URL(fileURLWithPath: scrcpyPath).resolvingSymlinksInPath().deletingLastPathComponent()
            serverCandidates.append(resolvedDir.appendingPathComponent("scrcpy-server").path)
            serverCandidates.append(
                resolvedDir.deletingLastPathComponent()
                    .appendingPathComponent("share/scrcpy/scrcpy-server").path
            )
        }
        serverCandidates.append(contentsOf: [
            "/opt/homebrew/share/scrcpy/scrcpy-server",
            "/usr/local/share/scrcpy/scrcpy-server",
            Bundle.main.resourcePath.map { "\($0)/scrcpy-server" }
        ].compactMap { $0 })
        let scrcpyServerPath = serverCandidates.first { fileManager.fileExists(atPath: $0) }
        let scrcpyVersion = scrcpyPath.flatMap { detectScrcpyVersion(scrcpyPath: $0) }

        // 探测 CPU 架构
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { ptr in String(cString: ptr) }
        }
        let isArm64 = machine == "arm64" || machine == "aarch64"

        // 探测已创建的 AVD
        var avds: [String] = []
        if let emulator = emulatorPath {
            avds = listAVDs(emulatorPath: emulator)
        }

        return ToolchainStatus(
            adbPath: adbPath,
            emulatorPath: emulatorPath,
            scrcpyPath: scrcpyPath,
            scrcpyServerPath: scrcpyServerPath,
            scrcpyVersion: scrcpyVersion,
            isArm64Host: isArm64,
            hasHypervisorSupport: isArm64, // Apple Silicon 原生支持 Hypervisor.framework
            existingAVDs: avds
        )
    }

    private static func detectScrcpyVersion(scrcpyPath: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpyPath)
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8),
               let firstLine = output.components(separatedBy: .newlines).first {
                // "scrcpy 5.2 <https://github.com/Genymobile/scrcpy>" -> "5.2"
                let parts = firstLine.split(separator: " ")
                if parts.count >= 2 {
                    return String(parts[1])
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    private static func listAVDs(emulatorPath: String) -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: emulatorPath)
        process.arguments = ["-list-avds"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                return output.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        } catch {
            RuntimeLog.error(RuntimeLog.host, "Failed to list AVDs: \(error)")
        }
        return []
    }
}
