import AppKit
import RuntimeCore
import SwiftUI

struct RuntimePalette {
    let dark: Bool

    init(_ scheme: ColorScheme) {
        self.dark = scheme == .dark
    }

    var window: Color { dark ? rgb(18, 18, 20) : rgb(244, 245, 247) }
    var surface: Color { dark ? rgb(28, 28, 30) : .white }
    var raised: Color { dark ? rgb(36, 36, 39) : rgb(250, 251, 252) }
    var stroke: Color { dark ? rgb(58, 58, 62) : rgb(225, 228, 232) }
    var ink: Color { dark ? rgb(245, 245, 247) : rgb(22, 24, 28) }
    var muted: Color { dark ? rgb(154, 156, 162) : rgb(106, 112, 122) }
    var ready: Color { dark ? rgb(125, 205, 158) : rgb(20, 142, 82) }
    var warning: Color { dark ? rgb(240, 185, 92) : rgb(202, 132, 18) }
    var error: Color { dark ? rgb(232, 128, 122) : rgb(206, 62, 56) }
    var accent: Color { dark ? rgb(118, 168, 245) : rgb(52, 120, 246) }

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }
}

struct ContentView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var showSidebar = true
    @State private var showConsole = false
    @State private var showProxySheet = false
    @State private var showHotUpdatePopover = false

    var body: some View {
        let palette = RuntimePalette(scheme)

        VStack(spacing: 0) {
            TopControlBar(
                viewModel: viewModel,
                palette: palette,
                showSidebar: $showSidebar,
                showConsole: $showConsole,
                showProxySheet: $showProxySheet,
                showHotUpdatePopover: $showHotUpdatePopover
            )

            Divider().overlay(palette.stroke)

            HStack(spacing: 0) {
                if showSidebar {
                    SidebarControlPanel(
                        viewModel: viewModel,
                        palette: palette,
                        showProxySheet: $showProxySheet
                    )
                    .frame(width: 268)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                    Divider().overlay(palette.stroke)
                }

                VStack(spacing: 0) {
                    StageView(viewModel: viewModel, palette: palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if showConsole {
                        Divider().overlay(palette.stroke)
                        ConsoleDrawerView(viewModel: viewModel, palette: palette)
                            .frame(height: 170)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .background(palette.window)
        .foregroundStyle(palette.ink)
        .animation(.snappy(duration: 0.2), value: showSidebar)
        .animation(.snappy(duration: 0.2), value: showConsole)
        .sheet(isPresented: $showProxySheet) {
            CustomProxySheet(viewModel: viewModel, palette: palette)
        }
        .sheet(isPresented: $viewModel.showAISettingsSheet) {
            AISettingsSheet(viewModel: viewModel, palette: palette)
        }
        .sheet(isPresented: $viewModel.showAIDiagnosisSheet) {
            AIDiagnosisSheet(viewModel: viewModel, palette: palette)
        }
        .fileImporter(
            isPresented: $viewModel.showLocalAPKImporter,
            allowedContentTypes: RuntimeViewModel.apkAllowedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    Task { await viewModel.installLocalAPK(from: url) }
                }
            case .failure(let error):
                viewModel.handleLocalAPKImportFailure(error)
            }
        }
        .task {
            await viewModel.onAppear()
        }
    }
}

// MARK: - 顶部控制栏

private struct TopControlBar: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Binding var showSidebar: Bool
    @Binding var showConsole: Bool
    @Binding var showProxySheet: Bool
    @Binding var showHotUpdatePopover: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button {
                showSidebar.toggle()
            } label: {
                Image(systemName: "sidebar.leading")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(showSidebar ? palette.ink : palette.muted)
                    .frame(width: 28, height: 28)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("折叠/展开控制面板")

            RuntimeBrandIcon(size: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text("浪理财Lite")
                    .font(.system(size: 13, weight: .semibold))
                Text(viewModel.statusMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }

            LifecycleBadge(state: viewModel.lifecycleState, palette: palette)

            Spacer(minLength: 8)

            // 网络代理切换菜单
            Menu {
                Button("直连网络 (NAT)") {
                    viewModel.setNetworkMode(.direct)
                }
                Button("Clash 代理 (10.0.2.2:7890)") {
                    viewModel.setNetworkMode(.clash(port: 7890))
                }
                Button("自定义代理…") {
                    showProxySheet = true
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.networkMode.isProxyEnabled ? "network.badge.shield.half.filled" : "network")
                        .font(.system(size: 11.5))
                    Text(networkShortLabel)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("切换沙箱网络模式")

            // 热升级检测角标
            Button {
                showHotUpdatePopover.toggle()
            } label: {
                ZStack(alignment: .topTrailing) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(viewModel.hasUpdateAvailable ? "有新版本" : (viewModel.installedVersionText ?? "热升级"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))

                    if viewModel.hasUpdateAvailable {
                        Circle()
                            .fill(palette.warning)
                            .frame(width: 7, height: 7)
                            .offset(x: 2, y: -2)
                    }
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showHotUpdatePopover, arrowEdge: .bottom) {
                HotUpdatePopoverView(viewModel: viewModel, palette: palette)
            }
            .help("检查热升级与 .llpatch 授权状态")

            // 独立沙盒窗口置顶开关
            Button {
                Task { await viewModel.toggleAlwaysOnTop() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.alwaysOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("置顶")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(viewModel.alwaysOnTop ? palette.accent : palette.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("将独立沙盒窗口固定在所有窗口最顶部")

            // 一键启动 / 重启沙箱
            Button {
                Task { await viewModel.startOrRestartRuntime() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: viewModel.lifecycleState.isActive ? "arrow.clockwise" : "play.fill")
                        .font(.system(size: 11))
                    Text(viewModel.lifecycleState.isActive ? "重启" : "启动沙箱")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(viewModel.lifecycleState == .starting)

            // 控制台日志开关
            Button {
                showConsole.toggle()
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(showConsole ? palette.accent : palette.muted)
                    .frame(width: 28, height: 28)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("展开/收起实时控制台日志")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.surface)
    }

    private var networkShortLabel: String {
        switch viewModel.networkMode {
        case .direct: return "直连"
        case .clash(let port): return "Clash:\(port)"
        case .custom(let host, let port): return "\(host):\(port)"
        }
    }
}

// MARK: - 侧边控制面板

private struct SidebarControlPanel: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Binding var showProxySheet: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ToolchainCheckView(viewModel: viewModel, palette: palette)

                RuntimeSpecCard(viewModel: viewModel, palette: palette, showProxySheet: $showProxySheet)

                HotUpdateSummaryCard(viewModel: viewModel, palette: palette)
            }
            .padding(12)
        }
        .background(palette.surface.opacity(0.65))
    }
}

// MARK: - 环境自检面板 (ToolchainCheckView)

struct ToolchainCheckView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette

    var body: some View {
        let status = viewModel.toolchainStatus
        let avdReady = status.existingAVDs.contains(viewModel.config.vm.avdName)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("环境自检")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    viewModel.refreshToolchain()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.muted)
                }
                .buttonStyle(.plain)
                .help("重新探测工具链")
            }

            VStack(spacing: 7) {
                ToolchainRow(
                    title: "M4 Hypervisor",
                    detail: status.isArm64Host ? "ARM64 原生" : "非 ARM64",
                    isReady: status.hasHypervisorSupport,
                    palette: palette
                )
                ToolchainRow(
                    title: "ADB",
                    detail: status.adbPath != nil ? "已就绪" : "未找到",
                    isReady: status.adbPath != nil,
                    palette: palette
                )
                ToolchainRow(
                    title: "Emulator",
                    detail: status.emulatorPath != nil ? "已就绪" : "未找到",
                    isReady: status.emulatorPath != nil,
                    palette: palette
                )
                ToolchainRow(
                    title: "Scrcpy",
                    detail: status.scrcpyPath != nil ? "已就绪" : "未找到",
                    isReady: status.scrcpyPath != nil,
                    palette: palette
                )
                ToolchainRow(
                    title: "AVD (\(viewModel.config.vm.avdName))",
                    detail: avdReady ? "已创建" : "待初始化",
                    isReady: avdReady,
                    palette: palette
                )
            }

            if !status.isReady || !avdReady {
                VStack(alignment: .leading, spacing: 6) {
                    Text("检测到缺失运行时组件，可一键初始化或复制命令到终端执行：")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.muted)

                    HStack(spacing: 6) {
                        Button {
                            Task { await viewModel.runSetupScript() }
                        } label: {
                            Text(viewModel.isRunningSetup ? "初始化中…" : "执行 setup-runtime")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isRunningSetup)

                        Button {
                            viewModel.copySetupCommand()
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .padding(6)
                                .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help("复制 ./scripts/setup-runtime.sh --auto-install")
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(11)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
    }
}

private struct ToolchainRow: View {
    let title: String
    let detail: String
    let isReady: Bool
    let palette: RuntimePalette

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isReady ? palette.ready : palette.warning)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
            Spacer()
            Text(detail)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(isReady ? palette.muted : palette.warning)
        }
    }
}

