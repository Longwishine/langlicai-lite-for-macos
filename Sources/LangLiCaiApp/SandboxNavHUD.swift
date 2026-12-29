import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import RuntimeCore
import SwiftUI

/// 独立沙盒窗口顶部集成栏控制器
/// - 已授予定位权限（辅助功能）时：scrcpy 以无边框运行，顶部栏与画面 0px 贴合，拖动顶部栏同步移动整个沙盒窗口（绝不断开）。
/// - 未授予权限时：自动保留 scrcpy 原生标题栏并高频跟随，避免拖动断开，同时在栏内提供一键授权入口。
@MainActor
final class SandboxNavHUDController {
    private var panel: NSPanel?
    private var trackingTask: Task<Void, Never>?
    private var lastTrackedRect: CGRect?
    private var activePID: Int32?

    private let barHeight: CGFloat = 34

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func attach(toScrcpyPID pid: Int32, viewModel: RuntimeViewModel) {
        detach()
        self.activePID = pid

        let barView = SandboxUnifiedTopBarView(
            viewModel: viewModel,
            onDragDelta: { [weak self] deltaX, deltaY in
                self?.moveAttachedWindowPair(byCocoaDeltaX: deltaX, deltaY: deltaY)
            }
        )
        let hostingController = NSHostingController(rootView: barView)

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: max(360, viewModel.windowGeometry.width), height: barHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hostingController
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // 禁止 AppKit 自行拖动背景导致与 scrcpy 窗口分离，统一由 onDragDelta 同步移动
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = viewModel.alwaysOnTop ? .floating : .normal

        self.panel = panel
        self.lastTrackedRect = nil

        syncPosition(forScrcpyPID: pid, alwaysOnTop: viewModel.alwaysOnTop)
        panel.orderFront(nil)

        trackingTask = Task { @MainActor [weak self, weak viewModel] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self, let viewModel else { break }
                self.syncPosition(forScrcpyPID: pid, alwaysOnTop: viewModel.alwaysOnTop)
            }
        }
    }

    func updateAlwaysOnTop(_ enabled: Bool) {
        panel?.level = enabled ? .floating : .normal
    }

    func detach() {
        trackingTask?.cancel()
        trackingTask = nil
        activePID = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        lastTrackedRect = nil
    }

    /// 拖动顶部栏时，同时移动顶部栏与 scrcpy 独立窗口（Quartz 同坐标系，0 延迟同步）
    private func moveAttachedWindowPair(byCocoaDeltaX dx: CGFloat, deltaY dy: CGFloat) {
        guard let panel, let pid = activePID,
              let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            return
        }

        var nextFrame = panel.frame
        nextFrame.origin.x += dx
        nextFrame.origin.y += dy
        panel.setFrame(nextFrame, display: true)
        lastTrackedRect = nextFrame

        // 同步移动 scrcpy 窗口到顶部栏正下方（Quartz 原点在左上角）
        let scrcpyQuartzPoint = CGPoint(
            x: nextFrame.origin.x,
            y: primaryScreenHeight - nextFrame.origin.y
        )
        Self.moveScrcpyWindow(pid: pid, toQuartzOrigin: scrcpyQuartzPoint)
    }

    private func syncPosition(forScrcpyPID pid: Int32, alwaysOnTop: Bool) {
        guard let panel else { return }
        panel.level = alwaysOnTop ? .floating : .normal

        guard let quartzBounds = Self.findWindowBounds(forPID: pid),
              let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            // 原生窗口最小化或不可见时自动隐藏顶部工具条
            if panel.isVisible {
                panel.orderOut(nil)
            }
            return
        }

        let scrcpyTopCocoaY = primaryScreenHeight - quartzBounds.origin.y
        let targetWidth = max(320, quartzBounds.width)
        let targetFrame = NSRect(
            x: quartzBounds.origin.x,
            y: scrcpyTopCocoaY,
            width: targetWidth,
            height: barHeight
        )

        if lastTrackedRect != targetFrame {
            panel.setFrame(targetFrame, display: true)
            lastTrackedRect = targetFrame
        }
        if !panel.isVisible {
            panel.orderFront(nil)
        }
    }

    private static func moveScrcpyWindow(pid: Int32, toQuartzOrigin point: CGPoint) {
        guard AXIsProcessTrusted() else { return }
        let appElement = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
        guard result == .success, let windows = windowsRef as? [AXUIElement], let mainWindow = windows.first else {
            return
        }
        var mutablePoint = point
        if let positionValue = AXValueCreate(.cgPoint, &mutablePoint) {
            AXUIElementSetAttributeValue(mainWindow, kAXPositionAttribute as CFString, positionValue)
        }
    }

    private static func findWindowBounds(forPID pid: Int32) -> CGRect? {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        var bestRect: CGRect?
        var bestArea: CGFloat = 0

        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int32,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            let area = rect.width * rect.height
            if rect.width >= 160, rect.height >= 160, area > bestArea {
                bestArea = area
                bestRect = rect
            }
        }
        return bestRect
    }
}

private struct SandboxUnifiedTopBarView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let onDragDelta: (CGFloat, CGFloat) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var showResizePopover = false
    @State private var lastDragTranslation: CGSize = .zero

    var body: some View {
        let palette = RuntimePalette(scheme)

        HStack(spacing: 8) {
            // 唯一金刚键：安全返回（若处于主页根界面将自动拦截，不会退出应用）
            Button {
                Task { await viewModel.sendSafeBack() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("返回")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.stroke, lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .help("返回上一级（已在主界面时自动拦截，不会退出应用）")

            Spacer(minLength: 4)

            // 右侧：Fold6 预设/自定义宽高热生效 + 置顶
            HStack(spacing: 5) {
                Button {
                    showResizePopover.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 10))
                        Text("\(Int(viewModel.windowGeometry.width))×\(Int(viewModel.windowGeometry.height)) · \(viewModel.config.display.dpi)ppi")
                            .font(.system(size: 10.5, design: .monospaced))
                    }
                    .foregroundStyle(palette.muted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(palette.stroke, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showResizePopover, arrowEdge: .bottom) {
                    HotDisplayPopoverView(viewModel: viewModel, palette: palette)
                }
                .help("Fold6 竖屏/展开预设与自定义宽高热生效")

                Button {
                    Task { await viewModel.toggleAlwaysOnTop() }
                } label: {
                    Image(systemName: viewModel.alwaysOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(viewModel.alwaysOnTop ? palette.accent : palette.muted)
                        .frame(width: 24, height: 22)
                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.stroke, lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .help("固定独立窗口在最顶部")
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 8,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 8,
                style: .continuous
            )
            .fill(palette.surface)
        )
        .overlay(
            UnevenRoundedRectangle(
                topLeadingRadius: 8,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 8,
                style: .continuous
            )
            .strokeBorder(palette.stroke, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let dx = value.translation.width - lastDragTranslation.width
                    let dy = value.translation.height - lastDragTranslation.height
                    lastDragTranslation = value.translation
                    if SandboxNavHUDController.isAccessibilityTrusted {
                        onDragDelta(dx, -dy)
                    }
                }
                .onEnded { _ in
                    lastDragTranslation = .zero
                }
        )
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
