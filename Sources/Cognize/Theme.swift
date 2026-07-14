import SwiftUI

/// Notion-inspired light design system, polished pass: crisp white canvas,
/// soft gray surfaces, hairline borders, charcoal text, restrained blue.
enum Theme {
    // Accent is user-customizable; cached here and refreshed when the setting changes.
    private static var accentCache = Theme.color(hex: UserDefaults.standard.string(forKey: "accentHex") ?? "2383E2")
    static var accent: Color { accentCache }
    static func refreshAccent() {
        accentCache = color(hex: UserDefaults.standard.string(forKey: "accentHex") ?? "2383E2")
    }
    static func color(hex: String) -> Color {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard let v = UInt64(h, radix: 16), h.count == 6 else {
            return Color(red: 0x23/255, green: 0x83/255, blue: 0xE2/255)
        }
        return Color(red: Double((v >> 16) & 0xFF)/255,
                     green: Double((v >> 8) & 0xFF)/255,
                     blue: Double(v & 0xFF)/255)
    }
    static let accentPresets = ["2383E2", "0F7B4E", "8B5CF6", "E23A5E", "E28A23", "0EA5A5"]

    static let success = Color(red: 0x0F/255, green: 0x7B/255, blue: 0x4E/255)     // #0F7B4E
    static let bg = Color.white                                                     // #FFFFFF
    static let bgSecondary = Color(red: 0xF7/255, green: 0xF7/255, blue: 0xF9/255) // #F7F7F9
    static let hover = Color(red: 0xF1/255, green: 0xF1/255, blue: 0xF5/255)       // #F1F1F5
    static let shimmerMid = Color(red: 0xEE/255, green: 0xEE/255, blue: 0xF2/255)  // #EEEEF2
    static let border = Color(red: 0xEB/255, green: 0xEB/255, blue: 0xEF/255)      // #EBEBEF
    static let textPrimary = Color(red: 0x20/255, green: 0x20/255, blue: 0x23/255) // #202023
    static let textSecondary = Color(red: 0x68/255, green: 0x67/255, blue: 0x6E/255) // #68676E

    static let hairline: CGFloat = 0.5

    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.86, blendDuration: 0)

    // Typography
    static let body = Font.system(size: 13, weight: .regular)
    static let bodyEmphasis = Font.system(size: 13, weight: .semibold)
    static let label = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 11, weight: .medium, design: .monospaced)

    // Kept for API compatibility with existing views.
    static var accentDeep: Color { accent }
    static let card = bgSecondary
    static let cardStroke = border
    static var accent2: Color { accent }
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent], startPoint: .top, endPoint: .bottom)
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.hairline)
                    )
                    .shadow(color: .black.opacity(0.03), radius: 1.5, y: 1)
            )
    }
}

/// Hover elevate + press scale for any clickable surface.
struct TactileStyle: ViewModifier {
    @State private var hovering = false
    var cornerRadius: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(hovering ? Theme.hover : Color.white)
                    .animation(.easeInOut(duration: 0.15), value: hovering)
            )
            .onHover { hovering = $0 }
    }
}

/// Fade + slide-up entrance for streamed content blocks.
struct StreamIn: ViewModifier {
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 4)
            .onAppear {
                withAnimation(.easeOut(duration: 0.2)) { appeared = true }
            }
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
    func tactile(cornerRadius: CGFloat = 8) -> some View { modifier(TactileStyle(cornerRadius: cornerRadius)) }
    func streamIn() -> some View { modifier(StreamIn()) }
}
