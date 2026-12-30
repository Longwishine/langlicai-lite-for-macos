import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// 进程终止原因
public enum ProcessTerminationKind: String, Sendable, Equatable, Codable {
    case exit
    case uncaughtSignal
}

/// 进程执行结果
public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let terminationKind: ProcessTerminationKind

    public var succeeded: Bool {
        exitCode == 0 && terminationKind == .exit
    }

    public init(
        exitCode: Int32,
        stdout: String,
        stderr: String,
        terminationKind: ProcessTerminationKind = .exit
    ) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.terminationKind = terminationKind
    }
}

/// 进程执行错误
public enum ProcessRunnerError: Error, LocalizedError, Sendable, Equatable {
    case executableNotFound(String)
    case launchFailed(executable: String, reason: String)
    case timedOut(executable: String, timeoutSeconds: TimeInterval)
    case nonZeroExit(executable: String, exitCode: Int32, stderr: String)
    case cancelled(executable: String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "找不到可执行文件: \(path)"
        case .launchFailed(let executable, let reason):
            return "启动进程失败 (\(executable)): \(reason)"
        case .timedOut(let executable, let seconds):
            return "进程执行超时 (\(executable), \(Int(seconds))s)"
        case .nonZeroExit(let executable, let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "进程异常退出 (\(executable), exitCode=\(code))"
            }
            return "进程异常退出 (\(executable), exitCode=\(code)): \(trimmed)"
        case .cancelled(let executable):
            return "进程已取消 (\(executable))"
        }
    }
}

/// 线程安全的行流缓冲器
private final class LineStreamBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var pendingData = Data()
    private var fullData = Data()
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) {
        self.onLine = onLine
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        var linesToEmit: [String] = []

        lock.lock()
        fullData.append(chunk)
        pendingData.append(chunk)

        while let delimiterIndex = pendingData.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let delimiter = pendingData[delimiterIndex]
            let lineData = pendingData.subdata(in: pendingData.startIndex..<delimiterIndex)
            pendingData.removeSubrange(pendingData.startIndex...delimiterIndex)
            if let line = decodeLine(lineData) {
                if !(delimiter == 0x0A && line.isEmpty) || !lineData.isEmpty {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty {
                        linesToEmit.append(trimmed)
                    }
                }
            }
        }
        lock.unlock()

        if let onLine {
            for line in linesToEmit {
                onLine(line)
            }
        }
    }

    func finish() -> String {
        var trailingLine: String?
        let output: String

        lock.lock()
        if !pendingData.isEmpty {
            trailingLine = decodeLine(pendingData)
            pendingData.removeAll(keepingCapacity: false)
        }
        output = String(decoding: fullData, as: UTF8.self)
        lock.unlock()

        if let trailingLine, !trailingLine.isEmpty {
            onLine?(trailingLine)
        }
        return output
    }

    private func decodeLine(_ data: Data) -> String? {
        var slice = data
        if slice.last == 0x0D {
            slice.removeLast()
        }
        return String(decoding: slice, as: UTF8.self)
    }
}

/// 受控长生命周期进程句柄
public final class ManagedProcess: @unchecked Sendable {
    public let executable: String
    private let process: Process
    private let stdoutBuffer: LineStreamBuffer
    private let stderrBuffer: LineStreamBuffer
    private let stdoutPipe: Pipe
    private let stderrPipe: Pipe

    private let lock = NSLock()
    private var waiters: [CheckedContinuation<ProcessResult, Never>] = []
    private var finishedResult: ProcessResult?
    private var isTerminating = false

    public var processIdentifier: Int32 {
        process.processIdentifier
    }

    public var isRunning: Bool {
        process.isRunning
    }

    fileprivate init(
        executable: String,
        process: Process,
        stdoutPipe: Pipe,
        stderrPipe: Pipe,
        stdoutBuffer: LineStreamBuffer,
        stderrBuffer: LineStreamBuffer
    ) {
        self.executable = executable
        self.process = process
        self.stdoutPipe = stdoutPipe
        self.stderrPipe = stderrPipe
        self.stdoutBuffer = stdoutBuffer
        self.stderrBuffer = stderrBuffer

        stdoutPipe.fileHandleForReading.readabilityHandler = { [stdoutBuffer] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stdoutBuffer.append(data)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [stderrBuffer] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stderrBuffer.append(data)
            }
        }

