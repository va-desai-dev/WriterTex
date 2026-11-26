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

struct PanelTabSwitcher<Tab: Hashable & Identifiable, TabLabel: View>: View {
    let panelName: String
    @Binding var isShown: Bool
    @Binding var selection: Tab
    let tabs: [Tab]
    @ViewBuilder let tabLabel: (Tab) -> TabLabel

    var body: some View {
        if #available(macOS 27.0, *) {
            Picker(panelName, selection: pickerSelection) {
                ForEach(tabs) { tab in
                    tabLabel(tab)
                        .tag(Optional(tab))
                }
            }
            .labelsHidden()
            .pickerStyle(.tabs)
            .accessibilityLabel(panelName)
        } else {
            Picker(panelName, selection: pickerSelection) {
                ForEach(tabs) { tab in
                    tabLabel(tab)
                        .tag(Optional(tab))
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityLabel(panelName)
        }
    }

    private var pickerSelection: Binding<Tab?> {
        Binding {
            isShown ? selection : nil
        } set: { newValue in
            if let newValue {
                if isShown && newValue == selection {
                    // Clicking the already-active tab hides the inspector
                    isShown = false
                } else {
                    selection = newValue
                    isShown = true
                }
            } else {
                isShown = false
            }
        }
    }
}

