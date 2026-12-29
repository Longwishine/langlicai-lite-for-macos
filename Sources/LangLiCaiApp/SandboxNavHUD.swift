import AppKit
import CoreGraphics
import Foundation
import RuntimeCore
import SwiftUI

/// 紧贴独立沙盒窗口顶部的内置三大金刚键悬浮工具条
/// 使用 `.nonactivatingPanel` 确保点击返回/主页/多任务时不会抢走 scrcpy 窗口输入焦点
@MainActor
final class SandboxNavHUDController {
    private var panel: NSPanel?
    private var trackingTask: Task<Void, Never>?
    private var lastTrackedRect: CGRect?

    private let hudHeight: CGFloat = 36

    func attach(toScrcpyPID pid: Int32, viewModel: RuntimeViewModel) {
        detach()

        let hudView = SandboxNavHUDView(viewModel: viewModel)
        let hostingController = NSHostingController(rootView: hudView)

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: max(320, viewModel.windowGeometry.width), height: hudHeight),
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

        // 立即同步一次位置并周期性追踪 scrcpy 独立窗口移动/缩放
        syncPosition(forScrcpyPID: pid, alwaysOnTop: viewModel.alwaysOnTop)
        panel.orderFront(nil)

        trackingTask = Task { @MainActor [weak self, weak viewModel] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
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

        // 将 Quartz (左上角原点) 转换为 Cocoa (左下角原点)，紧贴独立窗口正上方
        let scrcpyTopCocoaY = primaryScreenHeight - quartzBounds.origin.y
        let targetWidth = max(280, quartzBounds.width)
        let targetFrame = NSRect(
            x: quartzBounds.origin.x,
            y: scrcpyTopCocoaY + 2,
            width: targetWidth,
            height: hudHeight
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

private struct SandboxNavHUDView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = RuntimePalette(scheme)

        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(palette.ready)
                    .frame(width: 6, height: 6)
                Text("浪理财Lite")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.ink)
            }
            .padding(.leading, 4)

            Spacer(minLength: 4)

            // 安卓三大金刚键：返回 / 主页 / 多任务
            HStack(spacing: 4) {
                NavKeyButton(
                    icon: "chevron.backward",
                    title: "返回",
                    palette: palette
                ) {
                    Task { await viewModel.sendAndroidKey(.back) }
                }
                .help("Android 返回 (Back)")

                NavKeyButton(
                    icon: "circle",
                    title: "主页",
                    palette: palette
                ) {
                    Task { await viewModel.sendAndroidKey(.home) }
                }
                .help("Android 主页 (Home)")

                NavKeyButton(
                    icon: "square.on.square",
                    title: "多任务",
                    palette: palette
                ) {
                    Task { await viewModel.sendAndroidKey(.appSwitch) }
                }
                .help("Android 多任务 (Recents)")
            }

            Spacer(minLength: 4)

            Button {
                Task { await viewModel.toggleAlwaysOnTop() }
            } label: {
                Image(systemName: viewModel.alwaysOnTop ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.alwaysOnTop ? palette.accent : palette.muted)
                    .frame(width: 24, height: 24)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("固定独立沙盒窗口在最顶部")
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.stroke, lineWidth: 1)
        )
    }
}

private struct NavKeyButton: View {
    let icon: String
    let title: String
    let palette: RuntimePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.stroke, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
