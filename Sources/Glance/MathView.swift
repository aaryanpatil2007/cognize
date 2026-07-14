import SwiftUI
import SwiftMath

/// Renders a LaTeX display-math string natively via SwiftMath (no webview).
struct MathView: NSViewRepresentable {
    let latex: String

    func makeNSView(context: Context) -> MTMathUILabel {
        let label = MTMathUILabel()
        label.fontSize = 17
        label.textColor = NSColor(Theme.textPrimary)
        label.labelMode = .display
        label.textAlignment = .left
        configure(label)
        return label
    }

    func updateNSView(_ label: MTMathUILabel, context: Context) {
        configure(label)
    }

    private func configure(_ label: MTMathUILabel) {
        // Strip any stray delimiters the model may leave in.
        label.latex = latex
            .replacingOccurrences(of: "$$", with: "")
            .replacingOccurrences(of: "\\(", with: "")
            .replacingOccurrences(of: "\\)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A math block laid out in a horizontally scrollable row (long equations
/// never clip) with a subtle tinted background.
struct MathBlock: View {
    let latex: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            MathView(latex: latex)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.bgSecondary)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.hairline))
        )
    }
}
