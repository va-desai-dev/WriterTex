//
//  EquationSheet.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//


import SwiftUI
import SwiftMath

struct EquationEditorSheet: View {
    @State var draft: EquationDraft
    @State private var selection: TextSelection?
    @FocusState private var isSourceFocused: Bool
    let onInsert: (EquationDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    /// Snippets in the same calculator syntax the field accepts; `caret` is where the
    /// cursor lands inside the snippet (nil = after it).
    private let templates: [(label: LocalizedStringResource, symbol: String, snippet: String, caret: Int?)] = [
        ("Fraction", "a/b", "()/()", 1),
        ("Square Root", "√x", "sqrt()", 5),
        ("Exponent", "xⁿ", "^()", 2),
        ("Subscript", "xₙ", "_()", 2),
        ("Summation", "∑", "\\sum_{i=1}^{n} ", nil),
        ("Integral", "∫", "\\int_{a}^{b} ", nil),
        ("Limit", "lim", "\\lim_{x \\to \\infty} ", nil),
        ("Matrix", "[ ]", "\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}", nil),
        ("Alpha", "α", "alpha ", nil),
        ("Beta", "β", "beta ", nil),
        ("Theta", "θ", "theta ", nil),
        ("Plus/Minus", "±", "+- ", nil),
        ("Not Equal", "≠", "!= ", nil),
        ("Approx", "≈", "~= ", nil),
        ("Less/Equal", "≤", "<= ", nil),
        ("Greater/Equal", "≥", ">= ", nil),
        ("Multiply", "×", "\\times", nil)
    ]

    private var convertedLaTeX: String {
        SimpleMathConverter.toLaTeX(draft.latex)
    }

    private var canInsert: Bool {
        !convertedLaTeX.isEmpty && EquationAttachment.parses(convertedLaTeX)
    }

    var body: some View {
        VStack(spacing: 16) {
            // 1. Live Rendered Preview Box
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .textBackgroundColor))
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                if convertedLaTeX.isEmpty {
                    Text("Preview appears here")
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        MathPreviewView(
                            latex: convertedLaTeX,
                            fontSize: 22,
                            textColor: NSColor(AppTheme.shared.foreground)
                        )
                        .scenePadding()
                    }
                }
            }
            .frame(height: 110)

            // 2. Plain-Math Toolbar Buttons
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(templates, id: \.snippet) { item in
                        Button(item.symbol) {
                            insertSnippet(item.snippet, caret: item.caret)
                        }
                        .help(Text(item.label))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            TextField("Type formula, e.g. (x - mu) / sigma", text: $draft.latex, selection: $selection)
                .textFieldStyle(.plain)
                .font(.system(size: 16, design: .monospaced))
                .foregroundStyle(AppTheme.shared.foreground)
                .focused($isSourceFocused)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
        }
        .safeAreaBarOrInset(edge: .bottom) {
            PaneBar(edge: .bottom) {
                if !convertedLaTeX.isEmpty && !canInsert {
                    Text("Check the formula for unbalanced brackets or unknown commands.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Insert") {
                    draft.latex = convertedLaTeX
                    onInsert(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canInsert)
            }
        }
        .safeAreaBarOrInset(edge: .top, alignment: .leading) {
            PaneBar(showsDivider: false) {
                Text("Equation Editor")
                    .font(.headline)
            }
        }
        .padding(20)
        .presentationBackground(AppTheme.shared.card)
        .onAppear { isSourceFocused = true }
    }

    /// Replaces the source selection, or inserts at the caret; appends when the field has none.
    /// Leaves the caret at `caret` inside the snippet, e.g. between the parentheses of `sqrt()`.
    private func insertSnippet(_ snippet: String, caret: Int?) {
        let text = draft.latex
        var range = text.endIndex..<text.endIndex
        switch selection?.indices {
            case .selection(let selected)? where selected.upperBound <= text.endIndex:
                range = selected
            default:
                break
        }
        // Keep words and groups apart (`x alpha`, `2 ()/()`), but let scripts attach (`x^()`).
        let previous = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
        let needsSpace = (previous?.isLetter == true || previous?.isNumber == true)
        && (snippet.first?.isLetter == true || snippet.first == "(")
        let inserted = (needsSpace ? " " : "") + snippet
        let offset = text.distance(from: text.startIndex, to: range.lowerBound)
        + (needsSpace ? 1 : 0) + (caret ?? snippet.count)
        draft.latex.replaceSubrange(range, with: inserted)
        selection = TextSelection(insertionPoint: draft.latex.index(draft.latex.startIndex, offsetBy: offset))
        isSourceFocused = true
    }
}


