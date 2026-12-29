import Foundation
import RuntimeCore
import XCTest

final class RuntimeSessionStateTests: XCTestCase {
    func testDisconnectWhileEmulatorAliveKeepsStopAndReconnectEnabled() {
        var state = RuntimeSessionState()
        state.markEmulatorStarted()
        state.markMirrorConnected()

        state.handleMirrorDisconnected(reason: "[握手阶段] 收到早 EOF", emulatorStillAlive: true)

        XCTAssertTrue(state.isEmulatorAlive)
        XCTAssertTrue(state.canStopSandbox)
        XCTAssertTrue(state.canReconnectMirror)
        XCTAssertEqual(state.mirrorState, .disconnected("[握手阶段] 收到早 EOF"))

        // 重连仅替换投屏会话，随后停止才关闭沙箱
        state.markMirrorConnecting(phase: .handshake)
        state.markMirrorConnected()
        XCTAssertTrue(state.isEmulatorAlive)

        state.markEmulatorStopped()
        XCTAssertFalse(state.isEmulatorAlive)
        XCTAssertFalse(state.canStopSandbox)
        XCTAssertFalse(state.canReconnectMirror)
    }

    func testConsecutiveLiveResizesInvalidatePriorGenerationsAndEmitSingleFinalRedraw() {
        var state = RuntimeSessionState()
        state.markEmulatorStarted()
        state.markMirrorConnected()

        let g1 = state.beginLiveResize()
        XCTAssertTrue(state.isLiveResizing)
        let r1 = state.endLiveResize()
        XCTAssertFalse(state.isLiveResizing)
        XCTAssertTrue(r1.shouldRedraw)
        XCTAssertGreaterThan(r1.generation, g1)

        // 连续第二次拖窗立即作废第一次重绘世代
        let g2 = state.beginLiveResize()
        XCTAssertGreaterThan(g2, r1.generation)
        let r2 = state.endLiveResize()
        XCTAssertTrue(r2.shouldRedraw)
        XCTAssertGreaterThan(r2.generation, g2)
        XCTAssertNotEqual(r1.generation, r2.generation)
    }
}