// MARK: - 沙箱配置摘要卡片

private struct RuntimeSpecCard: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Binding var showProxySheet: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("沙箱规格")
                .font(.system(size: 12, weight: .semibold))

            SpecRow(label: "硬件配额", value: "\(viewModel.config.vm.cores) 核 · \(viewModel.config.vm.memoryMB) MB", palette: palette)
            SpecRow(label: "GPU 通道", value: "\(viewModel.config.vm.gpuMode) (Metal)", palette: palette)
            SpecRow(
                label: "窗口尺寸",
                value: "\(Int(viewModel.windowGeometry.width))×\(Int(viewModel.windowGeometry.height))",
                palette: palette
            )
            SpecRow(label: "缩放模式", value: viewModel.scaleMode.displayName, palette: palette)

            Button {
                showProxySheet = true
            } label: {
                HStack {
                    Text("网络模式")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Text(viewModel.networkMode.description)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accent)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
    }
}

private struct SpecRow: View {
    let label: String
    let value: String
    let palette: RuntimePalette

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(palette.muted)
            Spacer()
            Text(value)
                .font(.system(size: 11, design: .monospaced))
        }
    }
}

// MARK: - 热升级摘要卡片

private struct HotUpdateSummaryCard: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("热升级双通道")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if viewModel.isCheckingUpdate || viewModel.isUpgrading {
                    ProgressView().controlSize(.small)
                }
            }

            SpecRow(label: "沙箱内版本", value: viewModel.installedVersionText ?? "未探测", palette: palette)
            SpecRow(label: "GitHub 最新", value: viewModel.latestVersionText ?? "未检查", palette: palette)
            SpecRow(
                label: ".llpatch 预授权",
                value: viewModel.inAppHotUpdateAuthorized ? "已授权" : "待授权",
                palette: palette
            )

            HStack(spacing: 6) {
                Button {
                    Task { await viewModel.checkForUpdates() }
                } label: {
                    Text("检查更新")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isCheckingUpdate || viewModel.isUpgrading)

                Button {
                    Task { await viewModel.performSilentUpgrade() }
                } label: {
                    Text("静默升级")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            viewModel.hasUpdateAvailable ? palette.accent : palette.raised,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(viewModel.hasUpdateAvailable ? Color.white : palette.ink)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.stroke, lineWidth: viewModel.hasUpdateAvailable ? 0 : 1))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isUpgrading || !viewModel.lifecycleState.isActive)
            }
        }
        .padding(11)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
    }
}

