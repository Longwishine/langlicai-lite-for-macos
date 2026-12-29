import Foundation

public enum MarketWeather {
    public struct Sample: Sendable {
        public let change: Double
        public let weight: Double
        public init(change: Double, weight: Double = 1) {
            self.change = change
            self.weight = weight
        }
    }

    public struct Score: Sendable {
        public let temperature: Int
        public let label: String
        public let count: Int
        public let positiveCount: Int
    }

    public static func score(_ input: [Sample], holdings: Bool = false) -> Score? {
        let samples = input.filter { $0.change.isFinite && $0.weight.isFinite && $0.weight > 0 }
        guard let maxWeight = samples.map(\.weight).max(),
              let worst = samples.map(\.change).min() else { return nil }
        let positive = samples.filter { $0.change >= 0 }.count
        let total = samples.reduce(0) { $0 + $1.weight / maxWeight }
        let average = samples.reduce(0) { $0 + $1.change * ($1.weight / maxWeight) } / total
        let variance = samples.reduce(0.0) { sum, sample in
            let distance = sample.change - average
            return sum + distance * distance * (sample.weight / maxWeight)
        } / total
        let breadth = Double(positive) / Double(samples.count)
        let tailPenalty = min(holdings ? 10.0 : 8.0, max(0, -worst) * (holdings ? 0.75 : 0.70))
        let spreadPenalty = min(holdings ? 4.0 : 3.0, sqrt(max(0, variance)) * 0.5)
        let concentration = holdings ? max(0, 1 / total - 0.4) * 5 : 0
        let raw = 22 + average * (holdings ? 4.5 : 4) + (breadth - 0.5) * (holdings ? 7 : 5)
            - tailPenalty - spreadPenalty - concentration
        guard raw.isFinite else { return nil }
        let temperature = Int(max(holdings ? -8 : -6, min(holdings ? 42 : 39, raw.rounded())))
        let ranges = [(3, "暴雨"), (9, "雷雨"), (14, "阵雨"), (20, "阴"), (23, "多云"),
                      (27, "晴间多云"), (31, "晴朗"), (35, "烈日")]
        return Score(temperature: temperature, label: ranges.first { temperature <= $0.0 }?.1 ?? "热浪",
                     count: samples.count, positiveCount: positive)
    }
}
