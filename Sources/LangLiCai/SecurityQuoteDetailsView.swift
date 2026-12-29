import LedgerCore
import SwiftUI

struct SecurityQuoteDetailsView: View {
    let quote: MarketQuote
    let currency: Currency

    var body: some View {
        if let details = quote.details {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("盘中快照").font(.headline)
                    Spacer()
                    Text(currency.rawValue).font(.caption.monospaced())
                }
                CompactQuoteStamp(quote: quote)
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow { metric("开盘", details.open); metric("成交量", details.volume) }
                    GridRow { metric("最高", details.high); metric("成交额", quote.turnover) }
                    GridRow { metric("最低", details.low); metric("总市值", quote.capitalization) }
                }
                Divider()
                if details.bids.isEmpty && details.asks.isEmpty {
                    Text("本次报价未附带盘口").foregroundStyle(.secondary)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        levels("买盘", details.bids)
                        levels("卖盘", details.asks)
                    }
                }
            }
            .padding(18)
            .frame(width: 440)
        }
    }

    private func metric(_ title: String, _ number: Decimal?) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(format(number)).monospacedDigit()
        }
    }

    private func levels(_ title: String, _ values: [QuoteDetails.Level]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if values.isEmpty { Text("—").foregroundStyle(.secondary) }
            ForEach(values) { level in
                HStack {
                    Text("\(level.id)").foregroundStyle(.secondary)
                    Text(format(level.price))
                    Spacer(minLength: 3)
                    Text(format(level.quantity)).foregroundStyle(.secondary)
                }.monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func format(_ value: Decimal?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...6))) ?? "—"
    }
}