// MARK: - 沙箱运行舞台区 (StageView)

struct StageView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                palette.window

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(palette.stroke, lineWidth: 1)
                    )
                    .padding(16)

                VStack(spacing: 16) {
                    RuntimeBrandIcon(size: 64)

                    VStack(spacing: 6) {
                        Text(stageTitle)
                            .font(.system(size: 18, weight: .semibold))
                        Text(stageSubtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }

                    // 实时视窗几何与 scrcpy 状态胶囊
                    HStack(spacing: 8) {
                        StagePill(
                            icon: "rectangle.dashed",
                            text: "\(Int(viewModel.windowGeometry.width)) × \(Int(viewModel.windowGeometry.height))",
                            palette: palette
                        )
                        StagePill(
                            icon: "cpu",
                            text: "ARM64 · \(viewModel.config.vm.cores)C/\(viewModel.config.vm.memoryMB)MB",
                            palette: palette
                        )
                        StagePill(
                            icon: "gauge.with.dots.needle.67percent",
                            text: "\(viewModel.config.display.maxFps) fps",
                            palette: palette
                        )
                    }

                    // 主动作区
                    HStack(spacing: 10) {
                        if viewModel.lifecycleState.isActive || viewModel.isEmulatorAlive {
                            if !viewModel.isTargetAPKInstalled {
                                Button {
                                    Task { await viewModel.performSilentUpgrade() }
                                } label: {
                                    Label(
                                        viewModel.isUpgrading ? "正在安装 APK…" : "安装最新版 APK",
                                        systemImage: "arrow.down.circle.fill"
                                    )
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isUpgrading)

                                Button {
                                    viewModel.openLocalAPKImporter()
                                } label: {
                                    Label("选择本地 APK…", systemImage: "folder")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isUpgrading)
                            } else {
                                Button {
                                    Task { await viewModel.relaunchScrcpyWindow() }
                                } label: {
                                    Label(
                                        viewModel.isReconnectingMirror
                                            ? "正在重连投屏…"
                                            : (viewModel.lifecycleState.isMirroringDisconnected ? "重连投屏" : "聚焦 / 重连投屏"),
                                        systemImage: "macwindow.on.rectangle"
                                    )
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                                .disabled(viewModel.isReconnectingMirror)
                            }

                            Button {
                                Task { await viewModel.captureScreenshot() }
                            } label: {
                                Label("一键截屏", systemImage: "camera")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            if let screenshotURL = viewModel.lastScreenshotURL {
                                ShareLink(item: screenshotURL) {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            Button {
                                Task { await viewModel.startOrRestartRuntime() }
                            } label: {
                                Label(
                                    viewModel.lifecycleState == .starting ? "正在启动 Android 14 沙箱…" : "启动浪理财Lite 运行时",
                                    systemImage: "play.fill"
                                )
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(palette.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.lifecycleState == .starting)
                        }
                    }

                    // Quick Boot 快照与休眠控制条（Android 存活期间始终可用，包括投屏断开时）
                    if viewModel.lifecycleState.isActive || viewModel.isEmulatorAlive {
                        QuickBootControlBar(viewModel: viewModel, palette: palette)
                    }
                }
                .padding(32)
            }
        }
    }

    private var stageTitle: String {
        switch viewModel.lifecycleState {
        case .idle:
            return "Android App Runtime 就绪"
        case .starting:
            return "正在唤醒 ARM64 沙箱…"
        case .running:
            return "原生单窗口投屏运行中"
        case .mirrorDisconnected:
            return "投屏连接已断开（Android 沙箱仍在运行）"
        case .sleeping:
            return "沙箱已进入 Quick Boot 休眠"
        case .error(let message):
            return "运行时异常：\(message)"
        }
    }

    private var stageSubtitle: String {
        switch viewModel.lifecycleState {
        case .idle:
            return "依托 Apple Silicon Hypervisor.framework 零指令翻译运行 Android 14。独立窗口支持原生四边自由调整与 Retina 级画质。"
        case .starting:
            return "正在等待 sys.boot_completed、预授权 .llpatch 增量热升级并建立 scrcpy 握手。"
        case .running:
            return "拖动独立窗口边缘可冻结画面，松手后按最终像素单次重绘；内置安全返回键与 Fold6 双预设。"
        case .mirrorDisconnected(let reason):
            return "\(reason)。可点击「重连投屏」只替换当前投屏会话（保留当前页与账本），或点击「停止沙箱」。"
        case .sleeping:
            return "沙箱已挂起以释放 CPU/内存占用，点击唤醒即可从 Quick Boot 快照恢复。"
        case .error:
            return "请检查左侧环境自检灯或展开底部控制台日志查看详细输出。"
        }
    }
}

private struct StagePill: View {
    let icon: String
    let text: String
    let palette: RuntimePalette

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.muted)
            Text(text)
                .font(.system(size: 11, design: .monospaced))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.stroke, lineWidth: 1))
    }
}

