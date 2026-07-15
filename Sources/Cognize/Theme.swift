import SwiftUI

/// Hand-Drawn design system: warm paper canvas, soft pencil ink, wobbly
/// borders, hard offset shadows, and handwritten type (Kalam / Patrick Hand).
enum Theme {
    // MARK: Palette — mellow, warm, low-contrast (easy on the eyes for hours)
    static let bg = color(hex: "FAF7F1")            // soft warm paper
    static let paperDots = color(hex: "ECE7DD")     // faint grain
    static let ink = color(hex: "45413A")           // soft warm charcoal for text (never black)
    static let line = color(hex: "D8D1C4")          // gentle warm-grey lines/borders
    static let muted = color(hex: "EFEAE0")         // soft sand
    static let blue = color(hex: "6F8BA4")          // muted slate blue
    static let postit = color(hex: "F6EFD6")        // soft butter (not bright yellow)
    static let softShadow = Color.black.opacity(0.07)
    static let codeTint = color(hex: "EAE3D4")      // subtle box behind inline code

    // Accent is user-customizable; defaults to a calm muted terracotta.
    private static var accentCache = Theme.color(hex: UserDefaults.standard.string(forKey: "accentHex") ?? "C08768")
    static var accent: Color { accentCache }
    static func refreshAccent() {
        accentCache = color(hex: UserDefaults.standard.string(forKey: "accentHex") ?? "C08768")
    }
    static let accentPresets = ["C08768", "6F8BA4", "8AA07C", "B6879B", "C7A86A", "8C8378"]

    // Semantic aliases kept for API compatibility across existing views.
    static let success = color(hex: "8AA07C")       // soft sage
    static let bgSecondary = color(hex: "F3EEE4")
    static let hover = color(hex: "EDE7DB")
    static let shimmerMid = color(hex: "E6E0D3")
    static let border = line
    static let textPrimary = ink
    static let textSecondary = color(hex: "8A857A")
    static var accentDeep: Color { accent }
    static let card = bg
    static let cardStroke = line
    static var accent2: Color { accent }
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent], startPoint: .top, endPoint: .bottom)
    }

    static let hairline: CGFloat = 1
    static let spring = Animation.spring(response: 0.3, dampingFraction: 0.78, blendDuration: 0)

    // MARK: Type (handwritten, softer weights)
    static func heading(_ size: CGFloat) -> Font { .custom("Kalam-Regular", size: size) }
    static func headingBold(_ size: CGFloat) -> Font { .custom("Kalam-Bold", size: size) }
    static func hand(_ size: CGFloat) -> Font { .custom("PatrickHand-Regular", size: size) }

    static let body = hand(16)
    static let bodyEmphasis = headingBold(15)
    static let label = heading(13)
    static let mono = hand(14)

    static func color(hex: String) -> Color {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard let v = UInt64(h, radix: 16), h.count == 6 else { return .black }
        return Color(red: Double((v >> 16) & 0xFF)/255,
                     green: Double((v >> 8) & 0xFF)/255,
                     blue: Double(v & 0xFF)/255)
    }
}

// MARK: - Wobbly shapes (no straight-edged corners)

/// Four asymmetric corner radii approximate the organic, hand-drawn wobble.
struct WobbleRadii {
    let tl, tr, bl, br: CGFloat
    static let card = WobbleRadii(tl: 22, tr: 7, bl: 9, br: 24)
    static let cardAlt = WobbleRadii(tl: 8, tr: 24, bl: 22, br: 6)
    static let button = WobbleRadii(tl: 20, tr: 9, bl: 11, br: 22)
    static let pill = WobbleRadii(tl: 30, tr: 18, bl: 20, br: 30)
    static let small = WobbleRadii(tl: 12, tr: 4, bl: 5, br: 13)
}

func wobblyShape(_ w: WobbleRadii) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(topLeadingRadius: w.tl, bottomLeadingRadius: w.bl,
                           bottomTrailingRadius: w.br, topTrailingRadius: w.tr,
                           style: .continuous)
}

// MARK: - Hand-drawn card (fill + ink border + hard offset shadow)

struct HandCard: ViewModifier {
    var fill: Color = .white
    var shadow: CGFloat = 4   // retained for call-site compatibility; drives softness
    var border: CGFloat = 1.2
    var rotate: Double = 0   // retained for call-site compatibility; kept level
    var radii: WobbleRadii = .card
    var padding: CGFloat = 18   // interior breathing room between content and border

    func body(content: Content) -> some View {
        let shape = wobblyShape(radii)
        content
            .padding(padding)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(Theme.line, lineWidth: border))
            // Gentle diffuse shadow instead of a hard ink block.
            .shadow(color: Theme.softShadow, radius: max(3, shadow), x: 0, y: shadow * 0.5)
    }
}

extension View {
    /// Default hand-drawn card: white paper, wobbly ink border, hard shadow.
    func card() -> some View { modifier(HandCard()) }
    func handCard(fill: Color = .white, shadow: CGFloat = 4, rotate: Double = 0,
                  radii: WobbleRadii = .card, padding: CGFloat = 18) -> some View {
        modifier(HandCard(fill: fill, shadow: shadow, rotate: rotate, radii: radii, padding: padding))
    }
}

// MARK: - Paper background with pencil-dot grain

struct PaperBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            DotGrain().opacity(0.6)
        }
        .ignoresSafeArea()
    }
}

struct DotGrain: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 22, r: CGFloat = 1.0
            var y: CGFloat = 4
            while y < size.height {
                var x: CGFloat = 4
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r*2, height: r*2)),
                             with: .color(Theme.paperDots))
                    x += step
                }
                y += step
            }
        }
    }
}

// MARK: - Interaction modifiers (kept API-compatible)

/// Hover fill for clickable rows (paper → warm hover).
struct TactileStyle: ViewModifier {
    @State private var hovering = false
    var cornerRadius: CGFloat = 8
    func body(content: Content) -> some View {
        content
            .background(wobblyShape(.small).fill(hovering ? Theme.hover : .clear)
                .animation(.easeOut(duration: 0.1), value: hovering))
            .onHover { hovering = $0 }
    }
}

/// Fade + slight wobble-in for streamed content.
struct StreamIn: ViewModifier {
    @State private var appeared = false
    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 5)
            .onAppear { withAnimation(.easeOut(duration: 0.22)) { appeared = true } }
    }
}

extension View {
    func tactile(cornerRadius: CGFloat = 8) -> some View { modifier(TactileStyle(cornerRadius: cornerRadius)) }
    func streamIn() -> some View { modifier(StreamIn()) }
}
