import AppKit
import LedgerCore
import SwiftUI

enum HeatmapArtwork {
    struct Icon {
        let image: NSImage
        let treatment: Treatment
    }

    enum Treatment {
        case fullBleed, compact, whiteTemplate, darkDisc
    }

    private struct Lookup: Decodable {
        let aliases: [String: String]
        let issuers: [String: String]
        let white: [String: String]
    }

    private static let directory = Bundle.module.resourceURL?.appendingPathComponent("HeatmapIcons", isDirectory: true)
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 220
        return cache
    }()
    private static let lookup: Lookup? = directory.flatMap {
        try? JSONDecoder().decode(Lookup.self, from: Data(contentsOf: $0.appendingPathComponent("lookup.json")))
    }
    private static let filenames = Set(directory.flatMap {
        try? FileManager.default.contentsOfDirectory(atPath: $0.path)
    } ?? [])

    static func hasIcon(for symbol: String) -> Bool {
        let code = Currency.normalize(symbol)
        let candidates = [code, lookup?.aliases[code]].compactMap { $0 }.map {
            $0.lowercased().replacingOccurrences(of: #"[^a-z0-9_]"#, with: "_", options: .regularExpression)
        }
        let compact = candidates.map { "badge_" + $0 }
        let circular = candidates.map { "tv_" + $0 }
        let issuer = lookup?.issuers[code].map { ["tv_issuer_" + $0] } ?? []
        return (compact + circular + issuer).contains { filenames.contains($0 + ".png") }
    }

    static func icon(for symbol: String) -> Icon? {
        let code = Currency.normalize(symbol)
        let candidates = [code, lookup?.aliases[code]].compactMap { $0 }.map {
            $0.lowercased().replacingOccurrences(of: #"[^a-z0-9_]"#, with: "_", options: .regularExpression)
        }
        let compact = candidates.map { "badge_" + $0 }
        let circular = candidates.map { "tv_" + $0 }
        let issuer = lookup?.issuers[code].map { ["tv_issuer_" + $0] } ?? []
        guard let key = (compact + circular + issuer).first(where: { filenames.contains($0 + ".png") }),
              let directory else { return nil }
        let image: NSImage
        if let cached = cache.object(forKey: key as NSString) {
            image = cached
        } else {
            guard let loaded = NSImage(contentsOf: directory.appendingPathComponent(key + ".png")) else { return nil }
            image = loaded
            cache.setObject(loaded, forKey: key as NSString)
        }
        let treatment: Treatment
        if key.hasPrefix("tv_") {
            treatment = .fullBleed
        } else {
            switch lookup?.white[key] {
            case "template": treatment = .whiteTemplate
            case "dark": treatment = .darkDisc
            default: treatment = .compact
            }
        }
        return Icon(image: image, treatment: treatment)
    }

    static func draw(_ icon: Icon, in rect: CGRect, context: GraphicsContext) {
        var context = context
        context.clip(to: Path(ellipseIn: rect))
        let background: Color = icon.treatment == .darkDisc ? Color(white: 0.16) : .white
        if icon.treatment != .fullBleed {
            context.fill(Path(ellipseIn: rect), with: .color(background))
        }
        let inset = icon.treatment == .fullBleed ? -rect.width * 0.015 : rect.width * 0.18
        var image = Image(nsImage: icon.image).resizable()
        if icon.treatment == .whiteTemplate {
            image = image.renderingMode(.template)
            context.addFilter(.colorMultiply(.black))
        }
        context.draw(image, in: rect.insetBy(dx: inset, dy: inset))
    }
}

struct HeatmapArtworkView: View {
    let artwork: HeatmapArtwork.Icon
    let edge: CGFloat
    let medallion: Bool

    var body: some View {
        Group {
            if medallion && artwork.treatment != .fullBleed && artwork.treatment != .darkDisc {
                if artwork.treatment == .whiteTemplate {
                    Image(nsImage: artwork.image).renderingMode(.template).resizable()
                        .scaledToFit().foregroundStyle(.black)
                } else {
                    Image(nsImage: artwork.image).resizable().scaledToFit()
                }
            } else {
                Canvas { context, size in
                    HeatmapArtwork.draw(artwork, in: CGRect(origin: .zero, size: size), context: context)
                }
            }
        }
        .frame(width: edge, height: edge)
    }
}
