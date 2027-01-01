//
//  AppTheme.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 11/2/26.
//
import SwiftUI


/// One interface color a theme defines. The raw value is the colorset's name
/// inside each theme's namespace folder.
enum ThemeRole: String, CaseIterable, Sendable {
    case card, foreground, accent, muted
}

/// An interface theme: a namespace folder under `Assets.xcassets/themes`
/// holding one colorset per `ThemeRole`. Each colorset carries its own Any and
/// Dark appearances, so Light and Dark mode come from the system color scheme.
///
/// Themes style the interface only. The editor's page and everything drawn on
/// it use `ManuscriptPalette`, which never reads a theme.
///
/// To add a theme, add a folder with the four colorsets and a case here.
enum ThemePreset: String, CaseIterable, Identifiable, Sendable {
    case writertex, azure

    var id: Self { self }

    /// Theme names are proper nouns, shown untranslated.
    var title: String {
        switch self {
        case .writertex: "WriterTex"
        case .azure: "Azure"
        }
    }

    /// The theme's color for `role`, resolved per appearance by AppKit.
    func color(_ role: ThemeRole) -> NSColor {
        if let color = NSColor(named: "themes/\(rawValue)/\(role.rawValue)") { return color }
        assertionFailure("Missing colorset themes/\(rawValue)/\(role.rawValue) in Assets.xcassets.")
        return switch role {
        case .card: .windowBackgroundColor
        case .foreground: .labelColor
        case .accent: .controlAccentColor
        case .muted: .secondaryLabelColor
        }
    }

    /// The theme stored under `code`. Unknown codes, including the IDs the
    /// retired JSON presets stored, fall back to WriterTex, or Azure for theirs.
    init(storedCode code: String?) {
        if let code, let preset = Self(rawValue: code) {
            self = preset
        } else if code?.hasPrefix("azure") == true {
            self = .azure
        } else {
            self = .writertex
        }
    }
}

/// The interface colors of the selected theme.
///
/// `@Observable`, so every view whose body reads one of the `Color` statics
/// below re-renders when the user picks another theme — no `.id()` reset that
/// would tear down open editors.
@Observable
final class AppTheme {
    static let shared = AppTheme()

    static let highlightColor = NSColor.systemYellow.withAlphaComponent(0.32)

    private(set) var preset = ThemePreset.writertex

    /// Applied to `NSApp`, so every window, sheet, and the editor's page follow it.
    private(set) var displayMode = DisplayMode.system {
        didSet { NSApplication.shared.appearance = displayMode.appearance }
    }

    var card: Color { Color(nsColor: preset.color(.card)) }
    var accent: Color { Color(nsColor: preset.color(.accent)) }
    var foreground: Color { Color(nsColor: preset.color(.foreground)) }
    var secondary: Color { Color(nsColor: preset.color(.muted)) }

    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    private init() {
        reload()
        NSApplication.shared.appearance = displayMode.appearance
        // Settings writes through `@AppStorage`; follow along.
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    /// Re-reads the settings, assigning only what changed so an unrelated
    /// defaults write doesn't invalidate every themed view.
    private func reload() {
        let defaults = UserDefaults.standard
        let preset = ThemePreset(storedCode: defaults[.themePreset])
        if self.preset != preset { self.preset = preset }
        let mode = defaults[.displayMode]
        if displayMode != mode { displayMode = mode }
    }


    /// Fill for the sidebar and inspector: the card nudged toward the
    /// foreground, so the side columns read apart from the editor's page.
    var sidePaneBackground: Color {
        card.mix(with: foreground, by: 0.04)
    }
}

extension Color {
    static var card: Color { AppTheme.shared.card }
    static var accentColor: Color { AppTheme.shared.accent }
    static var foreground: Color { AppTheme.shared.foreground }
    static var secondary: Color { AppTheme.shared.secondary }
}
