//
//  SettingsView.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 9/25/26.
//

import SwiftUI

enum IDESettingsTab: String, CaseIterable, Identifiable {
    case themes = "Theme"

    var id: String { self.rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .themes: "Theme"
        }
    }

    var iconName: String {
        switch self {
        case .themes: return "paintpalette.fill"
        }
    }
}


/// The master settings window. Every pane works on the same user defaults and
/// stores the in-window menus and welcome window already use, so the two stay
/// in step.
struct IDESettingsView: View {
    @State private var selectedTab: IDESettingsTab = .themes
    @State private var showsSidebar = false

    var body: some View {
        NavigationSplitView {
            List(IDESettingsTab.allCases, id: \.self, selection: $selectedTab) { tab in
                Label(tab.title, systemImage: tab.iconName)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } detail: {
            Group {
                switch selectedTab {
                    case .themes:
                        EditorThemeControls()
                }
            }
            .navigationSplitViewColumnWidth(min: 350, ideal: 420, max: 800)
        }
        .frame(minHeight: 400, idealHeight: 450, maxHeight: 530)
        .foregroundStyle(Color.foreground)
        .tint(Color.accentColor)
    }
}
