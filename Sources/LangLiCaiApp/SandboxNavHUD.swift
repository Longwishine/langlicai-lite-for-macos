import AppKit
import AVFoundation
import CoreMedia
import Foundation
import RuntimeCore
import SwiftUI

/// 唯一原生独立沙盒窗口控制器（单个 NSWindow + 原生红黄绿/全屏/最小化 + 原生顶部 Toolbar）
/// 内置 VideoToolbox 硬件解码渲染画面，拖动缩放过程冻结、松手后按新宽高像素自动热重绘。
@MainActor
final class SandboxNavHUDController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var displayView: ScrcpyDisplayNSView?
    private weak var viewModel: RuntimeViewModel?

    func show(client: ScrcpyNativeClient, viewModel: RuntimeViewModel) {
        self.viewModel = viewModel

        if let existingWindow = window, let existingDisplay = displayView {
            existingDisplay.attach(client: client)
            existingWindow.level = viewModel.alwaysOnTop ? .floating : .normal
            existingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let initialW = max(320, viewModel.windowGeometry.width)
        let initialH = max(320, viewModel.windowGeometry.height)

        let displayView = ScrcpyDisplayNSView(client: client)
        self.displayView = displayView

        let container = SandboxNativeContainerView(
            viewModel: viewModel,
            displayView: displayView
        )
        let hostingController = NSHostingController(rootView: container)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initialW, height: initialH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "浪理财Lite"
        win.titleVisibility = .hidden
        win.toolbarStyle = .unifiedCompact
        win.contentViewController = hostingController
        win.setContentSize(NSSize(width: initialW, height: initialH))
        win.minSize = NSSize(width: 320, height: 320)
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.fullScreenPrimary]
        win.level = viewModel.alwaysOnTop ? .floating : .normal
        win.delegate = self

        if let x = viewModel.windowGeometry.x, let y = viewModel.windowGeometry.y {
            win.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            win.center()
        }

        self.window = win
        win.makeKeyAndOrderFront(nil)
    }

    func resizeWindow(to size: NSSize) {
        guard let window else { return }
        let clamped = NSSize(width: max(320, size.width), height: max(320, size.height))
        window.setContentSize(clamped)
    }

    func updateAlwaysOnTop(_ enabled: Bool) {
        window?.level = enabled ? .floating : .normal
    }

    func flushDisplay() {
        displayView?.flush()
    }

    func close() {
        window?.delegate = nil
        window?.close()
        window = nil
        displayView = nil
    }

    // MARK: - NSWindowDelegate (自由无极调整 + 拖动冻结 + 松手适配重绘)

    func windowWillStartLiveResize(_ notification: Notification) {
        viewModel?.beginLiveResize()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let window, let contentView = window.contentView else { return }
        let size = contentView.bounds.size
        let scale = window.backingScaleFactor
        let origin = window.frame.origin
        viewModel?.endLiveResize(
            windowSize: size,
            windowOrigin: origin,
            backingScale: scale
        )
    }

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            await self?.viewModel?.closeSandboxWindowOnly()
        }
    }
}

// MARK: - 原生 AVSampleBufferDisplayLayer 渲染与触控转发视图

final class ScrcpyDisplayNSView: NSView {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private weak var client: ScrcpyNativeClient?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(client: ScrcpyNativeClient) {
        self.client = client
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor

        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)

        attach(client: client)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(client: ScrcpyNativeClient) {
        self.client = client
        client.onSampleBuffer = { [weak self] sampleBuffer in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.displayLayer.status == .failed {
                    self.displayLayer.flush()
                }
                self.displayLayer.enqueue(sampleBuffer)
            }
        }
    }

    func flush() {
        displayLayer.flushAndRemoveImage()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let loc = convert(event.locationInWindow, from: nil)
        client?.sendTouch(
            action: ScrcpyProtocol.touchActionDown,
            x: loc.x,
            y: loc.y,
            viewWidth: bounds.width,
            viewHeight: bounds.height
        )
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        client?.sendTouch(
            action: ScrcpyProtocol.touchActionMove,
            x: loc.x,
            y: loc.y,
            viewWidth: bounds.width,
            viewHeight: bounds.height
        )
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        client?.sendTouch(
            action: ScrcpyProtocol.touchActionUp,
            x: loc.x,
            y: loc.y,
            viewWidth: bounds.width,
            viewHeight: bounds.height
        )
    }

    override func scrollWheel(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let dx = max(-1.0, min(1.0, event.scrollingDeltaX / 120.0))
        let dy = max(-1.0, min(1.0, event.scrollingDeltaY / 120.0))
        client?.sendScroll(
            x: loc.x,
            y: loc.y,
            viewWidth: bounds.width,
            viewHeight: bounds.height,
            deltaX: dx,
            deltaY: dy
        )
    }
}

private struct ScrcpyDisplayRepresentable: NSViewRepresentable {
    let displayView: ScrcpyDisplayNSView

    func makeNSView(context: Context) -> ScrcpyDisplayNSView {
        displayView
    }

    func updateNSView(_ nsView: ScrcpyDisplayNSView, context: Context) {}
}

// MARK: - 单窗口容器（原生 Toolbar 内置唯一返回键 + Fold6 预设 + 热生效 + 置顶）

