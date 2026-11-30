import AppKit
import SwiftUI
@testable import WriterTex

/// Starts the production scenes: editor-only fixtures cannot detect removal of
/// the app's standard Edit menu and keyboard equivalents.
@main struct ManuscriptCommandChecks {
    @MainActor static func main() {
        setbuf(stdout, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            checkMenus()
            exit(0)
        }
        WriterTexApp.main()
    }

    @MainActor static func checkMenus() {
        func items(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { [$0] + ($0.submenu.map(items) ?? []) }
        }
        let commands = items(NSApp.mainMenu!)
        let expected: [(String, Selector)] = [
            ("x", #selector(NSText.cut(_:))),
            ("c", #selector(NSText.copy(_:))),
            ("v", #selector(NSText.paste(_:))),
            ("a", #selector(NSText.selectAll(_:)))
        ]
        for (key, action) in expected {
            let item = commands.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == .command }
            precondition(item != nil, "The production menu must provide Command-\(key.uppercased())")
            precondition(item?.action == action && item?.target == nil,
                         "Command-\(key.uppercased()) must use the native responder chain")
        }
        print("PASS: production Cut, Copy, Paste and Select All shortcuts retain native responder-chain actions")
    }
}
