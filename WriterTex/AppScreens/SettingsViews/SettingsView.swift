//
//  SettingsView.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 9/25/26.
//

import SwiftUI


/// The master settings window. Every pane works on the same user defaults and
/// stores the in-window menus and welcome window already use, so the two stay
/// in step.
struct IDESettingsView: View {

    var body: some View {
        EditorThemeControls()
            .frame(idealWidth: 600, maxWidth: 800, minHeight: 500, idealHeight: 550, maxHeight: 650)
            .foregroundStyle(Color.foreground)
            .tint(Color.accentColor)
    }
}
