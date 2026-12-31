import SwiftUI

enum DataGlyph: String {
    case write, status, book, advisor, cloud, news, update, history, export, merge, eye
    var path:Path {
        var p=Path()
        func m(_ x:CGFloat,_ y:CGFloat) { p.move(to:CGPoint(x:x,y:y)) }
        func l(_ x:CGFloat,_ y:CGFloat) { p.addLine(to:CGPoint(x:x,y:y)) }
        func q(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat) { p.addQuadCurve(to:CGPoint(x:a,y:b),control:CGPoint(x:x,y:y)) }
        func c(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat,_ u:CGFloat,_ v:CGFloat) {
            p.addCurve(to:CGPoint(x:u,y:v),control1:CGPoint(x:x,y:y),control2:CGPoint(x:a,y:b))
        }
        switch self {
        case .write:
            m(13,4); l(6,4); q(3,4,3,7); l(3,18); q(3,21,6,21); l(17,21); q(20,21,20,18); l(20,12)
            m(9,15); l(10,11); l(18.5,2.5); l(21.5,5.5); l(13,14); p.closeSubpath()
            m(16,5); l(19,8)
        case .book:
            m(5,21); l(5,4); q(5,3,6,3); l(18,3); q(19,3,19,4); l(19,21); l(15.5,19); l(12,21); l(8.5,19); p.closeSubpath()
            m(9,8); l(15,8); m(9,12); l(13,12)
        case .advisor:
            m(5,18); q(2,16,2,11); q(2,3,12,3); q(22,3,22,11); q(22,19,12,19); l(10,19); l(5,22); p.closeSubpath()
            m(7,13); l(10,10); l(13,13); l(17,9); m(14,9); l(17,9); l(17,12)
        case .status:
            m(2,12); l(6,12); l(9,4); l(14,20); l(17,12); l(22,12)
        case .cloud:
            m(7,18); l(6,18); c(0,18,0,9,6,9); c(8,0,20,3,19,11); c(24,12,23,18,18,18); l(17,18)
            m(12,21); l(12,12); m(9,15); l(12,12); l(15,15)
        case .news:
            m(3,6); q(3,4,5,4); l(16,4); l(16,18); q(16,20,18.5,20); l(6,20); q(3,20,3,17); p.closeSubpath()
            m(16,8); l(21,8); l(21,17); q(21,20,18.5,20); m(7,9); l(12,9); m(7,14); l(12,14)
        case .history:
            m(3,11); c(4,1,18,0,21,10); c(23,21,9,25,4,17); m(3,5); l(3,11); l(9,11)
            m(12,7); l(12,12); l(15,14)
        case .export:
            m(4,15); l(4,18); q(4,21,7,21); l(17,21); q(20,21,20,18); l(20,15)
            m(12,16); l(12,3); m(7,8); l(12,3); l(17,8)
        case .merge:
            m(5,4); l(5,8); q(5,11,9,11); l(15,11); q(19,11,19,8); l(19,4)
            m(12,11); l(12,21); m(8,17); l(12,21); l(16,17)
        case .eye:
            m(2,12); q(12,-3,22,12); q(12,27,2,12); p.closeSubpath()
            p.addEllipse(in:CGRect(x:9,y:9,width:6,height:6))
        case .update:
            m(4,15); l(4,18); q(4,21,7,21); l(17,21); q(20,21,20,18); l(20,15)
            m(12,3); l(12,16); m(7,11); l(12,16); l(17,11)
        }
        return p
    }
}
struct DataGlyphView:View {
    let glyph:DataGlyph
    var size:CGFloat=23*0.9375
    var body:some View {
        Canvas { ctx,canvas in
            let path=glyph.path.applying(CGAffineTransform(scaleX:canvas.width/24,y:canvas.height/24))
            ctx.stroke(path,with:.color(.primary),style:StrokeStyle(lineWidth:canvas.width*1.85/24,lineCap:.round,lineJoin:.round))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
