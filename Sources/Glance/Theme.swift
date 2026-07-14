import SwiftUI

enum Theme {
    static let accent = Color(red: 0.55, green: 0.45, blue: 1.0)      // electric violet
    static let accent2 = Color(red: 0.25, green: 0.85, blue: 0.95)    // cyan
    static let bg = Color(red: 0.055, green: 0.05, blue: 0.09)
    static let card = Color.white.opacity(0.055)
    static let cardStroke = Color.white.opacity(0.09)
    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.62)

    static let accentGradient = LinearGradient(
        colors: [accent, accent2],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.cardStroke, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}
