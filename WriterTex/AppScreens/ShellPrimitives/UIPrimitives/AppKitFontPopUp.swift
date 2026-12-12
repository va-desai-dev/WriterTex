import SwiftUI
import AppKit

struct AppKitFontMenuButton: View {
    let selectedFamily: String?
    let styleDefaultFamily: String?
    let mixesFonts: Bool
    let monoOnly: Bool
    let isGlass: Bool?
    let onSelect: (String?) -> Void

    init(
        selectedFamily: String?,
        styleDefaultFamily: String? = nil,
        mixesFonts: Bool = false,
        monoOnly: Bool = false,
        isGlass: Bool? = true,
        onSelect: @escaping (String?) -> Void
    ) {
        self.selectedFamily = selectedFamily
        self.styleDefaultFamily = styleDefaultFamily
        self.mixesFonts = mixesFonts
        self.monoOnly = monoOnly
        self.isGlass = isGlass
        self.onSelect = onSelect
    }

    private var displayedName: String {
        if mixesFonts {
            return String(localized: "Multiple Fonts", comment: "Mixed fonts in selection")
        }
        return selectedFamily ?? styleDefaultFamily ?? (monoOnly ? "Courier New" : "Georgia")
    }

    private var popUp: InvisibleFontPopUp {
        InvisibleFontPopUp(
            selectedFamily: selectedFamily,
            styleDefaultFamily: styleDefaultFamily,
            mixesFonts: mixesFonts,
            monoOnly: monoOnly,
            accessibilityLabel: monoOnly
                ? String(localized: "Code Font", comment: "Accessibility label for the code font menu")
                : String(localized: "Font", comment: "Accessibility label for the font menu"),
            accessibilityValue: displayedName,
            onSelect: onSelect
        )
    }

    var body: some View {
        if isGlass == true {
            HStack(alignment: .center, spacing: 6) {
                Text(displayedName)
                    .font(.custom(mixesFonts ? "Georgia" : displayedName, size: 13))
                    .lineLimit(1)
                    .frame(height: 18, alignment: .leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 26)
            .padding(.horizontal, 12)
            .glassOrMaterial(in: Capsule())
            .accessibilityHidden(true)
            .overlay(popUp)
        } else {
            HStack {
                Text(displayedName)
                    .font(.custom(mixesFonts ? "Georgia" : displayedName, size: 13))
                    .lineLimit(1)
                    .frame(height: 18, alignment: .leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
            .overlay(popUp)
        }
    }
}

/// Installed font families, read once and again whenever the system's font set changes.
@MainActor
private final class FontCatalog {
    static let shared = FontCatalog()

    private(set) var allFamilies: [String] = []
    private(set) var monoFamilies: [String] = []
    private var isStale = true

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSFont.fontSetChangedNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { FontCatalog.shared.isStale = true }
        }
    }

    func refreshIfNeeded() {
        guard isStale else { return }
        isStale = false
        allFamilies = NSFontManager.shared.availableFontFamilies
            .filter { !$0.hasPrefix(".") }
            .sorted()
        monoFamilies = Array(Set(
            (NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? [])
                .compactMap { NSFont(name: $0, size: NSFont.systemFontSize)?.familyName }
                .filter { !$0.hasPrefix(".") }
        )).sorted()
    }
}

private struct InvisibleFontPopUp: NSViewRepresentable {
    let selectedFamily: String?
    let styleDefaultFamily: String?
    let mixesFonts: Bool
    let monoOnly: Bool
    let accessibilityLabel: String
    let accessibilityValue: String
    let onSelect: (String?) -> Void

    static let styleDefaultMarker = "__style_default__"

    func makeCoordinator() -> Coordinator { Coordinator(popUp: self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.isBordered = false
        button.title = ""
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        button.alphaValue = 0.011 // Keeps hit-testing active while letting SwiftUI draw the pill
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged(_:))
        // The items are built as the menu opens; until then it holds the shown family.
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = context.coordinator
        menu.addItem(NSMenuItem(title: accessibilityValue, action: nil, keyEquivalent: ""))
        button.menu = menu
        context.coordinator.button = button
        update(button, context: context)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.popUp = self
        update(button, context: context)
    }

    private func update(_ button: NSPopUpButton, context: Context) {
        button.isEnabled = context.environment.isEnabled
        button.setAccessibilityLabel(accessibilityLabel)
        button.setAccessibilityValue(accessibilityValue)
    }

    enum RecentFontsStore {
        private static let key = "WriterTex.recentFontFamilies"
        private static let maxCount = 5

