//
//  PanelTabSwitcher.swift
//  TypeNBash
//
//  A toolbar swatch of a sidebar's or inspector's tabs, one segment per tab.
//  Clicking a tab opens the panel on it; clicking the lit tab again hides the
//  panel. Built from toggles rather than a segmented picker, since a picker
//  doesn't report a click on the segment that's already selected.
//

import SwiftUI

struct PanelTabSwitcher<Tab: Hashable & Identifiable, TabLabel: View>: ToolbarContent {
    let panelName: String
    @Binding var isShown: Bool
    @Binding var selection: Tab
    let tabs: [Tab]
    @ViewBuilder let tabLabel: (Tab) -> TabLabel

    var body: some ToolbarContent {
        ToolbarItemGroup {
            ForEach(tabs) { tab in
                Toggle(isOn: Binding(
                    get: { isShown && selection == tab },
                    set: { shown in
                        if shown { selection = tab }
                        isShown = shown
                    }
                )) {
                    tabLabel(tab)
                }
            }
            .foregroundStyle(AppTheme.shared.foreground)
            .toggleStyle(.button)
            .labelsHidden()
            .accessibilityLabel(panelName)
        }
    }
}
