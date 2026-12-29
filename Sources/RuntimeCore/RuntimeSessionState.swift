import Foundation

/// 沙箱存活与投屏连接分离状态机（供宿主 UI 与回归测试共用）
public struct RuntimeSessionState: Sendable, Equatable {
    public enum MirrorState: Sendable, Equatable {
        case disconnected(String?)
        case connecting(ScrcpyConnectionPhase)
        case connected
    }

    public private(set) var isEmulatorAlive: Bool = false
    public private(set) var isPaused: Bool = false
    public private(set) var mirrorState: MirrorState = .disconnected(nil)
    public private(set) var isLiveResizing: Bool = false
    public private(set) var redrawGeneration: UInt64 = 0

    public init() {}

    public var canStopSandbox: Bool {
        isEmulatorAlive
    }

    public var canReconnectMirror: Bool {
        isEmulatorAlive && !isPaused
    }

    public mutating func markEmulatorStarted() {
        isEmulatorAlive = true
        isPaused = false
    }

    public mutating func markMirrorConnecting(phase: ScrcpyConnectionPhase = .handshake) {
        mirrorState = .connecting(phase)
    }

    public mutating func markMirrorConnected() {
        mirrorState = .connected
    }

    public mutating func handleMirrorDisconnected(reason: String, emulatorStillAlive: Bool) {
        isEmulatorAlive = emulatorStillAlive
        mirrorState = .disconnected(reason)
    }

    public mutating func beginLiveResize() -> UInt64 {
        redrawGeneration &+= 1
        isLiveResizing = true
        return redrawGeneration
    }

    public mutating func endLiveResize() -> (generation: UInt64, shouldRedraw: Bool) {
        isLiveResizing = false
        redrawGeneration &+= 1
        return (redrawGeneration, isEmulatorAlive && !isPaused)
    }

    public mutating func markEmulatorStopped() {
        redrawGeneration &+= 1
        isEmulatorAlive = false
        isPaused = false
        isLiveResizing = false
        mirrorState = .disconnected(nil)
    }
}
