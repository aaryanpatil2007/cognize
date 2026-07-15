import SwiftUI

/// Parsed block-level markdown, tuned for the model's output format.
enum MDBlock: Identifiable, Equatable {
    case heading(String)
    case paragraph(String)
    case bullet(String)
    case numbered(Int, String)
    case flow([FlowEdge])
    case code(String)
    case actions([MDAction])
    case math(String)

    var id: String {
        switch self {
        case .heading(let s): return "h:\(s)"
        case .paragraph(let s): return "p:\(s)"
        case .bullet(let s): return "b:\(s)"
        case .numbered(let n, let s): return "n:\(n):\(s)"
        case .flow(let e): return "f:\(e.map(\.id).joined())"
        case .code(let s): return "c:\(s)"
        case .actions(let a): return "a:\(a.map(\.value).joined())"
        case .math(let m): return "m:\(m)"
        }
    }
}

struct MDAction: Equatable {
    enum Kind { case open, copy }
    let kind: Kind
    let value: String
    var label: String {
        switch kind {
        case .open: return URL(string: value)?.host.map { "Open \($0)" } ?? "Open link"
        case .copy: return "Copy"
        }
    }
}

struct FlowEdge: Equatable {
    let from: String
    let to: String
    var id: String { "\(from)->\(to)" }
}

enum Markdown {
    static func parse(_ rawText: String) -> [MDBlock] {
        // Normalize LaTeX display delimiters \[ \] to $$ so we can fence on them.
        let text = rawText
            .replacingOccurrences(of: "\\[", with: "\n$$\n")
            .replacingOccurrences(of: "\\]", with: "\n$$\n")
        var blocks: [MDBlock] = []
        var paragraph: [String] = []
        var codeLines: [String] = []
        var inCode = false
        var codeLang = ""
        var inMath = false
        var mathLines: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: " ")))
                paragraph = []
            }
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                if inCode {
                    if codeLang == "flow" {
                        let edges = codeLines.compactMap { line -> FlowEdge? in
                            let parts = line.components(separatedBy: "->")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                            guard parts.count >= 2,
                                  !parts[0].isEmpty, !parts[1].isEmpty,
                                  parts[0].rangeOfCharacter(from: .letters) != nil,
                                  parts[1].rangeOfCharacter(from: .letters) != nil else { return nil }
                            return FlowEdge(from: parts[0], to: parts[1])
                        }
                        blocks.append(edges.isEmpty ? .code(codeLines.joined(separator: "\n")) : .flow(edges))
                    } else if codeLang == "actions" || codeLang == "action" {
                        let actions = codeLines.compactMap { line -> MDAction? in
                            let trimmed = line.trimmingCharacters(in: .whitespaces)
                            if trimmed.uppercased().hasPrefix("OPEN ") {
                                let url = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                                return url.hasPrefix("http") ? MDAction(kind: .open, value: url) : nil
                            }
                            if trimmed.uppercased().hasPrefix("COPY ") {
                                return MDAction(kind: .copy, value: String(trimmed.dropFirst(5)))
                            }
                            return nil
                        }
                        blocks.append(actions.isEmpty ? .code(codeLines.joined(separator: "\n")) : .actions(actions))
                    } else {
                        blocks.append(.code(codeLines.joined(separator: "\n")))
                    }
                    codeLines = []
                    inCode = false
                } else {
                    flushParagraph()
                    inCode = true
                    codeLang = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            if inCode { codeLines.append(rawLine); continue }

            // Display math: a line that is exactly $$ toggles a math block;
            // a one-line $$ ... $$ is emitted directly.
            if line == "$$" {
                if inMath {
                    let latex = mathLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                    if !latex.isEmpty { blocks.append(.math(latex)) }
                    mathLines = []
                    inMath = false
                } else {
                    flushParagraph()
                    inMath = true
                }
                continue
            }
            if inMath { mathLines.append(line); continue }
            if line.hasPrefix("$$"), line.hasSuffix("$$"), line.count > 4 {
                flushParagraph()
                let latex = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                if !latex.isEmpty { blocks.append(.math(latex)) }
                continue
            }

            if line.isEmpty { flushParagraph(); continue }

            if line.hasPrefix("#") {
                flushParagraph()
                blocks.append(.heading(line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flushParagraph()
                blocks.append(.bullet(String(line.dropFirst(2))))
            } else if let match = line.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
                flushParagraph()
                let number = Int(line[..<match.upperBound].prefix(while: \.isNumber)) ?? 0
                blocks.append(.numbered(number, String(line[match.upperBound...])))
            } else {
                paragraph.append(line)
            }
        }
        if inCode { blocks.append(.code(codeLines.joined(separator: "\n"))) }
        if inMath {
            let latex = mathLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !latex.isEmpty { blocks.append(.math(latex)) }
        }
        flushParagraph()
        return blocks
    }

    /// Inline markdown (bold, italic, code) via AttributedString.
    static func inline(_ text: String) -> AttributedString {
        var attr = (try? AttributedString(markdown: text,
                               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        // Inline `code` spans: size the monospace to sit level with the
        // handwritten body, and give it a subtle highlighted box so its
        // boundaries are clear.
        for run in attr.runs where run.inlinePresentationIntent?.contains(.code) == true {
            attr[run.range].font = .system(size: 12.5, design: .monospaced)
            attr[run.range].foregroundColor = Theme.ink
            attr[run.range].backgroundColor = Theme.codeTint
        }
        return attr
    }
}
