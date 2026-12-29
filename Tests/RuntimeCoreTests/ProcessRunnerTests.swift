import Foundation
import RuntimeCore
import XCTest

final class ProcessRunnerTests: XCTestCase {
    func testRunEchoStreamsLinesAndCapturesOutput() async throws {
        let collector = LineCollector()
        let result = try await ProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo line1; echo line2; echo err1 >&2"],
            onStdoutLine: { line in
                collector.appendStdout(line)
            },
            onStderrLine: { line in
                collector.appendStderr(line)
            }
        )

        XCTAssertTrue(result.succeeded)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(collector.stdoutLines, ["line1", "line2"])
        XCTAssertEqual(collector.stderrLines, ["err1"])
    }

    func testRunTimeoutTerminatesProcess() async {
        do {
            _ = try await ProcessRunner.run(
                executable: "/bin/sleep",
                arguments: ["5"],
                timeout: 0.2,
                gracePeriod: 0.2
            )
            XCTFail("Expected ProcessRunnerError.timedOut")
        } catch let error as ProcessRunnerError {
            if case .timedOut(let executable, _) = error {
                XCTAssertEqual(executable, "/bin/sleep")
            } else {
                XCTFail("Unexpected ProcessRunnerError: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _stdout: [String] = []
    private var _stderr: [String] = []

    var stdoutLines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _stdout
    }

    var stderrLines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _stderr
    }

    func appendStdout(_ line: String) {
        lock.lock()
        _stdout.append(line)
        lock.unlock()
    }

    func appendStderr(_ line: String) {
        lock.lock()
        _stderr.append(line)
        lock.unlock()
    }
}
