import AppKit
import Foundation

for path in CommandLine.arguments.dropFirst() {
    guard let data=try? Data(contentsOf:URL(fileURLWithPath:path)), let image=NSBitmapImageRep(data:data),
          image.pixelsWide==1024, image.pixelsHigh==1024,
          image.hasAlpha else { fatalError("Expected a 1024px alpha icon: \(path)") }
    func alpha(_ x:Int,_ y:Int) -> CGFloat { image.colorAt(x:x,y:y)?.alphaComponent ?? 0 }
    guard alpha(0,0)<0.05, alpha(512,0)<0.05, alpha(100,100)<0.05,
          alpha(110,512)>0.9, alpha(512,110)>0.9, alpha(512,512)>0.9 else {
        fatalError("Missing macOS rounded corners or transparent margin: \(path)")
    }
}
print("macOS 圆角图标校验通过")