        process.terminationHandler = { [weak self] proc in
            self?.handleProcessExit(proc)
        }
    }

    private func handleProcessExit(_ proc: Process) {
        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        let remainingStdout = Self.drainAvailableNonBlocking(stdoutPipe.fileHandleForReading)
        if !remainingStdout.isEmpty {
            stdoutBuffer.append(remainingStdout)
        }
        let remainingStderr = Self.drainAvailableNonBlocking(stderrPipe.fileHandleForReading)
        if !remainingStderr.isEmpty {
            stderrBuffer.append(remainingStderr)
        }

        let stdout = stdoutBuffer.finish()
        let stderr = stderrBuffer.finish()
        let kind: ProcessTerminationKind = proc.terminationReason == .uncaughtSignal ? .uncaughtSignal : .exit
        let result = ProcessResult(
            exitCode: proc.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            terminationKind: kind
        )

        lock.lock()
        self.finishedResult = result
        let pendingWaiters = self.waiters
        self.waiters.removeAll(keepingCapacity: false)
        lock.unlock()

        for waiter in pendingWaiters {
            waiter.resume(returning: result)
        }
    }

    private static func drainAvailableNonBlocking(_ handle: FileHandle) -> Data {
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return Data() }

        let oldFlags = fcntl(fd, F_GETFL)
        if oldFlags >= 0 {
            _ = fcntl(fd, F_SETFL, oldFlags | O_NONBLOCK)
        }
        defer {
            if oldFlags >= 0 {
                _ = fcntl(fd, F_SETFL, oldFlags)
            }
        }

        var collected = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let bytesRead = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                guard let base = rawBuffer.baseAddress else { return 0 }
                return read(fd, base, rawBuffer.count)
            }
            if bytesRead > 0 {
                collected.append(contentsOf: buffer.prefix(bytesRead))
            } else {
                break
            }
        }
        return collected
    }

    /// 等待进程退出并获取完整结果
    public func waitUntilExit() async -> ProcessResult {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let finishedResult {
                lock.unlock()
                continuation.resume(returning: finishedResult)
                return
            }
            waiters.append(continuation)
            lock.unlock()
        }
    }

    /// 优雅终止进程：先发送 SIGTERM，超过宽限期后发送 SIGKILL
    public func terminateGracefully(gracePeriod: TimeInterval = 3.0) async {
        lock.lock()
        let alreadyFinished = finishedResult != nil
        if alreadyFinished || isTerminating {
            lock.unlock()
            if !alreadyFinished {
                _ = await waitUntilExit()
            }
            return
        }
        isTerminating = true
        lock.unlock()

        guard process.isRunning else {
            _ = await waitUntilExit()
            return
        }

        let pid = process.processIdentifier
        process.terminate() // SIGTERM

        let deadline = Date().addingTimeInterval(max(0.05, gracePeriod))
        while process.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        if process.isRunning && pid > 0 {
            kill(pid, SIGKILL)
        }

        _ = await waitUntilExit()
    }
}

/// 基于 Foundation.Process 的 async/await 进程执行器
public enum ProcessRunner {
    /// 启动长生命周期受控进程
    public static func start(
        executable: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        onStdoutLine: (@Sendable (String) -> Void)? = nil,
        onStderrLine: (@Sendable (String) -> Void)? = nil
    ) throws -> ManagedProcess {
        let fileManager = FileManager.default
        guard fileManager.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.executableNotFound(executable)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let stdoutBuffer = LineStreamBuffer(onLine: onStdoutLine)
        let stderrBuffer = LineStreamBuffer(onLine: onStderrLine)

        let managed = ManagedProcess(
            executable: executable,
            process: process,
            stdoutPipe: stdoutPipe,
            stderrPipe: stderrPipe,
            stdoutBuffer: stdoutBuffer,
            stderrBuffer: stderrBuffer
        )

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            throw ProcessRunnerError.launchFailed(
                executable: executable,
                reason: error.localizedDescription
            )
        }

        return managed
    }

    /// 执行一次性命令，支持实时行流回调、超时控制与取消时优雅终止
    public static func run(
        executable: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        timeout: TimeInterval? = nil,
        gracePeriod: TimeInterval = 3.0,
        onStdoutLine: (@Sendable (String) -> Void)? = nil,
        onStderrLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let managed = try start(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory,
            onStdoutLine: onStdoutLine,
            onStderrLine: onStderrLine
        )

        let timeoutFlag = ManagedFlag()
        let timeoutTask: Task<Void, Never>?
        if let timeout, timeout > 0 {
            timeoutTask = Task {
                let ns = UInt64(timeout * 1_000_000_000)
                try? await Task.sleep(nanoseconds: ns)
                if !Task.isCancelled && managed.isRunning {
                    timeoutFlag.set()
                    await managed.terminateGracefully(gracePeriod: gracePeriod)
                }
            }
        } else {
            timeoutTask = nil
        }

        let result = await withTaskCancellationHandler {
            await managed.waitUntilExit()
        } onCancel: {
            Task {
                await managed.terminateGracefully(gracePeriod: gracePeriod)
            }
        }

        timeoutTask?.cancel()

        if timeoutFlag.isSet, let timeout {
            throw ProcessRunnerError.timedOut(executable: executable, timeoutSeconds: timeout)
        }

        if Task.isCancelled {
            throw ProcessRunnerError.cancelled(executable: executable)
        }

        return result
    }
}

private final class ManagedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
