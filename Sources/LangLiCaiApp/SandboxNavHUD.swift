import AppKit
import CoreGraphics
import Foundation
import RuntimeCore
import SwiftUI

/// 集成在无边框独立沙盒窗口正上方的原生顶部标题栏
/// 配合 `--window-borderless` 0px 贴合，内含原生关闭按钮、唯一返回金刚键、自定义宽高/PPI 热生效与置顶开关
@MainActor
final class SandboxNavHUDController {
    private var panel: NSPanel?
    private var trackingTask: Task<Void, Never>?
    private var lastTrackedRect: CGRect?

    private let barHeight: CGFloat = 34

    func attach(toScrcpyPID pid: Int32, viewModel: RuntimeViewModel) {
        detach()

        let barView = SandboxUnifiedTopBarView(viewModel: viewModel)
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
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = viewModel.alwaysOnTop ? .floating : .normal

        self.panel = panel
        self.lastTrackedRect = nil

        syncPosition(forScrcpyPID: pid, alwaysOnTop: viewModel.alwaysOnTop)
        panel.orderFront(nil)

        trackingTask = Task { @MainActor [weak self, weak viewModel] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(180))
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
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        lastTrackedRect = nil
    }

    private func syncPosition(forScrcpyPID pid: Int32, alwaysOnTop: Bool) {
        guard let panel else { return }
        panel.level = alwaysOnTop ? .floating : .normal

        guard let quartzBounds = Self.findWindowBounds(forPID: pid),
              let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            return
        }

        // 0px 无缝贴合在无边框 scrcpy 画面正上方，视觉上合为同一个原生独立窗口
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
    @Environment(\.colorScheme) private var scheme
    @State private var showResizePopover = false

    var body: some View {
        let palette = RuntimePalette(scheme)

        HStack(spacing: 8) {
            // 左侧：原生关闭圆点 + 窗口标题
            HStack(spacing: 7) {
                Button {
                    Task { await viewModel.closeSandboxWindowOnly() }
                } label: {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.37, blue: 0.34))
                        .frame(width: 11, height: 11)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .help("关闭独立沙盒窗口")

                Text("浪理财Lite")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.ink)
            }

            Spacer(minLength: 4)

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

            // 右侧：自定义宽高/PPI 热生效 + 置顶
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
                .help("自定义独立窗口宽高与 Retina PPI（热生效）")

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
                topLeadingRadius: 10,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 10,
                style: .continuous
            )
            .fill(palette.surface)
        )
        .overlay(
            UnevenRoundedRectangle(
                topLeadingRadius: 10,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 10,
                style: .continuous
            )
            .strokeBorder(palette.stroke, lineWidth: 1)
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

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("窗口宽 (pt)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("800", text: $winWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("窗口高 (pt)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("600", text: $winHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Retina PPI")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("300", text: $dpiText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                }
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("虚拟屏宽 (px)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("1600", text: $dispWidthText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 118)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("虚拟屏高 (px)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)
                    TextField("1200", text: $dispHeightText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 118)
                }
            }

            HStack(spacing: 6) {
                presetButton("视网膜 4:3", winW: 800, winH: 600, dispW: 1600, dispH: 1200, dpi: 300)
                presetButton("竖屏高精", winW: 460, winH: 820, dispW: 1170, dispH: 2080, dpi: 360)
                presetButton("宽屏看板", winW: 1080, winH: 720, dispW: 2160, dispH: 1440, dpi: 300)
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
        .frame(width: 288)
        .onAppear {
            winWidthText = "\(Int(viewModel.windowGeometry.width))"
            winHeightText = "\(Int(viewModel.windowGeometry.height))"
            dispWidthText = "\(viewModel.config.display.width)"
            dispHeightText = "\(viewModel.config.display.height)"
            dpiText = "\(viewModel.config.display.dpi)"
        }
    }

    private func presetButton(_ title: String, winW: Int, winH: Int, dispW: Int, dispH: Int, dpi: Int) -> some View {
        Button(title) {
            winWidthText = "\(winW)"
            winHeightText = "\(winH)"
            dispWidthText = "\(dispW)"
            dispHeightText = "\(dispH)"
            dpiText = "\(dpi)"
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }
}