private struct QuickBootControlBar: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette

    var body: some View {
        HStack(spacing: 8) {
            if viewModel.lifecycleState == .sleeping {
                Button {
                    Task { await viewModel.resumeFromWake() }
                } label: {
                    Label("唤醒恢复", systemImage: "sun.max")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.ready.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task { await viewModel.pauseForSleep() }
                } label: {
                    Label("休眠挂起", systemImage: "moon.zzz")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Button {
                Task { await viewModel.stopRuntime() }
            } label: {
                Label("停止沙箱", systemImage: "stop.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.error)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(palette.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }
}

// MARK: - 控制台日志抽屉

private struct ConsoleDrawerView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @State private var copiedLogs = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("运行时诊断日志")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("subsystem: com.longwishine.langlicai.runtime")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(palette.muted)
                Spacer()
                Button {
                    viewModel.copyLogs()
                    copiedLogs = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedLogs = false
                    }
                } label: {
                    Label(copiedLogs ? "已复制" : "复制日志", systemImage: copiedLogs ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(copiedLogs ? palette.ready : palette.accent)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.consoleLogs.isEmpty)

                Button("打开系统控制台") {
                    viewModel.openConsoleApp()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(palette.accent)

                Button("清空") {
                    viewModel.clearLogs()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(palette.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(palette.surface)

            Divider().overlay(palette.stroke)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(viewModel.consoleLogs.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(palette.ink)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(10)
                }
                .background(palette.window)
                .onChange(of: viewModel.consoleLogs.count) { _, newCount in
                    if newCount > 0 {
                        proxy.scrollTo(newCount - 1, anchor: .bottom)
                    }
                }
            }
        }
    }
}

// MARK: - 辅助弹窗与品牌图标

private struct HotUpdatePopoverView: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("浪理财双通道热升级")
                .font(.system(size: 13, weight: .semibold))

            Text("• 通道 A：启动时自动执行 appops 预授权，100% 兼容应用内 .llpatch 增量补丁。\n• 通道 B：宿主直连 GitHub Releases，支持保留 SQLite 账本静默覆盖升级。")
                .font(.system(size: 11))
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack {
                Text("当前版本：\(viewModel.installedVersionText ?? "未知")")
                    .font(.system(size: 11, design: .monospaced))
                Spacer()
                Text("最新：\(viewModel.latestVersionText ?? "未知")")
                    .font(.system(size: 11, design: .monospaced))
            }

            HStack(spacing: 8) {
                Button("预授权 .llpatch") {
                    Task { await viewModel.reauthorizeInAppHotUpdate() }
                }
                .disabled(!viewModel.lifecycleState.isActive)

                Button("静默覆盖升级") {
                    Task { await viewModel.performSilentUpgrade() }
                }
                .disabled(viewModel.isUpgrading || !viewModel.lifecycleState.isActive)
            }
        }
        .padding(14)
        .frame(width: 310)
    }
}

private struct CustomProxySheet: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Environment(\.dismiss) private var dismiss

    @State private var host: String = "10.0.2.2"
    @State private var portText: String = "7890"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配置沙箱网络代理")
                .font(.system(size: 15, weight: .semibold))

            Text("Clash / Mihomo 运行在宿主机时，沙箱内请使用 10.0.2.2 访问宿主机回环代理。")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.muted)

            HStack(spacing: 8) {
                TextField("代理主机", text: $host)
                    .textFieldStyle(.roundedBorder)
                TextField("端口", text: $portText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 84)
            }

            HStack {
                Button("恢复直连") {
                    viewModel.setNetworkMode(.direct)
                    dismiss()
                }
                Spacer()
                Button("取消") { dismiss() }
                Button("应用代理") {
                    let port = Int(portText) ?? 7890
                    if host == "10.0.2.2" {
                        viewModel.setNetworkMode(.clash(port: port))
                    } else {
                        viewModel.setNetworkMode(.custom(host: host, port: port))
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 360)
        .onAppear {
            if let addr = viewModel.networkMode.proxyAddress {
                host = addr.host
                portText = String(addr.port)
            }
        }
    }
}

