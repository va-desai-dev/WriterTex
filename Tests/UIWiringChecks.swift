import AppKit
import SwiftUI
@testable import WriterTex

@main struct UIWiringChecks {
    final class FixtureWindow: NSWindow { override var isKeyWindow: Bool { true } }
    enum Tab: String, CaseIterable, Identifiable { case first = "First", second = "Second"; var id: Self { self } }
    @MainActor @Observable final class State {
        var shown = true
        var tab = Tab.first
        var query = "text"
        var ignoresCase = true
        var labelAppeared = false
        var trailingAppeared = false
    }
    struct Fixture: View {
        @Bindable var state: State
        var body: some View {
            VStack {
                PanelTabSwitcher(panelName: "Inspector", isShown: $state.shown, selection: $state.tab, tabs: Tab.allCases) {
                    let tab = $0
                    Label(tab.rawValue, systemImage: tab == .first ? "1.circle" : "2.circle")
                        .frame(width: 70, height: 28)
                }
                FindField(text: $state.query, placeholder: "Find", identifier: "audit.find", onSubmit: {}, onDismiss: {}) {
                    Text("Find Label").onAppear { state.labelAppeared = true }
                } trailing: {
                    MatchCaseToggle(ignoresCase: $state.ignoresCase)
                    Button("Trailing Options") { }.onAppear { state.trailingAppeared = true }
                }
            }.padding().frame(width: 700, height: 250)
        }
    }
    @MainActor static func main() {
        setbuf(stdout, nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        AppDefaults.register()
        Task { @MainActor in
            await run()
            exit(0)
        }
        NSApp.run()
    }
    @MainActor static func settle() async { try? await Task.sleep(for: .milliseconds(150)) }
    @MainActor static func run() async {
        let state = State()
        let window = FixtureWindow(contentRect: NSRect(x: 40, y: 40, width: 700, height: 250), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Fixture(state: state))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        await settle()
        precondition(state.labelAppeared && state.trailingAppeared, "Find field renders supplied label and controls")
        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        let control = descendants(host).compactMap { $0 as? NSSegmentedControl }.first!
        func click(_ tab: Tab) {
            let index = tab == .first ? 0 : 1
            let on = !(state.shown && state.tab == tab)
            control.selectedSegment = index
            control.setSelected(on, forSegment: index)
            precondition(control.sendAction(control.action, to: control.target))
        }
        click(.second)
        await settle()
        precondition(state.shown && state.tab == .second, "Choosing another tab keeps the panel open")
        click(.second)
        await settle()
        precondition(!state.shown, "Clicking the active tab hides the panel")
        click(.first)
        await settle()
        precondition(state.shown && state.tab == .first, "Clicking a hidden tab opens it")
        window.close()
        print("PASS: rendered Find controls and native panel tab actions")
    }
}
