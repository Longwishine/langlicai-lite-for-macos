import SwiftUI

/// Compact list and expanded card control shared by holdings, watchlist and indices.
struct ViewModeToggle:View {
    @Binding var compact:Bool
    private let dp:CGFloat=0.89
    var body:some View {
        Button {
            withAnimation(.easeInOut(duration:0.2)) { compact.toggle() }
        } label: {
            GeometryReader { geo in
                let pad=2.6*dp, half=max(0,(geo.size.width-2*pad)/2)
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:10*dp).fill(Ink.pill)
                    RoundedRectangle(cornerRadius:10*dp).strokeBorder(Ink.stroke,lineWidth:0.75*dp)
                    RoundedRectangle(cornerRadius:7.6*dp)
                        .fill(Ink.primaryTile)
                        .overlay(RoundedRectangle(cornerRadius:7.6*dp).strokeBorder(Ink.stroke,lineWidth:0.75*dp))
                        .frame(width:half,height:max(0,geo.size.height-2*pad))
                        .offset(x:pad+(compact ? 0 : half))
                    HStack(spacing:0) {
                        glyph(cards:false,active:compact)
                            .frame(width:half)
                        glyph(cards:true,active:!compact)
                            .frame(width:half)
                    }.padding(.horizontal,pad)
                }
            }.frame(width:50*dp,height:32*dp).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help(compact ? "切换为卡片模式" : "切换为紧凑模式")
            .accessibilityLabel("列表与卡片模式")
            .accessibilityValue(compact ? "紧凑列表" : "卡片")
    }
    private func glyph(cards:Bool,active:Bool) -> some View {
        Canvas { context,size in
            let cx=size.width/2, cy=size.height/2
            let color=active ? Ink.text : Ink.muted
            if cards {
                for direction:CGFloat in [-1,1] {
                    let y=cy+(direction < 0 ? -5.2*dp : 1*dp)
                    let path=Path(roundedRect:CGRect(x:cx-5.3*dp,y:y,width:10.6*dp,height:4.2*dp),cornerRadius:1.4*dp)
                    context.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:1.25*dp,lineCap:.round,lineJoin:.round))
                }
            } else {
                for row:CGFloat in [-1,0,1] {
                    let y=cy+row*3.4*dp
                    context.fill(Path(ellipseIn:CGRect(x:cx-5.6*dp,y:y-0.9*dp,width:1.8*dp,height:1.8*dp)),with:.color(color))
                    var line=Path()
                    line.move(to:CGPoint(x:cx-2.3*dp,y:y))
                    line.addLine(to:CGPoint(x:cx+5.1*dp,y:y))
                    context.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:1.35*dp,lineCap:.round))
                }
            }
        }.frame(width:14*dp,height:14*dp)
    }
}
