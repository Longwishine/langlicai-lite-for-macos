import SwiftUI

enum SessionBadgeKind:String {
    case pre="盘前", post="盘后", night="夜盘", weekend="周末", closed="休市", regular="盘中"
    static func weekendQuote(_ quote:Quote,now:Date) -> Self {
        guard quote.vendor?.hasSuffix("标记价")==true else { return .post }
        return WeekendMarket.isRealWeekend(now) ? .weekend : .closed
    }
    /// Market clock used by the heatmap's smart-session control.
    static func marketClock(now:Date) -> Self {
        if ExchangeCalendar.weekendWindow(now) != nil {
            return WeekendMarket.isRealWeekend(now) ? .weekend : .closed
        }
        switch ExchangeCalendar.phase(now) {
        case .pre: return .pre
        case .post: return .post
        case .night: return .night
        case .regular: return .regular
        case .closed: return .closed
        }
    }
    static func overview(entries:[Entry],advanced:Bool,now:Date) -> Self? {
        guard advanced else { return nil }
        if WeekendMarket.windowStart(entries:entries,now:now) != nil {
            return WeekendMarket.isRealWeekend(now) ? .weekend : .closed
        }
        switch ExchangeCalendar.phase(now) {
        case .pre: return .pre
        case .post: return .post
        case .night: return .night
        default: return nil
        }
    }
    static func compact(advanced:Bool,regularOnly:Bool,currency:Currency,phase:ExchangeCalendar.Phase?,
                        weekend:Bool=false,realWeekend:Bool=false) -> Self? {
        guard advanced, !regularOnly, currency == .usd else { return nil }
        if weekend { return realWeekend ? .weekend : .closed }
        switch phase {
        case .pre: return .pre
        case .post: return .post
        case .night: return .night
        default: return nil
        }
    }
    static func selectedMark(_ mark:ExtendedMark?) -> Self? {
        guard let mark, !mark.source.contains("继承估值") else { return nil }
        switch mark.phase {
        case .pre: return .pre
        case .post: return .post
        case .night: return .night
        default: return nil
        }
    }
}
struct SessionBadge:View {
    let kind:SessionBadgeKind
    var showText=false
    var large=false
    var bare=false
    var tinted=false
    var iconSize:CGFloat?=nil
    @Environment(\.colorScheme) private var scheme
    private var blue:Bool { kind != .regular }
    private func color(_ hex:UInt32) -> Color {
        Color(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
    private var bg:Color { color(blue ? (scheme == .dark ? 0x232b3d : 0xe9effd) : (scheme == .dark ? 0x2c2f36 : 0xeef0f4)) }
    var primary:Color { bare && !tinted ? Ink.muted : color(blue ? (scheme == .dark ? 0x8bb4ff : 0x315ec7) : (scheme == .dark ? 0xf5f5f7 : 0x16181c)) }
    private var secondary:Color { bare && !tinted ? Ink.muted : color(blue ? (scheme == .dark ? 0xd2e2ff : 0x5d84e0) : (scheme == .dark ? 0xf5f5f7 : 0x16181c)) }
    var body:some View {
        HStack(spacing:3.5) {
            Canvas { context,size in
                var c=context
                c.scaleBy(x:size.width/24,y:size.height/24)
                func line(_ points:[CGPoint],color:Color,width:CGFloat=1.9,closed:Bool=false) {
                    var p=Path()
                    if let first=points.first { p.move(to:first); for pt in points.dropFirst() { p.addLine(to:pt) } }
                    if closed { p.closeSubpath() }
                    c.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
                }
                func pts(_ values:[(CGFloat,CGFloat)]) -> [CGPoint] { values.map {CGPoint(x:$0.0,y:$0.1)} }
                func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Color) {
                    c.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(color))
                }
                switch kind {
                case .pre,.post:
                    line(pts([(3.6,17.2),(20.4,17.2)]),color:primary)
                    var arc=Path(); arc.addArc(center:CGPoint(x:12,y:17.2),radius:4.8,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
                    c.stroke(arc,with:.color(primary),style:StrokeStyle(lineWidth:1.9,lineCap:.round))
                    line(pts([(12,4.6),(12,10.6)]),color:secondary,width:1.8)
                    line(pts(kind == .pre ? [(9.3,7.3),(12,4.6),(14.7,7.3)] : [(9.3,7.9),(12,10.6),(14.7,7.9)]),color:secondary,width:1.8)
                case .night:
                    circle(11.6,12.6,7.6,primary)
                    if bare {
                        c.blendMode = .destinationOut
                        circle(15.6,9.2,6.2,.black)
                        c.blendMode = .normal
                    } else { circle(15.6,9.2,6.2,bg) }
                    circle(17.9,6.5,1.35,secondary)
                case .weekend,.closed:
                    for (x,y,w,h,alpha) in [(3.6,15.4,3.8,4.0,0.62),(9.2,10.3,4.2,4.6,0.78),(14.7,4.7,5.2,5.6,1.0)] {
                        line(pts([(x,y),(x+w,y),(x,y+h),(x+w,y+h)]),color:primary.opacity(alpha),width:1.8)
                    }
                case .regular:
                    line(pts([(3,10.5),(12,4),(21,10.5)]),color:primary,width:1.8,closed:true)
                    for x:CGFloat in [6,12,18] { line(pts([(x,10.5),(x,17.5)]),color:primary,width:1.8) }
                    line(pts([(3.5,17.5),(20.5,17.5)]),color:primary,width:1.8)
                    line(pts([(2.5,20.5),(21.5,20.5)]),color:primary,width:1.8)
                }
            }.frame(width:iconSize ?? (bare ? 10.7 : large ? 19 : 14.5),
                    height:iconSize ?? (bare ? 9.8 : large ? 19 : 14.5))
            if showText { Text(kind.rawValue).font(.system(size:10.5,weight:.bold)).foregroundStyle(primary) }
        }.padding(.horizontal,showText ? 5.5 : 0)
            .frame(minWidth:bare ? 0 : large ? 32 : 29,minHeight:bare ? 0 : large ? 32 : 21)
            .background(bare ? .clear : bg,in:RoundedRectangle(cornerRadius:large ? 11 : 6.5))
            .overlay {
                if !bare {
                    RoundedRectangle(cornerRadius:large ? 11 : 6.5)
                        .strokeBorder(color(blue ? (scheme == .dark ? 0x3b4d70 : 0xc8d6f7) : (scheme == .dark ? 0x464a54 : 0xd0d7de)),lineWidth:0.9)
                }
            }
            .accessibilityLabel(kind.rawValue)
    }
}

extension PortfolioStore {
    func compactSession(_ symbol:String,regularOnly:Bool=false,now:Date=Date()) -> SessionBadgeKind? {
        guard advanced && !regularOnly && currencyForSymbol(symbol) == .usd else { return nil }
        if WeekendMarket.context(now:now) != nil,
           let quote=rowDisplayQuote(symbol,now:now),
           quote.vendor?.hasSuffix("标记价")==true || weekendValuationQuote(symbol,now:now) != nil {
            return SessionBadgeKind.weekendQuote(quote,now:now)
        }
        return SessionBadgeKind.selectedMark(valuationMark(symbol,now:now))
    }
    func isRowRegular(_ symbol:String) -> Bool {
        rowRegularOverrides[symbol] ?? (data.regularOnlyWatchlist ?? []).contains(symbol)
    }
    func toggleRowRegular(_ symbol:String) {
        if data.watchlist.contains(symbol) {
            setWatchRegular(symbol)
        } else {
            rowRegularOverrides[symbol] = !isRowRegular(symbol)
        }
    }
}
