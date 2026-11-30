import AppKit
import SwiftUI

/// The manuscript editor's inline Find & Replace bar.
struct EditorFindBar: View {
    let session: EditorSession
    @Bindable private var strings: FindStrings = .shared
    @AppStorage(.findUsesRegularExpression) private var usesRegularExpression: Bool
    @AppStorage(.findIgnoresCase) private var ignoresCase: Bool
    @AppStorage(.findMatchesFullWord) private var matchesFullWord: Bool
    @State private var showsReplace = false
    @State private var findFocus = 0
    @State private var replaceFocus = 0

    var body: some View {
        if session.isFindBarPresented {
            VStack(spacing: 4) {
                PaneBar(edge: .top, showsDivider: false) {
                    modeMenu
                    FindField(text: $strings.findString, placeholder: String(localized: "Find"),
                              identifier: "editor.search.query",
                              message: session.findMessage,
                              focusRequest: session.findFocusRequest + findFocus,
                              onSubmit: { session.performFind(NSEvent.modifierFlags.contains(.shift) ? .previousMatch : .nextMatch) },
                              onDismiss: session.dismissFind) {
                    } trailing: {
                        MatchCaseToggle(ignoresCase: $ignoresCase)
                        Divider().opacity(0.5)
                        optionsMenu
                    }
                    .frame(maxWidth: .infinity)
                    Group {
                        navigationButtons
                            .frame(height: FindBarContent.rowHeight)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .modifier(FindBarContent())
                    .onExitCommand(perform: session.dismissFind)
                    .onAppear { findFocus += 1; session.incrementalSearch() }
                }
                if showsReplace {
                    PaneBar(edge: .top, showsDivider: false) {
                        FindField(text: $strings.replacementString, placeholder: String(localized: "Replace with"),
                                  identifier: "search.replacement",
                                  focusRequest: replaceFocus,
                                  onSubmit: { session.performFind(.replaceAndFind) },
                                  onDismiss: session.dismissFind) {
                            Image(systemName: "pencil")
                        }
                                  .frame(maxWidth: .infinity)
                                  .disabled(strings.findString.isEmpty)
                        DynamicLiquidGlassStrip {
                            Button { session.performFind(.replaceAndFind) } label: { Text("Replace") }
                                .help("Replace this match, then find the next one.")
                            Button { session.performFind(.replaceAll) } label: { Text("All") }
                                .help("Replace every match.")
                        }
                        .frame(height: FindBarContent.rowHeight)
                        .disabled(strings.findString.isEmpty)
                    }
                }
            }
            .onChange(of: strings.findString) { searchAgain() }
            .onChange(of: usesRegularExpression) { searchAgain() }
            .onChange(of: ignoresCase) { searchAgain() }
            .onChange(of: matchesFullWord) { searchAgain() }
            .onChange(of: session.isFindBarPresented) {
                if !session.isFindBarPresented { showsReplace = false }
            }
        }
    }

    /// Search as you type, in the key window's editor only.
    private func searchAgain() {
        session.findMessage = nil
        guard session.isFindBarPresented, session.findTextView?.window?.isKeyWindow == true else { return }
        session.incrementalSearch()
    }

    private var modeMenu: some View {
        FindModeMenu(showsChevron: true, showsReplace: $showsReplace) { replacing in
            if replacing { replaceFocus += 1 } else { findFocus += 1 }
        }
    }

    private var optionsMenu: some View {
        FindOptionsMenu(usesRegularExpression: $usesRegularExpression, matchesFullWord: $matchesFullWord)
    }

    private var navigationButtons: some View {
        DynamicLiquidGlassStrip {
            Button { session.performFind(.previousMatch) } label: { Image(systemName: "chevron.left").fillsFindRow() }
                .buttonStyle(.glassSegment)
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .help("Find the previous match (⇧⌘G)").accessibilityLabel("Find Previous")
                .disabled(strings.findString.isEmpty)
            Button { session.performFind(.nextMatch) } label: { Image(systemName: "chevron.right").fillsFindRow() }
                .buttonStyle(.glassSegment)
                .keyboardShortcut("g", modifiers: .command)
                .help("Find the next match (⌘G)").accessibilityLabel("Find Next")
                .disabled(strings.findString.isEmpty)
            Button(action: session.dismissFind) { Label("Done", systemImage: "xmark") }
                .help("Close find bar (⎋)")
                .accessibilityLabel("Close Find Bar")
                .buttonStyle(.glassSegment)
        }
    }
}