private struct LifecycleBadge: View {
    let state: RuntimeLifecycleState
    let palette: RuntimePalette

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6.5, height: 6.5)
            Text(state.badgeText)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.muted)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(palette.raised, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.stroke, lineWidth: 1))
    }

    private var dotColor: Color {
        switch state {
        case .idle: return palette.muted
        case .starting: return palette.warning
        case .running: return palette.ready
        case .mirrorDisconnected: return palette.warning
        case .sleeping: return palette.accent
        case .error: return palette.error
        }
    }
}

struct RuntimeBrandIcon: View {
    let size: CGFloat

    var body: some View {
        Group {
            if let nsImage = Self.loadLiteWaveImage() {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            } else {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }

    private static func loadLiteWaveImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "LiteWave", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }

        let bundleName = "LangLiCai_LangLiCai.bundle"
        let candidateBundleURLs: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(bundleName)
        ]

        for bundleURL in candidateBundleURLs.compactMap({ $0 }) {
            if let resourceBundle = Bundle(url: bundleURL),
               let url = resourceBundle.url(forResource: "LiteWave", withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                return image
            }
        }
        return nil
    }
}

// MARK: - DeepSeek AI Key 设置与日志诊断弹窗

private struct AISettingsSheet: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyInput: String = ""
    @State private var modelInput: String = RuntimeAIDiagnostician.defaultModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.accent)
                Text("DeepSeek AI 日志诊断配置")
                    .font(.system(size: 15, weight: .semibold))
            }

            Text("输入你自己的 DeepSeek API Key。Key 仅保存在本地设备偏好设置中，诊断时仅发送控制台日志与运行时环境上下文至 DeepSeek 官方接口，不包含任何个人账本数据。")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("DeepSeek API Key")
                    .font(.system(size: 11.5, weight: .medium))
                SecureField("sk-...", text: $apiKeyInput)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("诊断模型")
                    .font(.system(size: 11.5, weight: .medium))
                Picker("模型", selection: $modelInput) {
                    Text("deepseek-chat (快速排查推荐)").tag("deepseek-chat")
                    Text("deepseek-reasoner (深度推理)").tag("deepseek-reasoner")
                }
                .pickerStyle(.segmented)
            }

            HStack {
                if viewModel.hasDeepSeekAPIKey {
                    Button("清除 Key", role: .destructive) {
                        apiKeyInput = ""
                        viewModel.saveDeepSeekSettings(apiKey: "", model: modelInput)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    viewModel.saveDeepSeekSettings(apiKey: apiKeyInput, model: modelInput)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            apiKeyInput = viewModel.deepSeekAPIKey
            modelInput = viewModel.deepSeekModel
        }
    }
}

