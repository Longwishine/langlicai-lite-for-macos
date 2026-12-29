import LedgerCore
import SwiftUI

struct CompactQuoteStamp: View {
    let quote: MarketQuote

    var body: some View {
        HStack(spacing: 5) {
            if let session = quote.session, let glyph = glyph(for: session) {
                Image(systemName: glyph)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 15, height: 15)
                    .help(session.rawValue)
                    .accessibilityLabel(session.rawValue)
            }
            Text(quote.timestamp, format: .dateTime.month().day().hour().minute())
                .monospacedDigit()
        }
        .foregroundStyle(.secondary)
    }

    private func glyph(for session: MarketCalendar.Session) -> String? {
        switch session {
        case .premarket: return "sunrise"
        case .postmarket: return "sunset"
        case .overnight: return "moon.stars.fill"
        default: return nil
        }
    }
}
