import Foundation
import SwiftUI

struct OverviewTokenPool: View {
    var preview = false
    let open: (String) async -> Void
    @AppStorage("overview.tokenMarket") private var market = Market.us
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rows: [[String]] = []
    @State private var distance: Double = 0
    @State private var startedAt: TimeInterval?
    @Environment(\.scenePhase) private var scenePhase
    private let pitch = 74.0
    private let speed = 14.8

    private var moving: Bool {
        !preview && !reduceMotion && !hovering && opening == nil && scenePhase == .active
    }

    private struct Slot: Identifiable {
        let id: Int
        let symbol: String
        let leading: CGFloat
    }
    @State private var hovering = false
    @State private var opening: String?

    private enum Market: String, CaseIterable {
        case us = "美股"
        case china = "沪深"
        case hongKong = "港股"

        var symbols: [String] {
            switch self {
            case .us: return Self.usSymbols
            case .china: return Self.chinaSymbols
            case .hongKong: return [
                "HK00700", "HK01398", "HK02015", "HK01299", "HK00688", "HK03968",
                "HK09988", "HK00005", "HK09866", "HK02020", "HK02359", "HK01810",
                "HK03690", "HK01024", "HK09868", "HK00883", "HK00175", "HK02628",
                "HK02318", "HK00388", "HK02331", "HK01093", "HK01919", "HK01211"
            ]
            }
        }

        private static let usSymbols = load("token_pool_us")
        private static let chinaSymbols = load("token_pool_cn")

        private static func load(_ resource: String) -> [String] {
            guard let url = Bundle.module.url(forResource: resource, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let entries = try? JSONDecoder().decode([String].self, from: data) else { return [] }
            var seen: Set<String> = []
            return entries.filter { !$0.isEmpty && seen.insert($0).inserted }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("股票池").font(.headline)
                Spacer()
                Button("下一组", systemImage: "arrow.right") { advance() }
                    .labelStyle(.iconOnly).help("下一组")
                Picker("股票池市场", selection: $market) {
                    ForEach(Market.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).fixedSize()
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { _ in
                GeometryReader { geometry in
                    let available = displayedRows
                    let travel = currentDistance
                    VStack(spacing: 6) {
                        ForEach(available.indices, id: \.self) { index in
                            let slots = visibleSlots(row: available[index], rowIndex: index,
                                                     width: geometry.size.width, travel: travel)
                            ZStack(alignment: .topLeading) {
                                ForEach(slots) { slot in
                                    token(slot.symbol).offset(x: slot.leading)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .frame(height: 38)
                            .clipped()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(height: 174)
            .clipped()
            .onHover { hovering = $0 }
        }
        .padding(14)
        .litePanel(18)
        .task(id: market) {
            guard !preview else { return }
            var next = Array(repeating: [String](), count: 4)
            for (index, symbol) in market.symbols.shuffled().enumerated() {
                next[index % next.count].append(symbol)
            }
            rows = next
            distance = 0
            startedAt = moving ? ProcessInfo.processInfo.systemUptime : nil
        }
        .onChange(of: moving) { _, active in
            distance = currentDistance
            startedAt = active ? ProcessInfo.processInfo.systemUptime : nil
        }
        .onDisappear {
            distance = currentDistance
            startedAt = nil
        }
        .task(id: opening) {
            guard let symbol = opening else { return }
            await open(symbol)
            if !Task.isCancelled { opening = nil }
        }
    }

    private var displayedRows: [[String]] {
        guard preview else { return rows }
        let symbols = Market.us.symbols
        return (0..<4).map { row in
            symbols.enumerated().compactMap { $0.offset % 4 == row ? $0.element : nil }
        }
    }

    private var currentDistance: Double {
        guard let startedAt else { return distance }
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        return distance + max(0, elapsed) * speed
    }

    private func visibleSlots(row: [String], rowIndex: Int, width: CGFloat, travel: Double) -> [Slot] {
        guard !row.isEmpty, width > 0 else { return [] }
        let direction = rowIndex.isMultiple(of: 2) ? 1.0 : -1.0
        let position = travel * direction
        let first = Int(floor(position / pitch))
        let leading = Double(first) * pitch - position
        let count = Int(ceil(Double(width) / pitch)) + 1
        return (0..<count).map { offset in
            let index = first + offset
            let wrapped = (index % row.count + row.count) % row.count
            return Slot(id: index, symbol: row[wrapped], leading: leading + Double(offset) * pitch)
        }
    }

    private func token(_ symbol: String) -> some View {
        Button {
            opening = symbol
        } label: {
            ZStack {
                LiteMark(symbol: symbol, size: 34)
                    .opacity(opening == symbol ? 0.28 : 1)
                if opening == symbol { ProgressView().controlSize(.mini) }
            }
            .frame(width: 68, height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(opening != nil)
        .help(symbol)
        .accessibilityLabel("查看 " + symbol)
    }

    private func advance() {
        distance = currentDistance + pitch
        if moving { startedAt = ProcessInfo.processInfo.systemUptime }
    }
}
