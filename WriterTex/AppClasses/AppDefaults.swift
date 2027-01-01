//
//  AppDefaults.swift
//  WriterTex
//

import Foundation
import SwiftUI

nonisolated struct NumericalLocalizations {
    static var ninetyFivePercent: String {
        0.95.formatted(.percent)
    }
}

/// SwiftUI installs its document controller during will-finish-launching.
/// Accessing NSDocumentController.shared before then creates an incompatible
/// controller and crashes DocumentGroup setup.
final class WriterTexAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModes.removeLegacyWorkspaceRecents()
    }
}

/// The factory values for every user setting backed by a `DefaultKey`.
///
/// The typed `@AppStorage(.key)` initializers read their default from the
/// registration domain, so these must be registered before any view that uses
/// them is created — `WriterTexApp.init` does that.
enum AppDefaults {

    static func register(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            DefaultKeys.displayMode.rawValue: DisplayMode.dark.rawValue,
            DefaultKeys.paperMode.rawValue: PaperMode.light.rawValue,

            // Find
            DefaultKeys.findUsesRegularExpression.rawValue: false,
            DefaultKeys.findIgnoresCase.rawValue: true,
            DefaultKeys.findMatchesFullWord.rawValue: false,
        ])
    }
}


// MARK: - Keys

/// A user-defaults key, typed by the value it stores, so `@AppStorage(.key)`
/// and `UserDefaults.standard[.key]` can't read it as the wrong type.
class DefaultKeys: @unchecked Sendable {
    let rawValue: String

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }
}

final class DefaultKey<Value>: DefaultKeys, @unchecked Sendable { }

extension DefaultKeys {
    /// The interface theme's namespace in `Assets.xcassets/themes`; see
    /// `ThemePreset`. Unset means WriterTex.
    static let themePreset = DefaultKey<String?>("app.theme.preset")
    /// Light, dark, or following the system; applied to every window.
    static let displayMode = DefaultKey<DisplayMode>("app.theme.displayMode")
    /// The manuscript page's own Light or Dark, independent of `displayMode`.
    static let paperMode = DefaultKey<PaperMode>("app.theme.paperMode")

    // Find, shared by every editor's find bar
    static let findUsesRegularExpression = DefaultKey<Bool>("findUsesRegularExpression")
    static let findIgnoresCase = DefaultKey<Bool>("findIgnoresCase")
    static let findMatchesFullWord = DefaultKey<Bool>("findMatchesFullWord")

    nonisolated static let userName = DefaultKey<String>("userName")
    nonisolated static let userAvatar = DefaultKey<Data>("userAvatar")
}


// MARK: - Access

extension UserDefaults {

    subscript(key: DefaultKey<Bool>) -> Bool {
        get { bool(forKey: key.rawValue) }
        set { set(newValue, forKey: key.rawValue) }
    }

    subscript(key: DefaultKey<String?>) -> String? {
        get { string(forKey: key.rawValue) }
        set { set(newValue, forKey: key.rawValue) }
    }

    /// An unreadable stored value falls back to the case whose raw value is 0.
    subscript<T>(key: DefaultKey<T>) -> T where T: RawRepresentable, T.RawValue == Int {
        get { T(rawValue: integer(forKey: key.rawValue)) ?? T(rawValue: 0)! }
        set { set(newValue.rawValue, forKey: key.rawValue) }
    }

    /// The value `AppDefaults.register` gave `key`.
    fileprivate func registered<T>(_ key: DefaultKey<T>) -> Any? {
        volatileDomain(forName: UserDefaults.registrationDomain)[key.rawValue]
    }
}

extension AppStorage {

    init(_ key: DefaultKey<Value>, store: UserDefaults? = nil) where Value == Bool {
        let initial = (store ?? .standard).registered(key) as? Bool ?? false
        self.init(wrappedValue: initial, key.rawValue, store: store)
    }

    init(_ key: DefaultKey<Value>, store: UserDefaults? = nil) where Value == String? {
        self.init(key.rawValue, store: store)
    }

    init(_ key: DefaultKey<Value>, store: UserDefaults? = nil) where Value: RawRepresentable, Value.RawValue == Int {
        let raw = (store ?? .standard).registered(key) as? Int ?? 0
        self.init(wrappedValue: Value(rawValue: raw) ?? Value(rawValue: 0)!, key.rawValue, store: store)
    }
}