        static func load() -> [String] {
            UserDefaults.standard.stringArray(forKey: key) ?? []
        }

        static func record(_ family: String) {
            var current = load().filter { $0 != family }
            current.insert(family, at: 0)
            if current.count > maxCount {
                current = Array(current.prefix(maxCount))
            }
            UserDefaults.standard.set(current, forKey: key)
        }
    }

    /// Fills `menu` for the current selection and returns the item to show as chosen.
    @MainActor
    func populate(_ menu: NSMenu) -> NSMenuItem? {
        let catalog = FontCatalog.shared
        catalog.refreshIfNeeded()
        menu.removeAllItems()

        if let styleDefaultFamily {
            let title = String(localized: "Style Font (\(styleDefaultFamily))", comment: "Follow style font")
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = Self.styleDefaultMarker
            item.attributedTitle = styledTitle(title, family: styleDefaultFamily)
            menu.addItem(item)
            menu.addItem(.separator())
        }

        if monoOnly {
            menu.addItem(.sectionHeader(title: String(localized: "Monospace", comment: "Font menu section")))
            for family in catalog.monoFamilies { menu.addItem(makeItem(family)) }
        } else {
            let recommended = ["Georgia", "Times New Roman", "Helvetica Neue", "Avenir Next"].filter { catalog.allFamilies.contains($0) }
            let recents = RecentFontsStore.load().filter { catalog.allFamilies.contains($0) }

            if !recents.isEmpty {
                menu.addItem(.sectionHeader(title: String(localized: "Recent", comment: "Font menu section")))
                for family in recents { menu.addItem(makeItem(family)) }
                menu.addItem(.separator())
            }
            if !recommended.isEmpty {
                menu.addItem(.sectionHeader(title: String(localized: "Recommended", comment: "Font menu section")))
                for family in recommended { menu.addItem(makeItem(family)) }
                menu.addItem(.separator())
            }
            if !catalog.monoFamilies.isEmpty {
                menu.addItem(.sectionHeader(title: String(localized: "Monospace", comment: "Font menu section")))
                for family in catalog.monoFamilies { menu.addItem(makeItem(family)) }
                menu.addItem(.separator())
            }
            menu.addItem(.sectionHeader(title: String(localized: "All Fonts", comment: "Font menu section")))
            for family in catalog.allFamilies { menu.addItem(makeItem(family)) }
        }

        // A mixed selection is in no one family, so nothing reads as chosen.
        guard !mixesFonts else { return nil }
        let target = selectedFamily ?? (styleDefaultFamily != nil ? Self.styleDefaultMarker : nil)
        return target.flatMap { target in menu.items.first { ($0.representedObject as? String) == target } }
    }

    private func makeItem(_ family: String) -> NSMenuItem {
        let item = NSMenuItem(title: family, action: nil, keyEquivalent: "")
        item.representedObject = family
        item.attributedTitle = styledTitle(family, family: family)
        return item
    }

    private func styledTitle(_ text: String, family: String) -> NSAttributedString {
        // By family, not PostScript name: families like Avenir Next have no face named after them.
        let menuFont = NSFont.menuFont(ofSize: 13)
        let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 13) ?? menuFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 18
        paragraph.maximumLineHeight = 18
        paragraph.lineBreakMode = .byTruncatingTail

        // Clamp extreme ascender/descender drift so tall-metric fonts stay vertically centered
        let metricDiff = (font.ascender + font.descender) - (menuFont.ascender + menuFont.descender)
        let baselineCorrection = max(-3, min(3, -metricDiff * 0.35))

        return NSAttributedString(string: text, attributes: [
            .font: font,
            .paragraphStyle: paragraph,
            .baselineOffset: baselineCorrection
        ])
    }

    final class Coordinator: NSObject, NSMenuDelegate {
        var popUp: InvisibleFontPopUp
        weak var button: NSPopUpButton?

        init(popUp: InvisibleFontPopUp) {
            self.popUp = popUp
        }

        /// Builds the items only when the menu opens, so selection changes in the
        /// editor don't rebuild hundreds of styled items, and recents stay current.
        func menuNeedsUpdate(_ menu: NSMenu) {
            let chosen = popUp.populate(menu)
            if let chosen { button?.select(chosen) } else { button?.select(nil) }
        }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            guard let raw = sender.selectedItem?.representedObject as? String else { return }
            if raw == InvisibleFontPopUp.styleDefaultMarker {
                popUp.onSelect(nil)
            } else {
                RecentFontsStore.record(raw)
                popUp.onSelect(raw)
            }
        }
    }
}
