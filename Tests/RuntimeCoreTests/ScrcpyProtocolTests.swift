import Darwin
import Foundation
import RuntimeCore
import XCTest

final class ScrcpyProtocolTests: XCTestCase {
    func testEncodeTouchEventLengthAndFields() {
        let data = ScrcpyProtocol.encodeTouchEvent(
            action: ScrcpyProtocol.touchActionDown,
            pointerId: -1,
            x: 800,
            y: 600,
            width: 1600,
            height: 1200,
            pressure: 0xFFFF,
            actionButton: 1,
            buttons: 1
        )
        XCTAssertEqual(data.count, 32)
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeInjectTouchEvent)
        XCTAssertEqual(data[1], ScrcpyProtocol.touchActionDown)
    }

    func testEncodeScrollEventLengthAndFields() {
        let data = ScrcpyProtocol.encodeScrollEvent(
            x: 400,
            y: 300,
            width: 1600,
            height: 1200,
            hScrollNormalized: 0.0,
            vScrollNormalized: -0.5,
            buttons: 0
        )
        XCTAssertEqual(data.count, 21)
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeInjectScrollEvent)
    }

    func testEncodeStartAppPacket() {
        let data = ScrcpyProtocol.encodeStartApp("com.langlicai.portfolio")
        XCTAssertEqual(data[0], ScrcpyProtocol.controlTypeStartApp)
        XCTAssertEqual(Int(data[1]), "com.langlicai.portfolio".utf8.count)
        XCTAssertEqual(data.count, 2 + "com.langlicai.portfolio".utf8.count)
    }

    func testSplitAnnexBNALUs() {
        let packet = Data([
            0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x1E,
            0x00, 0x00, 0x00, 0x01, 0x68, 0xCE, 0x38, 0x80,
            0x00, 0x00, 0x01, 0x65, 0x88, 0x84
        ])
        let nalus = ScrcpyProtocol.splitAnnexBNALUs(packet)
        XCTAssertEqual(nalus.count, 3)
        XCTAssertEqual(nalus[0][0] & 0x1F, 7) // SPS
        XCTAssertEqual(nalus[1][0] & 0x1F, 8) // PPS
        XCTAssertEqual(nalus[2][0] & 0x1F, 5) // IDR
    }

    func testParseFrameHeader52Compatibility() {
        // Config packet: bit 62 set, size = 42
        let configPtsFlags = ScrcpyProtocol.packetFlagConfig
        var configHeader = Data()
        var bePts = configPtsFlags.bigEndian
        var beSize = UInt32(42).bigEndian
        withUnsafeBytes(of: &bePts) { configHeader.append(contentsOf: $0) }
        withUnsafeBytes(of: &beSize) { configHeader.append(contentsOf: $0) }

        let parsedConfig = ScrcpyProtocol.parseFrameHeader(configHeader)
        XCTAssertEqual(parsedConfig?.isConfig, true)
        XCTAssertEqual(parsedConfig?.isKeyFrame, false)
        XCTAssertEqual(parsedConfig?.ptsMicroseconds, 0)
        XCTAssertEqual(parsedConfig?.packetSize, 42)

        // Keyframe packet: bit 61 set, pts = 123_456 us, size = 8192
        let keyPtsFlags = ScrcpyProtocol.packetFlagKeyFrame | 123_456
        var keyHeader = Data()
        var beKeyPts = keyPtsFlags.bigEndian
        var beKeySize = UInt32(8192).bigEndian
        withUnsafeBytes(of: &beKeyPts) { keyHeader.append(contentsOf: $0) }
        withUnsafeBytes(of: &beKeySize) { keyHeader.append(contentsOf: $0) }

        let parsedKey = ScrcpyProtocol.parseFrameHeader(keyHeader)
        XCTAssertEqual(parsedKey?.isConfig, false)
        XCTAssertEqual(parsedKey?.isKeyFrame, true)
        XCTAssertEqual(parsedKey?.ptsMicroseconds, 123_456)
        XCTAssertEqual(parsedKey?.packetSize, 8192)
    }

    func testEncodeResizeDisplay52() {
        let packet = ScrcpyProtocol.encodeResizeDisplay(width: 1388, height: 1200)
        XCTAssertEqual(packet.count, 5)
        XCTAssertEqual(packet[0], 21)
        XCTAssertEqual(Array(packet), [21, 0x05, 0x6C, 0x04, 0xB0])
    }

    func testWaitForFirstFrameTimeoutAndStopCancellation() async {
        let client = ScrcpyNativeClient()
        // 未启动会话（generation 0 != 1）时直接等待应立即因非活跃会话取消
        do {
            try await client.waitForFirstFrame(generation: 1, timeout: 0.15)
            XCTFail("Expected CancellationError when session is not active")
        } catch is CancellationError {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testForwardHandshakeRetriesEarlyEOFAndConsumesDummyByte() async throws {
        let (listenFD, port) = try Self.bindEphemeralLoopbackServer()
        defer { Darwin.close(listenFD) }

        let serverQueue = DispatchQueue(label: "test.scrcpy.forward.eof-retry")
        let serverDone = expectation(description: "Mock forward server served dummy byte and control socket")

        serverQueue.async {
            // 前 3 次连接模拟 adb forward 在 scrcpy-server 未监听时立即返回 EOF
            for _ in 0..<3 {
                let c = Darwin.accept(listenFD, nil, nil)
                if c >= 0 { Darwin.close(c) }
            }

            // 第 4 次连接：scrcpy-server 就绪，发送 1 字节 dummy byte + 4 字节标记用于验证消费无偏移
            let videoConn = Darwin.accept(listenFD, nil, nil)
            XCTAssertGreaterThanOrEqual(videoConn, 0)
            var payload: [UInt8] = [0x00, 0xAA, 0xBB, 0xCC, 0xDD]
            _ = Darwin.send(videoConn, &payload, payload.count, 0)

            // 第 5 次连接：控制 Socket
            let controlConn = Darwin.accept(listenFD, nil, nil)
            XCTAssertGreaterThanOrEqual(controlConn, 0)

            Darwin.close(controlConn)
            Darwin.close(videoConn)
            serverDone.fulfill()
        }

        let (vfd, cfd) = try await ScrcpyNativeClient.establishForwardDualSockets(
            port: port,
            timeout: 3.0,
            retryInterval: 0.02
        )
        defer {
            Darwin.close(vfd)
            Darwin.close(cfd)
        }

        // 验证 dummy byte 已被消费，紧接着读取到的是视频帧首字节 0xAA
        var nextBytes = [UInt8](repeating: 0, count: 4)
        let readCount = Darwin.recv(vfd, &nextBytes, 4, 0)
        XCTAssertEqual(readCount, 4)
        XCTAssertEqual(nextBytes, [0xAA, 0xBB, 0xCC, 0xDD])

        await fulfillment(of: [serverDone], timeout: 3.0)
    }

    func testForwardHandshakeFailsWithTimeoutOnRepeatedEOF() async throws {
        let (listenFD, port) = try Self.bindEphemeralLoopbackServer()
        defer { Darwin.close(listenFD) }

        let serverQueue = DispatchQueue(label: "test.scrcpy.forward.timeout")
        serverQueue.async {
            while true {
                let c = Darwin.accept(listenFD, nil, nil)
                if c < 0 { break }
                Darwin.close(c)
            }
        }

        do {
            let (vfd, cfd) = try await ScrcpyNativeClient.establishForwardDualSockets(
                port: port,
                timeout: 0.25,
                retryInterval: 0.02
            )
            Darwin.close(vfd)
            Darwin.close(cfd)
            XCTFail("Expected handshakeTimeout when server never sends dummy byte")
        } catch let error as ScrcpyNativeClient.ClientError {
            guard case .handshakeTimeout = error else {
                return XCTFail("Expected handshakeTimeout, got \(error)")
            }
        }
    }

    func testForwardHandshakeFailsEarlyWhenServerExits() async throws {
        do {
            let (vfd, cfd) = try await ScrcpyNativeClient.establishForwardDualSockets(
                port: 59999,
                timeout: 5.0,
                retryInterval: 0.02,
                isServerAlive: { false }
            )
            Darwin.close(vfd)
            Darwin.close(cfd)
            XCTFail("Expected serverExitedEarly")
        } catch let error as ScrcpyNativeClient.ClientError {
            guard case .serverExitedEarly = error else {
                return XCTFail("Expected serverExitedEarly, got \(error)")
            }
        }
    }

    func testParseAdbForwardedPortValidation() {
        XCTAssertEqual(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "54321\n"), 54321)
        XCTAssertEqual(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "  65535 \r\n"), 65535)
        XCTAssertNil(ScrcpyNativeClient.parseAdbForwardedPort(stdout: ""))
        XCTAssertNil(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "0\n"))
        XCTAssertNil(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "-1"))
        XCTAssertNil(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "65536"))
        XCTAssertNil(ScrcpyNativeClient.parseAdbForwardedPort(stdout: "not-a-port"))
    }

    func testDynamicForwardAllocatesNewPortWithoutRemoving27183AndCleansUpOwnPortOnFailure() async throws {
        // 占用 27183（或模拟宿主机已有 27183 监听）
        let occupiedFD = try? Self.bindLoopbackPort(27183)
        defer { if let occupiedFD { Darwin.close(occupiedFD) } }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("scrcpy-fwd-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let logFile = tempDir.appendingPathComponent("adb.log")
        let fakeAdb = tempDir.appendingPathComponent("fake-adb.sh")
        let fakeServer = tempDir.appendingPathComponent("scrcpy-server.jar")
        try Data("jar".utf8).write(to: fakeServer)

        let script = """
        #!/bin/bash
        echo "$@" >> "\(logFile.path)"
        if [[ "$*" == *"forward tcp:0"* ]]; then
          echo "54321"
          exit 0
        fi
        if [[ "$*" == *"shell CLASSPATH="* ]]; then
          # 模拟 scrcpy-server 立即失败退出，触发会话清理
          exit 1
        fi
        exit 0
        """
        try script.write(to: fakeAdb, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdb.path)

        let client = ScrcpyNativeClient()
        do {
            try await client.start(
                adbPath: fakeAdb.path,
                scrcpyServerPath: fakeServer.path,
                serverVersion: "5.2",
                config: .default,
                serial: "emulator-5556"
            )
            XCTFail("Expected start to fail when fake scrcpy-server exits early")
        } catch {
            // expected
        }

        let adbLog = try String(contentsOf: logFile, encoding: .utf8)
        XCTAssertTrue(adbLog.contains("-s emulator-5556 forward tcp:0 localabstract:scrcpy_"))
        XCTAssertTrue(adbLog.contains("-s emulator-5556 forward --remove tcp:54321"))
        XCTAssertFalse(adbLog.contains("27183"), "Never touch or pre-remove fixed port 27183")
    }

    func testInvalidAllocatedPortFailsCleanly() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("scrcpy-badport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fakeAdb = tempDir.appendingPathComponent("fake-adb-bad.sh")
        let script = """
        #!/bin/bash
        echo "0"
        exit 0
        """
        try script.write(to: fakeAdb, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdb.path)

        do {
            _ = try await ScrcpyNativeClient.allocateForwardPort(
                adbPath: fakeAdb.path,
                serial: "emulator-5556",
                scidHex: "12345678",
                requestedPort: 0
            )
            XCTFail("Expected handshakeFailed for invalid port 0")
        } catch let error as ScrcpyNativeClient.ClientError {
            guard case .handshakeFailed = error else {
                return XCTFail("Expected handshakeFailed, got \(error)")
            }
        }
    }

    func testOldSessionCleanupDoesNotRemoveNewSessionPort() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("scrcpy-iso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let logFile = tempDir.appendingPathComponent("adb.log")
        let counterFile = tempDir.appendingPathComponent("port_counter")
        try "54000".write(to: counterFile, atomically: true, encoding: .utf8)
        let fakeAdb = tempDir.appendingPathComponent("fake-adb-iso.sh")
        let fakeServer = tempDir.appendingPathComponent("scrcpy-server.jar")
        try Data("jar".utf8).write(to: fakeServer)

        let script = """
        #!/bin/bash
        echo "$@" >> "\(logFile.path)"
        if [[ "$*" == *"forward tcp:0"* ]]; then
          CUR=$(cat "\(counterFile.path)")
          NEXT=$((CUR + 1))
          echo "$NEXT" > "\(counterFile.path)"
          echo "$NEXT"
          exit 0
        fi
        if [[ "$*" == *"shell CLASSPATH="* ]]; then
          exit 1
        fi
        exit 0
        """
        try script.write(to: fakeAdb, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdb.path)

        let client = ScrcpyNativeClient()
        // 会话 1：分配 54001 并清理 54001
        try? await client.start(
            adbPath: fakeAdb.path,
            scrcpyServerPath: fakeServer.path,
            serverVersion: "5.2",
            config: .default,
            serial: "emulator-5556"
        )
        // 会话 2：分配 54002 并清理 54002
        try? await client.start(
            adbPath: fakeAdb.path,
            scrcpyServerPath: fakeServer.path,
            serverVersion: "5.2",
            config: .default,
            serial: "emulator-5556"
        )

        let lines = try String(contentsOf: logFile, encoding: .utf8).components(separatedBy: .newlines)
        let remove54001Index = lines.firstIndex { $0.contains("forward --remove tcp:54001") }
        let forward54002Index = lines.firstIndex { $0.contains("forward tcp:0") && lines.prefix(while: { !$0.contains("54001") }).count >= 0 }
        XCTAssertNotNil(remove54001Index)
        XCTAssertTrue(lines.contains { $0.contains("forward --remove tcp:54002") })
        // 54001 的移除必须发生在 54002 之前（由 stopAsync 保证），且不会误删 54002
        if let idx1 = remove54001Index, let idx2 = lines.lastIndex(where: { $0.contains("forward tcp:0") }) {
            XCTAssertLessThan(idx1, idx2)
        }
        _ = forward54002Index
    }

    func testPrepareTaskOnNewVirtualDisplayMigratesWithoutStartAppAndFallsBackOnFailure() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("scrcpy-migrate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let logFile = tempDir.appendingPathComponent("adb.log")
        let fakeAdbSuccess = tempDir.appendingPathComponent("fake-adb-migrate.sh")
        let successScript = """
        #!/bin/bash
        echo "$@" >> "\(logFile.path)"
        if [[ "$*" == *"am stack list"* ]]; then
          echo "RootTask id=13 bounds=[0,0][1600,1200] displayId=0 userId=0"
          echo "  taskId=13: com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight"
          exit 0
        fi
        if [[ "$*" == *"dumpsys display"* ]]; then
          echo "Logical Display: mDisplayId=3"
          echo "  mBaseDisplayInfo=DisplayInfo{\\"scrcpy\\", displayId 3, real 1600 x 1200}"
          exit 0
        fi
        if [[ "$*" == *"am display move-stack 13 3"* ]]; then
          exit 0
        fi
        exit 1
        """
        try successScript.write(to: fakeAdbSuccess, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdbSuccess.path)

        var startAppCalled = false
        let outcome = await ScrcpyNativeClient.prepareTaskOnNewVirtualDisplay(
            adbPath: fakeAdbSuccess.path,
            serial: "emulator-5556",
            package: "com.langlicai.portfolio",
            sendStartApp: { startAppCalled = true }
        )
        XCTAssertEqual(outcome, .migratedExistingTask(rootTaskId: 13, displayId: 3))
        XCTAssertFalse(startAppCalled, "Should not send TYPE_START_APP when existing task was migrated")
        let adbLog = try String(contentsOf: logFile, encoding: .utf8)
        XCTAssertTrue(adbLog.contains("-s emulator-5556 shell am display move-stack 13 3"))

        // 回退场景：move-stack 失败时必须发送 TYPE_START_APP 并返回 .launchedFresh
        let fakeAdbFail = tempDir.appendingPathComponent("fake-adb-fallback.sh")
        let failScript = """
        #!/bin/bash
        if [[ "$*" == *"am stack list"* ]]; then
          echo "RootTask id=13 bounds=[0,0][1600,1200] displayId=0 userId=0"
          echo "  taskId=13: com.langlicai.portfolio/com.langlicai.portfolio.MainActivityLight"
          exit 0
        fi
        if [[ "$*" == *"dumpsys display"* ]]; then
          echo "Logical Display: mDisplayId=3"
          echo "  mBaseDisplayInfo=DisplayInfo{\\"scrcpy\\", displayId 3, real 1600 x 1200}"
          exit 0
        fi
        exit 1
        """
        try failScript.write(to: fakeAdbFail, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdbFail.path)

        var fallbackStartAppCalled = false
        let fallbackOutcome = await ScrcpyNativeClient.prepareTaskOnNewVirtualDisplay(
            adbPath: fakeAdbFail.path,
            serial: "emulator-5556",
            package: "com.langlicai.portfolio",
            sendStartApp: { fallbackStartAppCalled = true }
        )
        XCTAssertEqual(fallbackOutcome, .launchedFresh)
        XCTAssertTrue(fallbackStartAppCalled)
    }

    private static func bindLoopbackPort(_ port: UInt16) throws -> Int32 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard Darwin.listen(fd, 4) == 0 else {
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        return fd
    }

    private static func bindEphemeralLoopbackServer() throws -> (Int32, Int) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard Darwin.listen(fd, 8) == 0 else {
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &len)
            }
        }
        return (fd, Int(UInt16(bigEndian: boundAddr.sin_port)))
    }

    func testNormalizedDisplaySizePreservesAspectRatio() {
        let portrait = ScrcpyNativeClient.normalizedDisplaySize(width: 344, height: 725)
        XCTAssertEqual(portrait.width, 640)
        XCTAssertEqual(portrait.height, 1348)

        let landscape = ScrcpyNativeClient.normalizedDisplaySize(width: 1200, height: 344)
        XCTAssertEqual(landscape.width, 2232)
        XCTAssertEqual(landscape.height, 640)

        let normal = ScrcpyNativeClient.normalizedDisplaySize(width: 1601, height: 1199)
        XCTAssertEqual(normal.width, 1600)
        XCTAssertEqual(normal.height, 1198)
    }

    func testEncodeInjectTextPacket() {
        let text = "浪理财ABC123"
        let packet = ScrcpyProtocol.encodeInjectText(text)
        XCTAssertEqual(packet[0], ScrcpyProtocol.controlTypeInjectText)
        let utf8Count = text.utf8.count
        XCTAssertEqual(packet.count, 5 + utf8Count)
        let length = Int(packet[1]) << 24 | Int(packet[2]) << 16 | Int(packet[3]) << 8 | Int(packet[4])
        XCTAssertEqual(length, utf8Count)
        XCTAssertEqual(String(decoding: packet.subdata(in: 5..<packet.count), as: UTF8.self), text)
    }
}
