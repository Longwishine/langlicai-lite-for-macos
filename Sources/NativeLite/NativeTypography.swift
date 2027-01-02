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
    private static let androidRegularName:String? = {
        guard let url=NativeResources.bundle.url(forResource:"Roboto-AOSP",withExtension:"ttf",subdirectory:"Fonts"),
              let descriptors=CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let descriptor=descriptors.first(where: { descriptor in
                  (CTFontDescriptorCopyAttribute(descriptor,kCTFontNameAttribute) as? String) == "Roboto-Regular"
              }),
              let name=CTFontDescriptorCopyAttribute(descriptor,kCTFontNameAttribute) as? String else { return nil }
        var error:Unmanaged<CFError>?
        _=CTFontManagerRegisterFontsForURL(url as CFURL,.process,&error)
        return NSFont(name:name,size:12) == nil ? nil : name
    }()
    static func androidRegular(_ size:CGFloat) -> NSFont {
        androidRegularName.flatMap { NSFont(name:$0,size:size) } ?? NSFont.systemFont(ofSize:size)
    }
    static func androidMedium(_ size:CGFloat) -> NSFont {
        _=androidRegularName
        return NSFont(name:"Roboto-Medium",size:size) ?? NSFont.systemFont(ofSize:size,weight:.medium)
    }
    static func androidBold(_ size:CGFloat) -> NSFont {
        _=androidRegularName
        return NSFont(name:"Roboto-Bold",size:size) ?? NSFont.systemFont(ofSize:size,weight:.bold)
    }
    static func regular(_ size:CGFloat) -> Font {
        androidRegularName.map { .custom($0,fixedSize:size) } ?? .system(size:size)
    }
    static func heading(_ size:CGFloat=23) -> Font {
        registered ? .custom("NotoSansCJKsc-Bold",fixedSize:size) : .system(size:size,weight:.bold)
    }
}