struct EquationDraft: Identifiable {
    let id = UUID()
    var range: NSRange?       // nil = insert at cursor; non-nil = replace existing attachment
    var latex: String
}

struct MathPreviewView: NSViewRepresentable {
    let latex: String
    let fontSize: CGFloat
    let textColor: NSColor

    func makeNSView(context: Context) -> MTMathUILabel {
        let label = MTMathUILabel()
        label.textAlignment = .center
        label.labelMode = .display
        return label
    }

    func updateNSView(_ nsView: MTMathUILabel, context: Context) {
        nsView.latex = latex
        nsView.fontSize = fontSize
        nsView.textColor = textColor
    }
}

struct LaTeXTemplates {
    let operations: [(label: String, symbol: String)] = [
        ("Operators", "±"),
        ("Calculus", "∫"),
        ("Sets", "[ ]"),
        ("Symbols", "β"),
        ("Series", "∑"),
        ("Algebriac", "a/b")
    ]
}
/// A display equation. The LaTeX is the content; the cell typesets it each time it's
/// laid out, in the paragraph's font size and text color, so it stays sharp at any
/// scale and follows the document's colors. Files store the source, never pixels.
final class EquationAttachment: NSTextAttachment {
    let latex: String
    var displayScale: CGFloat = 1.0

    init(latex: String) {
        self.latex = latex
        super.init(data: nil, ofType: nil)
        installCell()
    }

    required init?(coder: NSCoder) {
        latex = coder.decodeObject(of: NSString.self, forKey: "latex") as String? ?? ""
        super.init(coder: coder)
        installCell()
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(latex as NSString, forKey: "latex")
    }

    private func installCell() {
        let cell = EquationAttachmentCell()
        cell.attachment = self
        attachmentCell = cell
    }

    static func parses(_ latex: String) -> Bool {
        var error: NSError?
        return MTMathListBuilder.build(fromString: latex, error: &error) != nil && error == nil
    }

    /// Typeset at `pointSize`: a resolution-independent image whose bottom `descent`
    /// points hang below the baseline. Nil when the LaTeX doesn't parse.
    func rendering(pointSize: CGFloat, color: NSColor) -> (image: NSImage, descent: CGFloat)? {
        var math = MathImage(latex: latex, fontSize: pointSize, textColor: color, labelMode: .display)
        let (error, image, layout) = math.asImage()
        guard error == nil, let image, let layout, image.size.width > 0, image.size.height > 0 else { return nil }
        return (image, layout.descent)
    }

    /// A plain image attachment for exports that can only embed pictures.
    func picture(pointSize: CGFloat, color: NSColor) -> NSTextAttachment? {
        guard let (image, descent) = rendering(pointSize: pointSize, color: color) else { return nil }
        let picture = NSTextAttachment()
        picture.image = image
        picture.bounds = CGRect(x: 0, y: -descent, width: image.size.width, height: image.size.height)
        return picture
    }
}

/// Draws an `EquationAttachment` in TextKit 1, shrunk to fit a narrow line like a figure.
final class EquationAttachmentCell: NSTextAttachmentCell {
    private var cached: (pointSize: CGFloat, color: NSColor, image: NSImage, descent: CGFloat)?

