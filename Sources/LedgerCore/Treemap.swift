import CoreGraphics
import Foundation

public enum Treemap {
    public static func layout(_ weights: [Double], in bounds: CGRect) -> [CGRect] {
        guard !weights.isEmpty, bounds.width > 0, bounds.height > 0 else { return [] }
        let fallback = weights.filter { $0.isFinite && $0 > 0 }.min().map { $0 / 4 } ?? 1
        let clean = weights.map { $0.isFinite && $0 > 0 ? $0 : fallback }
        let sorted = clean.indices.sorted {
            clean[$0] == clean[$1] ? $0 < $1 : clean[$0] > clean[$1]
        }
        let maximum = sorted.first.map { clean[$0] } ?? 1
        let normalized = sorted.map { clean[$0] / maximum }
        let ratio = Double(bounds.width * bounds.height) / normalized.reduce(0, +)
        let areas = normalized.map { $0 * ratio }
        var output = [CGRect](repeating: .zero, count: weights.count)
        var remaining = bounds
        var first = 0
        while first < areas.count {
            let vertical = remaining.width >= remaining.height
            let side = Double(min(remaining.width, remaining.height))
            let extent = Double(max(remaining.width, remaining.height))
            guard side > 0 else { break }
            func worst(_ total: Double, through last: Int) -> Double {
                let factor = total * total / (side * side)
                return max(areas[first] / factor, factor / areas[last])
            }
            var end = first
            var sum = areas[first]
            while end + 1 < areas.count, worst(sum + areas[end + 1], through: end + 1) <= worst(sum, through: end) {
                end += 1
                sum += areas[end]
            }
            let length = end == areas.count - 1 ? extent : min(sum / side, extent)
            guard length > 0 else { break }
            var offset = 0.0
            for index in first...end {
                let span = max(0, index == end ? side - offset : min(areas[index] / length, side - offset))
                output[sorted[index]] = vertical
                    ? CGRect(x: remaining.minX, y: remaining.minY + offset, width: length, height: span)
                    : CGRect(x: remaining.minX + offset, y: remaining.minY, width: span, height: length)
                offset += span
            }
            remaining = remaining.divided(atDistance: length, from: vertical ? .minXEdge : .minYEdge).remainder
            first = end + 1
        }
        return output
    }
}
