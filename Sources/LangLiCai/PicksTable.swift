import LedgerCore
import SwiftUI

struct PicksTable: View {
    let rows: [Security]
    let quotes: [String: MarketQuote]
    @Binding var selection: String?
    let showHistory: (String) -> Void
    let share: (String) -> Void

    var body: some View {
        Table(rows, selection: $selection) {
            TableColumn("代码") { row in
                Button(row.symbol) { showHistory(row.symbol) }
                    .buttonStyle(.link)
            }
            TableColumn("加入日期") { Text($0.added, style: .date) }
            TableColumn("现价") { row in
                Text((quotes[Currency.normalize(row.symbol)]?.price ?? row.price)?.formatted() ?? "—")
            }
            TableColumn("盘中涨跌") { row in
                Text(quotes[Currency.normalize(row.symbol)]?.change?.formatted(.percent.precision(.fractionLength(2))) ?? "—")
            }
            TableColumn("分享") { row in
                Button { share(row.symbol) } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                .disabled(quotes[Currency.normalize(row.symbol)] == nil)
                .accessibilityLabel("分享 " + row.symbol + " 自选")
            }.width(45)
            TableColumn("报价时间") { row in
                if let quote = quotes[Currency.normalize(row.symbol)] {
                    Text(quote.sessionLabel + " · " + quote.timestamp.formatted(.dateTime.month().day().hour().minute()))
                } else {
                    Text(row.price == nil ? "—" : "手动")
                }
            }
        }
    }
}
