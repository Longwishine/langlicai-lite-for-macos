import SwiftUI

/// Geometry shared by the chart period strip and other application-owned selectors.
enum AndroidSegmentMetrics {
    enum Distribution:Equatable { case equal, trend }
    static let inset:CGFloat=3
    static let height:CGFloat=42
    static func widths(count:Int,available:CGFloat,distribution:Distribution) -> [CGFloat] {
        guard count>0 else { return [] }
        let width=available.isFinite ? max(0,available-2*inset) : 0
        let weights=(0..<count).map { i -> CGFloat in
            distribution == .trend ? (i<2 ? 1.12 : 0.94) : 1
        }
        let total=weights.reduce(0,+)
        return weights.map { width*$0/total }
    }
}

/// Draws the same simple line icons used by the in-app Android controls.
enum AndroidControlSymbol:Equatable {
    case close, expand, collapse, check, down, star, list, reload, settings
    func path(in rect:CGRect) -> Path {
        var p=Path()
        func line(_ points:[CGPoint]) {
            guard let first=points.first else { return }
            p.move(to:first)
            for point in points.dropFirst() { p.addLine(to:point) }
        }
        switch self {
        case .close:
            line([CGPoint(x:6,y:6),CGPoint(x:18,y:18)])
            line([CGPoint(x:18,y:6),CGPoint(x:6,y:18)])
        case .expand:
            line([CGPoint(x:9,y:3),CGPoint(x:4,y:3),CGPoint(x:3,y:4),CGPoint(x:3,y:9)])
            line([CGPoint(x:15,y:3),CGPoint(x:20,y:3),CGPoint(x:21,y:4),CGPoint(x:21,y:9)])
            line([CGPoint(x:3,y:15),CGPoint(x:3,y:20),CGPoint(x:4,y:21),CGPoint(x:9,y:21)])
            line([CGPoint(x:15,y:21),CGPoint(x:20,y:21),CGPoint(x:21,y:20),CGPoint(x:21,y:15)])
        case .collapse:
            line([CGPoint(x:3,y:9),CGPoint(x:9,y:9),CGPoint(x:9,y:3)])
            line([CGPoint(x:15,y:3),CGPoint(x:15,y:9),CGPoint(x:21,y:9)])
            line([CGPoint(x:3,y:15),CGPoint(x:9,y:15),CGPoint(x:9,y:21)])
            line([CGPoint(x:15,y:21),CGPoint(x:15,y:15),CGPoint(x:21,y:15)])
        case .check:
            line([CGPoint(x:4,y:12),CGPoint(x:10,y:18),CGPoint(x:20,y:6)])
        case .down:
            line([CGPoint(x:6.5,y:9),CGPoint(x:12,y:14.5),CGPoint(x:17.5,y:9)])
        case .star:
            line([CGPoint(x:12,y:2.6),CGPoint(x:15,y:8.7),CGPoint(x:21.7,y:9.65),
                  CGPoint(x:16.85,y:14.4),CGPoint(x:18,y:21),CGPoint(x:12,y:17.9),
                  CGPoint(x:6,y:21),CGPoint(x:7.15,y:14.4),CGPoint(x:2.3,y:9.65),CGPoint(x:9,y:8.7)])
            p.closeSubpath()
        case .list:
            for y:CGFloat in [5.5,12,18.5] {
                line([CGPoint(x:3.5,y:y),CGPoint(x:4.5,y:y)])
                line([CGPoint(x:9,y:y),CGPoint(x:21,y:y)])
            }
        case .reload:
            line([CGPoint(x:20.5,y:5),CGPoint(x:20.5,y:10),CGPoint(x:15.5,y:10)])
            p.move(to:CGPoint(x:20,y:9))
            p.addCurve(to:CGPoint(x:12.15,y:3.6),control1:CGPoint(x:18.9,y:5.8),control2:CGPoint(x:15.7,y:3.6))
            p.addCurve(to:CGPoint(x:3.75,y:12),control1:CGPoint(x:7.5,y:3.6),control2:CGPoint(x:3.75,y:7.35))
            p.addCurve(to:CGPoint(x:12.15,y:20.4),control1:CGPoint(x:3.75,y:16.65),control2:CGPoint(x:7.5,y:20.4))
            p.addCurve(to:CGPoint(x:20,y:15),control1:CGPoint(x:15.7,y:20.4),control2:CGPoint(x:18.9,y:18.2))
        case .settings:
            line([CGPoint(x:3,y:7),CGPoint(x:6,y:7)])
            line([CGPoint(x:12,y:7),CGPoint(x:21,y:7)])
            line([CGPoint(x:3,y:17),CGPoint(x:12,y:17)])
            line([CGPoint(x:18,y:17),CGPoint(x:21,y:17)])
            p.addEllipse(in:CGRect(x:6,y:4,width:6,height:6))
            p.addEllipse(in:CGRect(x:12,y:14,width:6,height:6))
        }
        return p.applying(CGAffineTransform(scaleX:rect.width/24,y:rect.height/24))
            .applying(CGAffineTransform(translationX:rect.minX,y:rect.minY))
    }
}

