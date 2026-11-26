import AppKit
@testable import WriterTex

/// Checks write fixtures in Markdown shorthand because it's short; WriterTex
/// itself never reads Markdown. This builds what the editor would hold for it
/// from Foundation's parse, using the app's own style sheet, list and table builders.
extension MarkdownRichText {
    func load(_ markdown: String) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: markdown, options: options) else {
            return NSAttributedString(string: markdown, attributes: style.bodyAttributes)
        }
        // Foundation forgets which marker began an unordered list; `-` is dashed, `*` and `+` bulleted.
        var markers = markdown.components(separatedBy: .newlines).compactMap { line -> MarkdownListKind? in
            let trimmed = line.drop { $0 == " " }
            if let first = trimmed.first, "-*+".contains(first), trimmed.dropFirst().first == " " { return first == "-" ? .dashed : .bulleted }
            return trimmed.prefix { $0.isNumber }.isEmpty || !trimmed.drop(while: { $0.isNumber }).hasPrefix(". ") ? nil : .numbered
        }[...]

        // One block per paragraph: consecutive runs that share a presentation intent.
        var blocks: [(intent: PresentationIntent?, text: NSMutableAttributedString)] = []
        // `==` marks a highlight, which Foundation's Markdown doesn't know; it can span runs.
        var highlighting = false
        for run in parsed.runs {
            if blocks.last?.intent != run.presentationIntent { highlighting = false }
            var inline: MarkdownInlineStyle = []
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.stronglyEmphasized) { inline.insert(.strong) }
            if intent.contains(.emphasized) { inline.insert(.emphasis) }
            if intent.contains(.strikethrough) { inline.insert(.strikethrough) }
            if intent.contains(.code) { inline.insert(.code) }
            let characters = String(parsed[run.range].characters)
            let segments = intent.contains(.code) ? [characters] : characters.components(separatedBy: "==")
            let piece = NSMutableAttributedString()
            for (index, segment) in segments.enumerated() {
                if index > 0 { highlighting.toggle() }
                var attributes = style.bodyAttributes
                var styled = inline
                if highlighting { styled.insert(.highlight) }
                styled.store(in: &attributes)
                attributes[.link] = run.link
                piece.append(NSAttributedString(string: segment, attributes: attributes))
            }
            if let last = blocks.last, last.intent == run.presentationIntent { last.text.append(piece) }
            else { blocks.append((run.presentationIntent, piece)) }
        }

        let result = NSMutableAttributedString()
        var quotes: [Int: MarkdownQuoteBlock] = [:]
        var index = 0
        func finish(_ paragraph: NSAttributedString) {
            if result.length > 0, !result.string.hasSuffix("\n") {
                result.append(NSAttributedString(string: "\n", attributes: result.attributes(at: result.length - 1, effectiveRange: nil)))
            }
            result.append(paragraph)
        }
        while index < blocks.count {
            let components = blocks[index].intent?.components ?? []
            // Outermost first, so nested quotes stack in reading order.
            let quoteBlocks: [NSTextBlock] = components.reversed().compactMap { component in
                guard case .blockQuote = component.kind else { return nil }
                if quotes[component.identity] == nil { quotes[component.identity] = style.quoteBlock() }
                return quotes[component.identity]
            }
            func quoted(_ text: NSAttributedString) -> NSAttributedString {
                guard !quoteBlocks.isEmpty else { return text }
                let output = NSMutableAttributedString(attributedString: text)
                output.enumerateAttributes(in: NSRange(location: 0, length: output.length)) { attributes, range, _ in
                    let paragraph = (attributes[.paragraphStyle] as? NSParagraphStyle ?? style.bodyParagraphStyle).mutableCopy() as! NSMutableParagraphStyle
                    paragraph.textBlocks = quoteBlocks + paragraph.textBlocks
                    output.addAttribute(.paragraphStyle, value: style.spaced(paragraph, heading: attributes[.markdownHeading] as? Int), range: range)
                }
                return output
            }

            if let table = components.first(where: { if case .table = $0.kind { true } else { false } }),
               case .table(let columns) = table.kind {
                var rows: [[NSAttributedString]] = [], lastRow: Int?
                while index < blocks.count, let parts = blocks[index].intent?.components, parts.contains(where: { $0.identity == table.identity }) {
                    let row = parts.first { if case .tableRow = $0.kind { true } else if case .tableHeaderRow = $0.kind { true } else { false } }
                    if row?.identity != lastRow { rows.append([]); lastRow = row?.identity }
                    rows[rows.count - 1].append(blocks[index].text)
                    index += 1
                }
                finish(quoted(self.table(rows, alignments: columns.map(\.alignment)).text))
                continue
            }

            if let list = components.last(where: { if case .orderedList = $0.kind { true } else if case .unorderedList = $0.kind { true } else { false } }) {
                let items = NSMutableAttributedString()
                var kind: MarkdownListKind?, start = 1, lastItem: Int?
                while index < blocks.count, let parts = blocks[index].intent?.components, parts.contains(where: { $0.identity == list.identity }) {
                    let item = parts.first { if case .listItem = $0.kind { true } else { false } }
                    if item?.identity != lastItem {
                        let marker = markers.popFirst()
                        if kind == nil {
                            if case .orderedList = list.kind { kind = .numbered } else { kind = marker == .dashed ? .dashed : .bulleted }
                            if case .listItem(let ordinal) = item?.kind { start = ordinal }
                        }
                        if items.length > 0 { items.append(NSAttributedString(string: "\n", attributes: style.bodyAttributes)) }
                        lastItem = item?.identity
                    } else {
                        items.append(NSAttributedString(string: " ", attributes: style.bodyAttributes))
                    }
                    items.append(blocks[index].text)
                    index += 1
                }
                finish(quoted(applyingList(kind, startingAt: start, to: items, typingAttributes: style.bodyAttributes)))
                continue
            }

            let text = blocks[index].text
            index += 1
            switch components.first?.kind {
            case .header(let level):
                finish(quoted(applyingHeading(level, to: text)))
            case .codeBlock(let language):
                let block = style.codeBlock(language: language ?? "")
                let paragraph = style.bodyParagraphStyle.mutableCopy() as! NSMutableParagraphStyle
                paragraph.textBlocks = [block]
                var attributes = style.bodyAttributes
                attributes[.paragraphStyle] = paragraph
                style.apply(to: &attributes)
                var code = text.string
                if code.hasSuffix("\n") { code.removeLast() }
                finish(quoted(NSAttributedString(string: code, attributes: attributes)))
            case .thematicBreak:
                let paragraph = style.bodyParagraphStyle.mutableCopy() as! NSMutableParagraphStyle
                paragraph.textBlocks = [style.ruleBlock()]
                var attributes = style.bodyAttributes
                attributes[.paragraphStyle] = paragraph
                style.apply(to: &attributes)
                finish(quoted(NSAttributedString(string: "\u{00A0}", attributes: attributes)))
            default:
                style.restyle(text, in: NSRange(location: 0, length: text.length))
                finish(quoted(text))
            }
        }
        style.restyle(result, in: NSRange(location: 0, length: result.length))
        style.recolor(result, in: NSRange(location: 0, length: result.length))
        ManuscriptCitations.updateLinks(in: result, editedRange: NSRange(location: 0, length: result.length))
        return result
    }
}
