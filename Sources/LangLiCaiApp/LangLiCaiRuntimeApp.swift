import AppKit
import RuntimeCore
import SwiftUI

@main
struct LangLiCaiRuntimeApp: App {
    @StateObject private var viewModel = RuntimeViewModel()
    @AppStorage("appearance.mode") private var appearance = "system"

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup("浪理财Lite") {
            ContentView(viewModel: viewModel)
                .frame(
                    minWidth: WindowGeometry.minimumWidth,
                    minHeight: WindowGeometry.minimumHeight
                )
                .background(
                    WindowAccessor(
                        scaleMode: viewModel.scaleMode,
                        geometry: viewModel.windowGeometry,
                        onGeometryChange: { newGeometry in
                            viewModel.updateWindowGeometry(newGeometry)
                        }
                    )
                )
                .preferredColorScheme(colorScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(
            width: viewModel.windowGeometry.width,
            height: viewModel.windowGeometry.height
        )
        .commands {
            CommandMenu("沙箱") {
                Button(viewModel.lifecycleState.isActive ? "重启沙箱" : "启动沙箱") {
                    Task { await viewModel.startOrRestartRuntime() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("停止沙箱") {
                    Task { await viewModel.stopRuntime() }
                }
                .disabled(!viewModel.lifecycleState.isActive)

                Divider()

                Picker("窗口缩放模式", selection: Binding(
                    get: { viewModel.scaleMode },
                    set: { viewModel.setScaleMode($0) }
                )) {
                    ForEach(WindowScaleMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            CommandMenu("外观") {
                Picker("颜色模式", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
            }
        }
    }
}

/// 桥接 NSWindow，支持无极自由缩放、9:16 比例锁动态切换与窗口几何持久化
struct WindowAccessor: NSViewRepresentable {
    let scaleMode: WindowScaleMode
    let geometry: WindowGeometry
    let onGeometryChange: (WindowGeometry) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onGeometryChange: onGeometryChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.attach(to: window, initialGeometry: geometry, scaleMode: scaleMode)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onGeometryChange = onGeometryChange
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            if !context.coordinator.isAttached {
                context.coordinator.attach(to: window, initialGeometry: geometry, scaleMode: scaleMode)
            } else {
                context.coordinator.applyScaleMode(scaleMode, to: window)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var onGeometryChange: (WindowGeometry) -> Void
        private(set) var isAttached = false
        private weak var observedWindow: NSWindow?
        private var resizeObserver: NSObjectProtocol?
        private var moveObserver: NSObjectProtocol?
        private var isApplyingProgrammaticChange = false
        private var lastScaleMode: WindowScaleMode?

        init(onGeometryChange: @escaping (WindowGeometry) -> Void) {
            self.onGeometryChange = onGeometryChange
        }

        deinit {
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
            if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        }

        func attach(to window: NSWindow, initialGeometry: WindowGeometry, scaleMode: WindowScaleMode) {
            guard !isAttached else { return }
            isAttached = true
            observedWindow = window

            window.isRestorable = false
            window.minSize = NSSize(
                width: WindowGeometry.minimumWidth,
                height: WindowGeometry.minimumHeight
            )
            window.maxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.resizable)

            isApplyingProgrammaticChange = true
            let normalized = initialGeometry.normalized(for: scaleMode)
            var frame = window.frame
            frame.size = NSSize(width: normalized.width, height: normalized.height)
            if let x = normalized.x, let y = normalized.y {
                frame.origin = NSPoint(x: x, y: y)
            }
            window.setFrame(frame, display: true)
            applyScaleMode(scaleMode, to: window)
            isApplyingProgrammaticChange = false

            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reportGeometry()
                }
            }

            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reportGeometry()
                }
            }
        }

        func applyScaleMode(_ scaleMode: WindowScaleMode, to window: NSWindow) {
            guard lastScaleMode != scaleMode else { return }
            lastScaleMode = scaleMode

            switch scaleMode {
            case .freeform:
                window.resizeIncrements = NSSize(width: 1, height: 1)
            case .aspectLocked:
                window.aspectRatio = NSSize(width: 9, height: 16)
                isApplyingProgrammaticChange = true
                let current = WindowGeometry(
                    width: Double(window.frame.width),
                    height: Double(window.frame.height),
                    x: Double(window.frame.origin.x),
                    y: Double(window.frame.origin.y)
                ).normalized(for: .aspectLocked)
                var frame = window.frame
                frame.size = NSSize(width: current.width, height: current.height)
                window.setFrame(frame, display: true, animate: true)
                isApplyingProgrammaticChange = false
                reportGeometry()
            }
        }

        private func reportGeometry() {
            guard !isApplyingProgrammaticChange, let window = observedWindow else { return }
            let frame = window.frame
            let updated = WindowGeometry(
                width: Double(frame.width),
                height: Double(frame.height),
                x: Double(frame.origin.x),
                y: Double(frame.origin.y)
            )
            onGeometryChange(updated)
        }
    }
}
