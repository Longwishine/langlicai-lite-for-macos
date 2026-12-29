import LedgerCore
import SwiftUI

struct HoldingsView: View {
    @Environment(\.colorScheme) private var scheme
    let positions: [Position]
    let quotes: [String: MarketQuote]
    let showHistory: (String) -> Void
    let shareHolding: (String) -> Void

    private struct Row: Identifiable {
        let position: Position
        var id: String { position.symbol }
    }

    var body: some View {
        if positions.isEmpty {
            ContentUnavailableView("暂无持仓", systemImage: "chart.pie",
                                   description: Text("在账本录入买入流水，或导入已有流水。"))
        } else {
            Table(positions.map { Row(position: $0) }) {
                TableColumn("证券") { row in
                    Button { showHistory(row.position.symbol) } label: {
                        HStack(spacing: 7) {
                            LiteMark(symbol: row.position.symbol, size: 21)
                            Text(row.position.symbol).fontWeight(.semibold)
                        }
                    }.buttonStyle(.plain)
                }
                TableColumn("币种") { Text($0.position.currency.rawValue) }
                TableColumn("持仓数量") { Text($0.position.shares.formatted()) }
                TableColumn("每股成本") { Text(($0.position.cost / $0.position.shares).formatted()) }
                TableColumn("现价") { row in
                    Text(quotes[row.position.symbol]?.price.formatted() ?? "—")
                }
                TableColumn("浮动盈亏") { row in
                    if let price = quotes[row.position.symbol]?.price {
                        let profit = price * row.position.shares - row.position.cost
                        Text(profit.formatted()).foregroundStyle(LitePalette(scheme).movement(profit))
                    } else {
                        Text("—")
                    }
                }
                TableColumn("分享") { row in
                    Button { shareHolding(row.position.symbol) } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(quotes[row.position.symbol] == nil)
                    .accessibilityLabel("分享 " + row.position.symbol + " 持仓")
                }.width(45)
                TableColumn("报价时间") { row in
                    if let quote = quotes[row.position.symbol] {
                        Text(quote.sessionLabel + " · " + quote.timestamp.formatted(.dateTime.month().day().hour().minute()))
                    } else {
                        Text("—")
                    }
                }
            }
        }
    }
}