struct AndroidControlIcon:View {
    let symbol:AndroidControlSymbol
    var size:CGFloat=22
    var color:Color=Ink.text
    var filled=false
    var body:some View {
        Canvas { context, canvas in
            let path=symbol.path(in:CGRect(origin:.zero,size:canvas))
            if filled { context.fill(path,with:.color(color)) }
            context.stroke(path,with:.color(color),
                style:StrokeStyle(lineWidth:size*(symbol == .down ? 2.4 : 1.85)/24,
                                  lineCap:.round,lineJoin:.round))
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

private struct AndroidControlBackground:View {
    var selected=false
    var primary=false
    var radius:CGFloat=15
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:radius)
        let colors:[Color] = primary
            ? [Ink.adaptive(0xe8ecf2,0x1a1e24),Ink.adaptive(0xdbe1e9,0x242a32)]
            : selected
                ? [Ink.adaptive(0x686a6d,0xffffff),Ink.adaptive(0x505153,0xe0e4e9)]
                : [Ink.glassPillTop,Ink.glassPillBottom]
        shape.fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(shape.strokeBorder(Ink.stroke,lineWidth:0.8))
    }
}

struct AndroidPressStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration:0.15),value:configuration.isPressed)
    }
}

/// Application-drawn buttons for panel actions, choice rows and icon actions.
struct AndroidActionButton:View {
    enum Style:Equatable { case secondary, primary, choice, icon }
    var title:String?=nil
    var symbol:AndroidControlSymbol?=nil
    var accessibilityTitle:String?=nil
    var style:Style = .secondary
    var action:()->Void
    var body:some View {
        Button(action:action) {
            HStack(spacing:8) {
                if let symbol { AndroidControlIcon(symbol:symbol) }
                if let title {
                    Text(title).font(.system(size:15,weight:style == .choice ? .regular : .bold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(style == .primary ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
            .padding(.horizontal,style == .choice ? 14 : 0)
            .frame(maxWidth:style == .icon ? 44 : .infinity,
                   minHeight:style == .icon ? 44 : style == .choice ? 54 : 50,
                   alignment:style == .choice ? .leading : .center)
            .background {
                if style != .icon {
                    AndroidControlBackground(primary:style == .primary,radius:style == .choice ? 15 : 16)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AndroidPressStyle())
        .accessibilityLabel(accessibilityTitle ?? title ?? "")
    }
}

struct AndroidSegmentControl<Selection:Hashable>:View {
    let options:[Selection]
    @Binding var selection:Selection
    var distribution:AndroidSegmentMetrics.Distribution = .equal
    let title:(Selection)->String
    var body:some View {
        GeometryReader { geo in
            let widths=AndroidSegmentMetrics.widths(count:options.count,available:geo.size.width,distribution:distribution)
            HStack(spacing:0) {
                ForEach(options.indices,id:\.self) { i in
                    let option=options[i], active=selection==option
                    Button {
                        if !active { selection=option }
                    } label: {
                        Text(title(option)).font(.system(size:12,weight:active ? .bold : .regular))
                            .foregroundStyle(active ? Ink.text : Ink.muted)
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .frame(width:widths[i],height:36)
                            .background {
                                if active { AndroidControlBackground(selected:true,radius:9) }
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(AndroidPressStyle())
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }.padding(AndroidSegmentMetrics.inset)
                .background(AndroidControlBackground(radius:12))
        }.frame(height:AndroidSegmentMetrics.height)
    }
}

/// Inline choice rows for overflow selections. The caller owns presentation.
struct AndroidChoiceList<Selection:Hashable>:View {
    let options:[Selection]
    let selection:Selection
    let title:(Selection)->String
    let select:(Selection)->Void
    var body:some View {
        VStack(spacing:0) {
            ForEach(options,id:\.self) { option in
                Button { select(option) } label: {
                    HStack {
                        Text(title(option)).font(.system(size:15))
                        Spacer(minLength:12)
                        if option==selection { AndroidControlIcon(symbol:.check,size:18) }
                    }
                    .foregroundStyle(Ink.text)
                    .padding(.horizontal,12)
                    .frame(height:48)
                    .background(option==selection ? Ink.primaryTile.opacity(0.55) : .clear,
                                in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
                }.buttonStyle(AndroidPressStyle())
                    .accessibilityAddTraits(option==selection ? .isSelected : [])
            }
        }
    }
}

/// Compact close action for headers and small panels.
struct AndroidCloseButton:View {
    var action:()->Void
    var body:some View {
        Button(action:action) {
            HStack(spacing:4) {
                AndroidControlIcon(symbol:.close,size:16)
                Text("关闭").font(.system(size:13,weight:.semibold))
            }
            .padding(.horizontal,8).frame(height:34)
            .background(Ink.pill,in:RoundedRectangle(cornerRadius:10))
            .contentShape(Rectangle())
        }.buttonStyle(AndroidPressStyle()).accessibilityLabel("关闭")
    }
}

struct AndroidSwitchGlyph:View {
    let isOn:Bool
    var body:some View {
        Capsule().fill(isOn ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.adaptive(0x3e4148,0xd6dbe4))
            .overlay(Capsule().strokeBorder(Ink.adaptive(0x565960,0xbfc5cf),lineWidth:0.7))
            .overlay(alignment:isOn ? .trailing : .leading) {
                Circle().fill(isOn ? Ink.adaptive(0x16181c,0xffffff) : .white)
                    .frame(width:24,height:24).padding(3)
            }.frame(width:49,height:30).accessibilityHidden(true)
    }
}

struct AndroidLabeledToggleStyle:ToggleStyle {
    func makeBody(configuration:Configuration) -> some View {
        Button {
            withAnimation(.easeInOut(duration:0.18)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing:10) {
                configuration.label.foregroundStyle(Ink.text)
                Spacer(minLength:8)
                AndroidSwitchGlyph(isOn:configuration.isOn)
            }.frame(minHeight:36).contentShape(Rectangle())
        }.buttonStyle(AndroidPressStyle())
            .accessibilityValue(configuration.isOn ? "开" : "关")
    }
}

struct AndroidInlineButton:View {
    let title:String
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(Ink.text)
                .padding(.horizontal,10).frame(height:34)
                .background(Ink.pill,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(AndroidPressStyle())
    }
}
