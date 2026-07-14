import SwiftUI
import AppKit

/// The Cognize eye-brain logo, loaded from the app bundle. Always drawn in
/// its original black (never tinted or appearance-dependent).
struct LogoMark: View {
    var size: CGFloat

    var body: some View {
        if let image = LogoMark.image {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.original)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "eye.fill")
                .font(.system(size: size * 0.8))
                .foregroundStyle(.black)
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
