import AppKit
import CoreText

/// Registers the bundled hand-drawn fonts (Kalam, Patrick Hand) at launch so
/// they're available to SwiftUI via Font.custom.
enum FontLoader {
    static func register() {
        let names = ["Kalam-Bold", "Kalam-Regular", "PatrickHand-Regular"]
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf",
                                            subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
