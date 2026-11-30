//
//  PreviewProvider.swift
//  WriterTexPreview
//
//  Created by Vedant A. Desai on 11/8/26.
//

import Cocoa
import Quartz
import UniformTypeIdentifiers

/// Quick Look for `.wrtx` manuscripts: the saved text, shown as RTF.
import Cocoa
import Quartz
import AppKit
import SwiftUI

/// A text block that isn't a table cell otherwise shrinks to its narrowest
/// content, one character per line; these fill the width they sit in.
class MarkdownFullWidthBlock: NSTextBlock {
    override init() {
        super.init()
        setValue(100, type: .percentageValueType, for: .width)
    }
    required init?(coder: NSCoder) { super.init(coder: coder) }
}
final class MarkdownQuoteBlock: MarkdownFullWidthBlock {}

class PreviewProvider: NSViewController, QLPreviewingController {
    private struct Saved: Decodable { let rtfd: Data }

    private let scrollView = NSScrollView()
    private let textView = NSTextView()

    // Customize these to match WriterTex's exact editor palette
    private let deskBackgroundColor = NSColor.black
    private let pageBackgroundColor = NSColor.white // Warm paper
    private let defaultTextColor = NSColor.black // Ink black
    private let accentColor = NSColor.orange // Ink black

    func quoteBlock() -> MarkdownQuoteBlock {
        let block = MarkdownQuoteBlock()
        block.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
        block.setBorderColor(.secondaryLabelColor.withAlphaComponent(0.5), for: .minX)
        block.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
        return block
    }

    override func loadView() {
        // 1. Root view (the "desk" backdrop around the page)
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 1000))
        rootView.wantsLayer = true
        rootView.layer?.backgroundColor = deskBackgroundColor.cgColor

        // 2. Configure ScrollView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = deskBackgroundColor
        rootView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: rootView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor)
        ])

        // 3. Configure NSTextView (the actual WriterTex "page")
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = pageBackgroundColor
        textView.textContainerInset = NSSize(width: 64, height: 72) // MS Word-style page margins
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        self.view = rootView
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let data = try Data(contentsOf: url)
        let markerPattern = try! NSRegularExpression(pattern: #"\[[^\]\n]*@[^\]\n]+\]"#)
        let attributedText = try Self.text(from: data)


        // Apply your exact foreground color to text that doesn't have an explicit color
        let styledText = NSMutableAttributedString(attributedString: attributedText)
        let fullRange = NSRange(location: 0, length: styledText.length)
        // 1. Apply defaultTextColor to text without an explicit custom color


        // 2. Selectively paint your citation markers with accentColor
        styledText.addAttribute(.foregroundColor, value: defaultTextColor, range: fullRange)
        let matches = markerPattern.matches(in: styledText.string, options: [], range: fullRange)
        for match in matches {
            styledText.addAttribute(.foregroundColor, value: accentColor, range: match.range)
        }

        await MainActor.run {
            self.textView.textStorage?.setAttributedString(styledText)
        }
    }

    private static func text(from data: Data) throws -> NSAttributedString {
        if data.isEmpty { return NSAttributedString() }
        if data.starts(with: Data("{\\rtf".utf8)) {
            return try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
        }
        let saved = try PropertyListDecoder().decode(Saved.self, from: data)
        return try NSAttributedString(
            data: saved.rtfd,
            options: [.documentType: NSAttributedString.DocumentType.rtfd],
            documentAttributes: nil
        )
    }
}

