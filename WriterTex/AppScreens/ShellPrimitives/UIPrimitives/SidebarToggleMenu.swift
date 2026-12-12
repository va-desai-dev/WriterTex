//
//  SidebarToggleMenu.swift
//  WriterTex
//
//  The window's sidebar toggle, standing in for NavigationSplitView's own.
//  With one tab it's the plain toggle button; with several it's a split
//  button — clicking toggles the sidebar, the chevron drops down the tabs —
//  the way Safari's sidebar button drops down its tab groups.
//

import SwiftUI

struct SidebarToggleMenu<Tab: Hashable & Identifiable, TabLabel: View>: View {
    @Binding var isShown: Bool
    @Binding var selection: Tab
    let tabs: [Tab]
    @ViewBuilder let tabLabel: (Tab) -> TabLabel

    var body: some View {
        if tabs.count > 1 {
            Menu {
                ForEach(tabs) { tab in
                    Button {
                        selection = tab
                        isShown = true
                    } label: {
                        tabLabel(tab)
                            .tag(tab)
                    }
                    .labelStyle(.titleAndIcon)
                }
                Divider()
                Button(isShown ? String(localized: "Hide sidebar") : String(localized: "Show sidebar")) { isShown.toggle() }
            } label: {
                toggleLabel
            } primaryAction: {
                isShown.toggle()
            }
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .help(isShown ? String(localized: "Hide sidebar") : String(localized: "Show sidebar"))
        } else {
            Button {
                isShown.toggle()
            } label: {
                toggleLabel
            }
            .help(isShown ? String(localized: "Hide sidebar") : String(localized: "Show sidebar"))
        }
    }

    private var toggleLabel: some View {
        Label {
            Text(isShown ? String(localized: "Hide sidebar") : String(localized: "Show sidebar"))
        } icon: {
            Image(systemName: "sidebar.leading")
                .foregroundStyle(AppTheme.shared.foreground)
        }
    }

    /// Picking a tab from the menu also brings the sidebar back.
    private var tabSelection: Binding<Tab> {
        Binding {
            selection
        } set: { tab in
            selection = tab
            isShown = true
        }
    }
}

/// The one "tab" of a sidebar that has none, for the plain toggle.
enum SingleSidebarTab: Hashable, Identifiable {
    case only
    var id: Self { self }
}

extension SidebarToggleMenu where Tab == SingleSidebarTab, TabLabel == EmptyView {
    /// The plain toggle button, for sidebars without tabs.
    init(isShown: Binding<Bool>) {
        self.init(isShown: isShown, selection: .constant(.only), tabs: [.only]) { _ in EmptyView() }
    }
}

// MARK: - View menu

/// A window's sidebar tabs, type-erased so the app's commands can list them
/// in the View menu without knowing each workspace's tab type.
struct SidebarTabsCommandContext {
    struct Item: Identifiable {
        let id: AnyHashable
        let title: String
    }

    let items: [Item]
    let selectedID: AnyHashable
    let select: (AnyHashable) -> Void

    init<Tab: Hashable & Identifiable>(tabs: [Tab], selection: Binding<Tab>, title: (Tab) -> String) {
        items = tabs.map { Item(id: AnyHashable($0), title: title($0)) }
        selectedID = AnyHashable(selection.wrappedValue)
        select = { id in
            if let tab = id.base as? Tab { selection.wrappedValue = tab }
        }
    }
}

extension FocusedValues {
    /// The key window's sidebar visibility, published by `CanvasView`.
    @Entry var sidebarIsShown: Binding<Bool>?
    /// The key window's sidebar tabs, published by workspaces that have several.
    @Entry var sidebarTabs: SidebarTabsCommandContext?
    /// The key window's inspector visibility, published by workspaces with inspector tabs.
    @Entry var inspectorIsShown: Binding<Bool>?
    /// The key window's inspector tabs, published by workspaces that have several.
    @Entry var inspectorTabs: SidebarTabsCommandContext?
}

/// View ▸ one item per sidebar tab, under the system's Show/Hide Sidebar
/// item, with ⌃⌘1, ⌃⌘2…. Choosing one opens the
/// sidebar on that tab.
struct SidebarTabCommands: Commands {
    @FocusedValue(\.sidebarTabs) private var tabs
    @FocusedValue(\.sidebarIsShown) private var isShown

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            if let tabs, tabs.items.count > 1 {
                Divider()
                ForEach(Array(tabs.items.prefix(9).enumerated()), id: \.element.id) {index, item in
                    let isThisItemOpen = (isShown?.wrappedValue ?? false) && tabs.selectedID == item.id
                    Toggle(isThisItemOpen
                        ? String(localized: "Hide \(item.title) Sidebar")
                        : String(localized: "Show \(item.title) Sidebar"),
                           isOn: Binding {
                        (isShown?.wrappedValue ?? false) && tabs.selectedID == item.id
                    } set: { shown in
                        tabs.select(item.id)
                        isShown?.wrappedValue = shown
                    })
                    .keyboardShortcut(
                        KeyEquivalent(Character(String(index + 1))),
                        modifiers: [.command, .control]
                    )
                }
                Divider()
            }
        }
    }
}

/// View ▸ one item per inspector tab, with ⌃⌥⌘1, ⌃⌥⌘2… so the
/// heading shortcuts remain available. Choosing one opens that inspector tab.
struct InspectorTabCommands: Commands {
    @FocusedValue(\.inspectorTabs) private var tabs
    @FocusedValue(\.inspectorIsShown) private var isShown
    @FocusedValue(\.sidebarTabs) private var sidebarTabs

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            if let tabs, tabs.items.count > 1 {
                // The sidebar tabs above already end with a divider; SwiftUI
                // doesn't merge adjacent ones, so two would stack up.
                if (sidebarTabs?.items.count ?? 0) <= 1 {
                    Divider()
                }
                ForEach(Array(tabs.items.prefix(9).enumerated()), id: \.element.id) { index, item in
                    let isThisItemOpen = (isShown?.wrappedValue ?? false) && tabs.selectedID == item.id
                    Toggle(isThisItemOpen
                        ? String(localized: "Hide \(item.title) Inspector")
                        : String(localized: "Show \(item.title) Inspector"),
                           isOn: Binding {
                        (isShown?.wrappedValue ?? false) && tabs.selectedID == item.id
                    } set: { shown in
                        tabs.select(item.id)
                        isShown?.wrappedValue = shown
                    })
                    .keyboardShortcut(
                        KeyEquivalent(Character(String(index + 1))),
                        modifiers: [.command, .option, .control]
                    )
                }
                Divider()
            }
        }
    }
}
