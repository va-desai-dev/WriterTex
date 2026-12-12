//
//  WindowCoordinator.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//


import AppKit
import ObjectiveC.runtime

/// Swaps AppKit's system UI font class methods for the system serif (New York), so
/// AppKit-drawn chrome matches the `.fontDesign(.serif)` applied to the SwiftUI scenes.
/// Each replacement calls the original method first, so default sizes (size 0), weights
/// and the system's script fallbacks are kept; only the design changes. The manuscript
/// editor is a page with its own saved fonts and asks for `unstyledSystemFont` instead.
nonisolated enum GlobalSerifAppearance {
    private typealias SizeIMP = @convention(c) (AnyObject, Selector, CGFloat) -> NSFont
    private typealias WeightIMP = @convention(c) (AnyObject, Selector, CGFloat, NSFont.Weight) -> NSFont

    private typealias AlertLayoutIMP = @convention(c) (NSAlert, Selector) -> Void

    // Written once during `install()` on launch, read-only afterwards.
    nonisolated(unsafe) private static var originals: [Selector: IMP] = [:]
    // Fonts are requested from any thread during layout; NSCache is thread-safe.
    private static let cache = NSCache<NSString, NSFont>()

    private static let sizeSelectors: [Selector] = [
        #selector(NSFont.systemFont(ofSize:)),
        #selector(NSFont.boldSystemFont(ofSize:)),
        #selector(NSFont.labelFont(ofSize:)),
        #selector(NSFont.menuFont(ofSize:)),
        #selector(NSFont.menuBarFont(ofSize:)),
        #selector(NSFont.controlContentFont(ofSize:)),
        #selector(NSFont.toolTipsFont(ofSize:)),
        #selector(NSFont.titleBarFont(ofSize:))
    ]
    private static let weightSelector = #selector(NSFont.systemFont(ofSize:weight:))

    static func install() {
        guard originals.isEmpty, let metaClass = object_getClass(NSFont.self) else { return }

        for sel in sizeSelectors {
            guard let method = class_getClassMethod(NSFont.self, sel) else { continue }
            let original = unsafeBitCast(method_getImplementation(method), to: SizeIMP.self)
            originals[sel] = method_getImplementation(method)
            let block: @convention(block) (AnyObject, CGFloat) -> NSFont = { cls, size in
                serif("\(sel)|\(size)") { original(cls, sel, size) }
            }
            class_replaceMethod(metaClass, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }

        if let method = class_getClassMethod(NSFont.self, weightSelector) {
            let sel = weightSelector
            let original = unsafeBitCast(method_getImplementation(method), to: WeightIMP.self)
            originals[sel] = method_getImplementation(method)
            let block: @convention(block) (AnyObject, CGFloat, NSFont.Weight) -> NSFont = { cls, size, weight in
                serif("\(sel)|\(size)|\(weight.rawValue)") { original(cls, sel, size, weight) }
            }
            class_replaceMethod(metaClass, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
        installMenuAndAlertHooks()
    }

    private static func installMenuAndAlertHooks() {
        NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let menu = notification.object as? NSMenu else { return }
            menu.font = serif("menu|\(NSFont.systemFontSize)") {
                NSFont.menuFont(ofSize: NSFont.systemFontSize)
            }
        }

        // NSAlert sets its own fonts without going through the NSFont class methods above,
        // so convert its labels and buttons once AppKit has laid it out. `runModal` and
        // `beginSheetModal` call `layout()` themselves when the caller hasn't.
        let layoutSelector = #selector(NSAlert.layout)
        guard let method = class_getInstanceMethod(NSAlert.self, layoutSelector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: AlertLayoutIMP.self)
        let block: @convention(block) (NSAlert) -> Void = { alert in
            original(alert, layoutSelector)
            MainActor.assumeIsolated { applySerifFonts(in: alert.window.contentView) }
        }
        class_replaceMethod(NSAlert.self, layoutSelector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }

    /// The serif version of a system UI font. Custom families (Georgia, a user's font)
    /// and fixed-pitch fonts are returned unchanged, so code-style text keeps its width.
    private static func serifIfSystem(_ font: NSFont) -> NSFont {
        guard font.fontName.hasPrefix("."), !font.isFixedPitch else { return font }
        return serif("\(font.fontName)|\(font.pointSize)") { font }
    }

    /// Converts static labels and buttons under `view`. Editable fields are left alone
    /// so typed text and its selection aren't reset.
    @MainActor
    private static func applySerifFonts(in view: NSView?) {
        for subview in view?.subviews ?? [] {
            if let field = subview as? NSTextField {
                if !field.isEditable, let font = field.font {
                    field.font = serifIfSystem(font)
                    let text = NSMutableAttributedString(attributedString: field.attributedStringValue)
                    var changed = false
                    text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                        guard let runFont = value as? NSFont else { return }
                        let converted = serifIfSystem(runFont)
                        if converted != runFont {
                            text.addAttribute(.font, value: converted, range: range)
                            changed = true
                        }
                    }
                    if changed { field.attributedStringValue = text }
                }
            } else if let button = subview as? NSButton, let font = button.font {
                button.font = serifIfSystem(font)
            }
            applySerifFonts(in: subview)
        }
    }

    /// The real sans-serif system font, for page content that must not follow the app chrome.
    static func unstyledSystemFont(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        guard let imp = originals[weightSelector] else { return .systemFont(ofSize: size, weight: weight) }
        return unsafeBitCast(imp, to: WeightIMP.self)(NSFont.self, weightSelector, size, weight)
    }

    private static func serif(_ key: String, _ base: () -> NSFont) -> NSFont {
        if let font = cache.object(forKey: key as NSString) { return font }
        let original = base()
        let font = original.fontDescriptor.withDesign(.serif)
            .flatMap { NSFont(descriptor: $0, size: original.pointSize) } ?? original
        cache.setObject(font, forKey: key as NSString)
        return font
    }
}
