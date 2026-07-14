import SwiftUI

/// Notion-inspired light design system: flat white surfaces, near-black
/// text, warm gray secondary, hairline borders, restrained blue accent.
enum Theme {
    static let accent = Color(red: 0x23/255, green: 0x83/255, blue: 0xE2/255)   // notion blue #2383E2
    static let accentDeep = Color(red: 0x05/255, green: 0x64/255, blue: 0xFF/255) // #0564FF
    static let bg = Color.white
    static let bgSecondary = Color(red: 0xF7/255, green: 0xF7/255, blue: 0xF5/255) // #F7F7F5
    static let hover = Color(red: 0xF1/255, green: 0xF1/255, blue: 0xEF/255)       // #F1F1EF
    static let border = Color(red: 0xE9/255, green: 0xE9/255, blue: 0xE7/255)      // #E9E9E7
    static let textPrimary = Color(red: 0x1B/255, green: 0x1B/255, blue: 0x1B/255) // #1B1B1B
    static let textSecondary = Color(red: 0x78/255, green: 0x77/255, blue: 0x74/255) // #787774

    // Kept for API compatibility with existing views.
    static let card = bgSecondary
    static let cardStroke = border
    static let accent2 = accent
    static let accentGradient = LinearGradient(colors: [accent, accent],
                                               startPoint: .top, endPoint: .bottom)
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
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
            )
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}
