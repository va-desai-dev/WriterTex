import AppKit

/// Case rules rewrite text using Foundation transformations. As Written leaves
/// the current letters alone; native Undo restores earlier text when desired.
enum MarkdownTextCase {
    static func supports(_ attributes: [NSAttributedString.Key: Any]) -> Bool {
        attributes[.markdownSpan] == nil && attributes[.attachment] == nil
            && attributes[.manuscriptReference] == nil && !ManuscriptCitations.isLink(attributes[.link])
            && !MarkdownInlineStyle(attributes).contains(.code)
            && !((attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.last is MarkdownCodeBlock)
    }

    /// Rewrites only `range`, retaining run formatting and mapping the selection
    /// through Unicode length changes such as ß → SS.
    @discardableResult static func apply(to text: NSMutableAttributedString, range: NSRange,
                                        style: MarkdownStyleSheet, selection: NSRange) -> NSRange {
        var rules = Set<ManuscriptStyle.Capitalization>()
        text.enumerateAttributes(in: range) { attributes, _, _ in
            if supports(attributes) { rules.insert(style.capitalization(for: attributes)) }
        }
        guard rules.contains(where: { $0 != .asTyped }) else { return selection }
        let original = NSAttributedString(attributedString: text)
        let source = original.string as NSString
        var words: [NSRange] = []
        if rules.contains(.title) {
            source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: [.byWords, .substringNotRequired]) { _, word, _, _ in
                words.append(word)
            }
        }
        func converted(_ range: NSRange, _ rule: ManuscriptStyle.Capitalization) -> String {
            let piece = source.substring(with: range)
            switch rule {
            case .asTyped: return piece
            case .upper: return piece.uppercased()
            case .lower: return piece.lowercased()
            case .title:
                let result = NSMutableString(string: piece)
                for word in words.reversed() {
                    let part = NSIntersectionRange(word, range)
                    guard part.length > 0 else { continue }
                    let value = source.substring(with: part)
                    result.replaceCharacters(in: NSRange(location: part.location - range.location, length: part.length),
                        with: part.location == word.location ? value.capitalized : value.lowercased())
                }
                return result as String
            }
        }
        var start = selection.location, end = NSMaxRange(selection)
        original.enumerateAttributes(in: range, options: .reverse) { attributes, run, _ in
            guard supports(attributes) else { return }
            let rule = style.capitalization(for: attributes)
            guard rule != .asTyped else { return }
            let changed = converted(run, rule)
            guard changed != source.substring(with: run) else { return }
            func mapped(_ offset: Int) -> Int {
                if offset >= NSMaxRange(run) { return offset + changed.utf16.count - run.length }
                if offset <= run.location { return offset }
                return run.location + converted(NSRange(location: run.location, length: offset - run.location), rule).utf16.count
            }
            start = mapped(start)
            end = mapped(end)
            text.replaceCharacters(in: run, with: NSAttributedString(string: changed, attributes: attributes))
        }
        return NSRange(location: start, length: end - start)
    }
}