private struct SandboxNativeContainerView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let displayView: ScrcpyDisplayNSView

    @Environment(\.colorScheme) private var scheme
    @State private var showResizePopover = false

    var body: some View {
        let palette = RuntimePalette(scheme)

        ZStack {
            ScrcpyDisplayRepresentable(displayView: displayView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity((viewModel.isLiveResizingSandbox || viewModel.lifecycleState.isMirroringDisconnected) ? 0.55 : 1.0)

            if viewModel.isLiveResizingSandbox {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .semibold))
                    Text("已冻结画面 · 松手后自动按新尺寸重绘")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if case .mirrorDisconnected(let reason) = viewModel.lifecycleState {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.warning)
                    Text("投屏连接已断开（Android 沙箱仍在运行）")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                    HStack(spacing: 10) {
                        Button(viewModel.isReconnectingMirror ? "重连中…" : "重连投屏") {
                            Task { await viewModel.relaunchScrcpyWindow() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isReconnectingMirror)

                        Button("停止沙箱") {
                            Task { await viewModel.stopRuntime() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(18)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .background(Color.black)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    Task { await viewModel.sendSafeBack() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 11, weight: .semibold))
                        Text("返回")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .help("返回上一级（已在主界面时自动拦截，不会退出应用）")
            }

            ToolbarItem(placement: .principal) {
                Text("浪理财Lite")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.ink)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showResizePopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 11))
                        Text("\(Int(viewModel.windowGeometry.width))×\(Int(viewModel.windowGeometry.height)) · \(viewModel.config.display.dpi)ppi")
                            .font(.system(size: 11, design: .monospaced))
                    }
                }
                .popover(isPresented: $showResizePopover, arrowEdge: .bottom) {
                    HotDisplayPopoverView(viewModel: viewModel, palette: palette)
                }
                .help("Fold6 竖屏/展开预设与自定义宽高热生效")

                Button {
                    Task { await viewModel.toggleAlwaysOnTop() }
                } label: {
                    Image(systemName: viewModel.alwaysOnTop ? "pin.fill" : "pin")
                        .foregroundStyle(viewModel.alwaysOnTop ? palette.accent : palette.muted)
                }
                .help("固定独立窗口在最顶部")
            }
        }
    }
}

private struct HotDisplayPopoverView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Environment(\.dismiss) private var dismiss

    @State private var winWidthText: String = ""
    @State private var winHeightText: String = ""
    @State private var dispWidthText: String = ""
    @State private var dispHeightText: String = ""
    @State private var dpiText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("独立窗口尺寸与 Retina 精细度（热生效）")
                .font(.system(size: 12.5, weight: .semibold))

            // Fold6 专属双预设
            HStack(spacing: 8) {
                presetButton(
                    "Fold6 未展开（竖屏）",
                    subtitle: "968×2376 · 410ppi",
                    winW: 388,
                    winH: 950,
                    dispW: 968,
                    dispH: 2376,
                    dpi: 410
                )
                presetButton(
                    "Fold6 展开（大屏）",
                    subtitle: "1856×2160 · 374ppi",
                    winW: 742,
                    winH: 864,
                    dispW: 1856,
                    dispH: 2160,
                    dpi: 374
                )
            }

            Divider().overlay(palette.stroke)

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("窗口宽 (pt)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("742", text: $winWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("窗口高 (pt)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("864", text: $winHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Retina PPI")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("374", text: $dpiText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                }
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("虚拟屏宽 (px)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("1856", text: $dispWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("虚拟屏高 (px)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("2160", text: $dispHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("热生效") {
                    let ww = Double(winWidthText) ?? viewModel.windowGeometry.width
                    let wh = Double(winHeightText) ?? viewModel.windowGeometry.height
                    let dw = Int(dispWidthText) ?? viewModel.config.display.width
                    let dh = Int(dispHeightText) ?? viewModel.config.display.height
                    let dpi = Int(dpiText) ?? viewModel.config.display.dpi
                    dismiss()
                    Task {
                        await viewModel.applyHotDisplaySettings(
                            windowWidth: ww,
                            windowHeight: wh,
                            displayWidth: dw,
                            displayHeight: dh,
                            dpi: dpi
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            winWidthText = "\(Int(viewModel.windowGeometry.width))"
            winHeightText = "\(Int(viewModel.windowGeometry.height))"
            dispWidthText = "\(viewModel.config.display.width)"
            dispHeightText = "\(viewModel.config.display.height)"
            dpiText = "\(viewModel.config.display.dpi)"
        }
    }

    private func presetButton(
        _ title: String,
        subtitle: String,
        winW: Int,
        winH: Int,
        dispW: Int,
        dispH: Int,
        dpi: Int
    ) -> some View {
        Button {
            winWidthText = "\(winW)"
            winHeightText = "\(winH)"
            dispWidthText = "\(dispW)"
            dispHeightText = "\(dispH)"
            dpiText = "\(dpi)"
            dismiss()
            Task {
                await viewModel.applyHotDisplaySettings(
                    windowWidth: Double(winW),
                    windowHeight: Double(winH),
                    displayWidth: dispW,
                    displayHeight: dispH,
                    dpi: dpi
                )
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(7)
            .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.stroke, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
