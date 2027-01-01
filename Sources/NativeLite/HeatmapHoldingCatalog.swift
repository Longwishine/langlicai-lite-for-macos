import Foundation

/// Use the same name priority as the Android holdings map. Local aliases
/// provide a readable name while the first quote batch is still pending.
enum HeatmapHoldingCatalog {
    static func make(positions:[Position],regular:[String:Quote],portfolio:[String:Quote]) -> [CatalogStock] {
        positions.sorted {$0.symbol<$1.symbol}.map { position in
            let symbol=position.symbol
            let candidates=[regular[symbol]?.name,portfolio[symbol]?.name].compactMap {$0}
            let quoteName=candidates.first {
                let name=$0.trimmingCharacters(in:.whitespacesAndNewlines)
                return !name.isEmpty && name != symbol
            }
            let name=SecuritySearch.resolvedName(symbol,position:position.name,quote:quoteName)
            return CatalogStock(id:symbol,name:name,group:"持仓")
        }
    }
}
