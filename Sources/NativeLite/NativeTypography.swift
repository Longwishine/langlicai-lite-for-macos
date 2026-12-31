import SwiftUI
import AppKit
import CoreText

enum NativeTypography {
    private static let registered:Bool = {
        let name="NotoSansCJKsc-Bold"
        guard let url=NativeResources.bundle.url(forResource:name,withExtension:"otf",subdirectory:"Fonts") else { return false }
        var error:Unmanaged<CFError>?
        _=CTFontManagerRegisterFontsForURL(url as CFURL,.process,&error)
        return NSFont(name:name,size:12) != nil
    }()
    static func register() { _=registered }
    static func heading(_ size:CGFloat=23) -> Font {
        registered ? .custom("NotoSansCJKsc-Bold",fixedSize:size) : .system(size:size,weight:.bold)
    }
}
