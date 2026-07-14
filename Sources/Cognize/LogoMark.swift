import SwiftUI
import AppKit

/// The Cognize eye-brain logo, loaded from the app bundle. Rendered as a
/// tintable template by default so it picks up the accent color; pass
/// `tint: nil` to draw it in its original black.
struct LogoMark: View {
    var size: CGFloat
    var tint: Color? = Theme.accent

    var body: some View {
        if let image = LogoMark.image {
            Image(nsImage: image)
                .resizable()
                .renderingMode(tint == nil ? .original : .template)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .foregroundStyle(tint ?? Theme.textPrimary)
        } else {
            Image(systemName: "eye.fill")
                .font(.system(size: size * 0.8))
                .foregroundStyle(tint ?? Theme.textPrimary)
        }
    }

    static let image: NSImage? = {
        if let url = Bundle.main.url(forResource: "logo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSImage(named: "logo")
    }()
}
