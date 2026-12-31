import SwiftUI
import AppKit

struct WeatherGlyph:View {
    let temperature:Int?
    @Environment(\.colorScheme) private var scheme
    static func resource(for temperature:Int) -> String {
        switch temperature {
        case ...3: return "extreme_rain"
        case ...9: return "thunderstorms_rain"
        case ...14: return "partly_cloudy_day_rain"
        case ...20: return "overcast"
        case ...23: return "cloudy"
        case ...27: return "partly_cloudy_day"
        case ...31: return "clear_day"
        case ...35: return "uv_index_alert"
        default: return "sun_hot"
        }
    }
    private static let images:[String:NSImage] = {
        guard let folder=NativeResources.bundle.resourceURL?.appendingPathComponent("Weather"),
              let files=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) else { return [:] }
        return Dictionary(uniqueKeysWithValues:files.compactMap { url in
            guard url.pathExtension=="png", let image=NSImage(contentsOf:url) else { return nil }
            return (url.deletingPathExtension().lastPathComponent,image)
        })
    }()
    var body:some View {
        Group {
            if let temperature, let image=Self.images["snapshot_weather_"+Self.resource(for:temperature)] {
                Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
            } else {
                Canvas { context,size in
                    var c=context
                    let s=min(size.width,size.height)
                    c.translateBy(x:(size.width-s)/2,y:(size.height-s)/2); c.scaleBy(x:s/48,y:s/48)
                    func color(_ dark:UInt32,_ light:UInt32) -> Color {
                        let n=scheme == .dark ? dark : light
                        return Color(red:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255)
                    }
                    var back=Path()
                    back.addEllipse(in:CGRect(x:19.5,y:9.5,width:17,height:17))
                    back.addRoundedRect(in:CGRect(x:17,y:18,width:23,height:11),cornerSize:CGSize(width:5.5,height:5.5))
                    c.fill(back,with:.color(color(0xb5bcc9,0x8b95a5).opacity(0.2)))
                    var front=Path()
                    front.addEllipse(in:CGRect(x:11.2,y:13.2,width:15.6,height:15.6))
                    front.addEllipse(in:CGRect(x:20.8,y:13.3,width:12.4,height:12.4))
                    front.addRoundedRect(in:CGRect(x:9.5,y:21,width:27,height:10.5),cornerSize:CGSize(width:5.2,height:5.2))
                    c.fill(front,with:.color(color(0x3b404b,0xdbe1ea)))
                    func line(_ x:CGFloat,_ y:CGFloat,_ end:CGFloat,_ tint:Color,_ width:CGFloat) {
                        var p=Path(); p.move(to:CGPoint(x:x,y:y)); p.addLine(to:CGPoint(x:end,y:y))
                        c.stroke(p,with:.color(tint),style:StrokeStyle(lineWidth:width,lineCap:.round))
                    }
                    line(14,31.5,32,color(0x626978,0xaeb8c7),1.6)
                    line(12,36.5,26,color(0x929aa8,0x8e99aa).opacity(0.6),2)
                    line(30,36.5,36,color(0x929aa8,0x8e99aa).opacity(0.6),2)
                    line(16,41,32,color(0x929aa8,0x8e99aa).opacity(0.4),2)
                }
            }
        }.accessibilityHidden(true)
    }
}