private struct AIDiagnosisSheet: View {
    @ObservedObject var viewModel: RuntimeViewModel
    let palette: RuntimePalette
    @Environment(\.dismiss) private var dismiss

    @State private var followUpQuestion: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text("DeepSeek 运行时 AI 诊断")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Key 设置") {
                    dismiss()
                    viewModel.showAISettingsSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                TextField("可选：补充描述你遇到的问题（如：镜像下载一直不动、scrcpy 黑屏）", text: $followUpQuestion)
                    .textFieldStyle(.roundedBorder)
                Button("重新诊断") {
                    let q = followUpQuestion
                    Task { await viewModel.runAIDiagnosis(question: q) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isDiagnosing)
            }

            Divider().overlay(palette.stroke)

            if viewModel.isDiagnosing {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在结合项目架构、工具链状态与最近 \(min(viewModel.consoleLogs.count, 120)) 条日志分析原因…")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.aiDiagnosisError {
                VStack(alignment: .leading, spacing: 8) {
                    Label("诊断请求失败", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.error)
                    Text(error)
                        .font(.system(size: 12))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if let report = viewModel.aiDiagnosisReport {
                ScrollView {
                    Text(report.summary)
                        .font(.system(size: 12.5))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Text("模型: \(report.model) · Tokens: \(report.promptTokens ?? 0) / \(report.completionTokens ?? 0)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.muted)
                    Spacer()
                    Button("复制报告") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report.summary, forType: .string)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                Text("点击「重新诊断」开始分析当前日志。")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack {
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 460)
    }
}