    /// The run's font and color, so restyling the paragraph restyles the equation.
    /// A dynamic color (the paper's automatic ink) is resolved in `appearance`, the text
    /// view's, so the cache sees a new color and retypesets when View ▸ Paper flips it.
    private func rendering(at charIndex: Int, in layoutManager: NSLayoutManager?,
                           appearance: NSAppearance?) -> (image: NSImage, descent: CGFloat) {
        var pointSize = NSFont.systemFontSize, color = NSColor.black
        if let storage = layoutManager?.textStorage, charIndex >= 0, charIndex < storage.length {
            pointSize = (storage.attribute(.font, at: charIndex, effectiveRange: nil) as? NSFont)?.pointSize ?? pointSize
            color = storage.attribute(.foregroundColor, at: charIndex, effectiveRange: nil) as? NSColor ?? color
        }
        let appearance = appearance ?? layoutManager?.firstTextView?.effectiveAppearance ?? NSAppearance.currentDrawing()
        var resolved = color
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? color
        }
        let zoom = (attachment as? EquationAttachment)?.displayScale ?? 1.0
        return rendering(pointSize: pointSize * zoom, color: resolved)
    }

    private func rendering(pointSize: CGFloat, color: NSColor) -> (image: NSImage, descent: CGFloat) {
        if let cached, cached.pointSize == pointSize, cached.color == color { return (cached.image, cached.descent) }
        let latex = (attachment as? EquationAttachment)?.latex ?? ""
        // A file can hold LaTeX this SwiftMath can't typeset; show the source rather than nothing.
        let result = (attachment as? EquationAttachment)?.rendering(pointSize: pointSize, color: color)
        ?? Self.source(latex, pointSize: pointSize, color: color)
        cached = (pointSize, color, result.image, result.descent)
        return result
    }

    private static func source(_ latex: String, pointSize: CGFloat, color: NSColor) -> (image: NSImage, descent: CGFloat) {
        let font = NSFont.monospacedSystemFont(ofSize: pointSize, weight: .regular)
        let text = NSAttributedString(string: latex.isEmpty ? "?" : latex, attributes: [.font: font, .foregroundColor: color])
        let size = text.size()
        let image = NSImage(size: size, flipped: false) { _ in
            text.draw(at: CGPoint(x: 0, y: -font.descender))
            return true
        }
        return (image, -font.descender)
    }

    // AppKit declares these nonisolated; the editor and exports lay out on the main thread.
    nonisolated override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                                        glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        MainActor.assumeIsolated {
            let (image, descent) = rendering(at: charIndex, in: textContainer.layoutManager,
                                             appearance: textContainer.textView?.effectiveAppearance)
            let available = max(1, lineFrag.width - 2 * textContainer.lineFragmentPadding)
            let scale = min(1, available / max(image.size.width, 1))
            return CGRect(x: 0, y: -descent * scale, width: image.size.width * scale, height: image.size.height * scale)
        }
    }

    nonisolated override func cellSize() -> NSSize {
        MainActor.assumeIsolated { rendering(pointSize: NSFont.systemFontSize, color: .black).image.size }
    }

    nonisolated override func cellBaselineOffset() -> NSPoint {
        MainActor.assumeIsolated { NSPoint(x: 0, y: -rendering(pointSize: NSFont.systemFontSize, color: .black).descent) }
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {
        rendering(at: charIndex, in: layoutManager, appearance: controlView?.effectiveAppearance).image
            .draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        rendering(pointSize: NSFont.systemFontSize, color: .black).image
            .draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

/// Turns calculator-style input (`(x - mu) / sigma`, `sqrt(x^2 + 1)`, `e^(x+1)`) into LaTeX.
/// LaTeX typed or inserted alongside it is left as is, so the two can be mixed and stored
/// equations reopen unchanged.
enum SimpleMathConverter {
    static func toLaTeX(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        var result = trimmed

        // 1. Common operators & Greek words
        let replacements: [(String, String)] = [
            ("+-", "\\pm "),
            ("!=", "\\neq "),
            ("<=", "\\le "),
            (">=", "\\ge "),
            ("~=", "\\approx "),
            ("->", "\\to "),
            ("*", "\\cdot "),
            ("inf", "\\infty "),
            ("alpha", "\\alpha "),
            ("beta", "\\beta "),
            ("gamma", "\\gamma "),
            ("delta", "\\delta "),
            ("theta", "\\theta "),
            ("lambda", "\\lambda "),
            ("mu", "\\mu "),
            ("sigma", "\\sigma "),
            ("chi", "\\chi "),
            ("omega", "\\omega "),
            ("Sigma", "\\sum "),
            ("Delta", "\\Delta ")
        ]

        for (word, latex) in replacements {
            if word.first?.isLetter == true {
                // Whole words only, and never the name of a LaTeX command like `\mu`.
                // The template is escaped so its backslash survives the regex replacement.
                result = result.replacingOccurrences(
                    of: "(?<!\\\\)\\b\(word)\\b",
                    with: NSRegularExpression.escapedTemplate(for: latex),
                    options: .regularExpression
                )
            } else {
                result = result.replacingOccurrences(of: word, with: latex)
            }
        }

        // 2. Calculator groups -> LaTeX groups, nesting allowed:
        //    sqrt(...) -> \sqrt{...}, x^(2n) -> x^{2n}, x_(i+1) -> x_{i+1}
        var chars = Array(result)
        convertGroups(opening: Array("sqrt("), to: Array("\\sqrt{"), in: &chars)
        convertGroups(opening: Array("^("), to: Array("^{"), in: &chars)
        convertGroups(opening: Array("_("), to: Array("_{"), in: &chars)

        // 3. Fractions last, so exponents, roots, and subscripts travel with their base.
        convertFractions(in: &chars)

        return String(chars)
    }

    private static let closers: [Character: Character] = [")": "(", "}": "{", "]": "["]
    private static let openers: [Character: Character] = ["(": ")", "{": "}", "[": "]"]

    /// Rewrites each `opening ... )` as `replacement ... }`, matching nested brackets.
    private static func convertGroups(opening: [Character], to replacement: [Character], in chars: inout [Character]) {
        var i = 0
        while i + opening.count <= chars.count {
            let isMatch = Array(chars[i..<i + opening.count]) == opening
            // `sqrt(` must start a word: not `\sqrt(` or `xsqrt(`.
            let startsWord = opening.first?.isLetter != true || i == 0
            || !(chars[i - 1].isLetter || chars[i - 1] == "\\")
            if isMatch, startsWord, let close = matchForward(chars, from: i + opening.count - 1) {
                chars[close] = "}"
                chars.replaceSubrange(i..<i + opening.count, with: replacement)
                i += replacement.count
            } else {
                i += 1
            }
        }
    }

    /// Rewrites each `a / b` as `\frac{a}{b}`, left to right, so `1/2/3` nests like a calculator.
    private static func convertFractions(in chars: inout [Character]) {
        var searchFrom = 0
        while let slash = chars[searchFrom...].firstIndex(of: "/") {
            guard let left = leftOperand(chars, before: slash),
                  let right = rightOperand(chars, after: slash) else {
                searchFrom = slash + 1
                continue
            }
            let numerator = strippingParentheses(Array(chars[left]))
            let denominator = strippingParentheses(Array(chars[right]))
            let fraction = Array("\\frac{") + numerator + ["}", "{"] + denominator + ["}"]
            chars.replaceSubrange(left.lowerBound..<right.upperBound, with: fraction)
            searchFrom = left.lowerBound
        }
    }

    /// The atom ending just before `slash`: a bracketed group, a number or name, a LaTeX
    /// command with its `{}` arguments, and any `^`/`_` scripts attached to it.
    private static func leftOperand(_ chars: [Character], before slash: Int) -> Range<Int>? {
        var end = slash
        while end > 0, chars[end - 1] == " " { end -= 1 }
        var start = end
        while start > 0 {
            let c = chars[start - 1]
            if closers[c] != nil {
                guard let open = matchBackward(chars, from: start - 1) else { return nil }
                start = open
            } else if c.isLetter || c.isNumber || c == "." || c == "\\" || c == "^" || c == "_" {
                start -= 1
            } else {
                break
            }
        }
        return start < end ? start..<end : nil
    }

    /// The atom starting just after `slash`, read the same way as `leftOperand`.
    private static func rightOperand(_ chars: [Character], after slash: Int) -> Range<Int>? {
        var start = slash + 1
        while start < chars.count, chars[start] == " " { start += 1 }
        var end = start
        if end < chars.count, chars[end] == "\\" { end += 1 }
        while end < chars.count {
            let c = chars[end]
            if openers[c] != nil {
                // A bare `(` only opens the operand; `x(` would be a new factor.
                guard end == start || c == "{" || chars[end - 1] == "^" || chars[end - 1] == "_",
                      let close = matchForward(chars, from: end) else { break }
                end = close + 1
            } else if c.isLetter || c.isNumber || c == "." {
                // After a group, letters start a new factor: `(a)/(b)c`.
                if end > start, closers[chars[end - 1]] != nil { break }
                end += 1
            } else if (c == "^" || c == "_"), end > start, end + 1 < chars.count {
                end += 1
                if openers[chars[end]] == nil { end += 1 }  // single-character script: `x^2`
            } else {
                break
            }
        }
        return start < end ? start..<end : nil
    }

    /// `(a + b)` -> `a + b` when the parentheses wrap the whole operand.
    private static func strippingParentheses(_ operand: [Character]) -> [Character] {
        guard operand.first == "(", operand.last == ")",
              matchForward(operand, from: 0) == operand.count - 1 else { return operand }
        return Array(operand.dropFirst().dropLast())
    }

    private static func matchForward(_ chars: [Character], from open: Int) -> Int? {
        var depth = 0
        for i in open..<chars.count {
            if openers[chars[i]] != nil { depth += 1 }
            if closers[chars[i]] != nil { depth -= 1; if depth == 0 { return i } }
        }
        return nil
    }

    private static func matchBackward(_ chars: [Character], from close: Int) -> Int? {
        var depth = 0
        for i in stride(from: close, through: 0, by: -1) {
            if closers[chars[i]] != nil { depth += 1 }
            if openers[chars[i]] != nil { depth -= 1; if depth == 0 { return i } }
        }
        return nil
    }
}
