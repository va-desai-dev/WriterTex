//
//  ThemeSettings.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 10/27/26.
//

import AppKit
import SwiftUI

/// The Theme pane of the Settings window: the appearance mode and the
/// interface theme. Themes come only from `Assets.xcassets/themes`; see
/// `ThemePreset`. The editor's page isn't themed.
struct EditorThemeControls: View {
    @AppStorage(.paperMode) private var paperMode: PaperMode

    private var togglePaper: Binding<Bool> {
        Binding(
            get: {
                paperMode == .dark
            },
            set: { isDark in
                paperMode = isDark ? .dark : .light
            }
        )
    }

    var body: some View {
        Form {
            AuthorSettingsField()
            Section("Appearance") {
                VisualAppearancePicker()
                Toggle("Dark Page Background", isOn: togglePaper)
                ThemePresetMenu()
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

/// A theme's name beside a swatch of its colors in the current mode.
private struct ThemePresetMenu: View {
    @AppStorage(.themePreset) private var presetCode: String?

    private func selection(_ preset: ThemePreset) -> Binding<Bool> {
        Binding(
            get: { presetCode == preset.rawValue },
            set: { isOn in
                if isOn {
                    presetCode = preset.rawValue
                }
            }
        )
    }

    var body: some View {
        LabeledContent("App Theme") {
            Menu {
                ForEach(ThemePreset.allCases) { preset in
                    Toggle(isOn: selection(preset)) {
                        Label {
                            Text(verbatim: preset.title)
                        } icon: {
                            makeImage(preset: preset)
                        }
                    }
                    .labelStyle(.titleAndIcon)
                }
            } label: {
                HStack(spacing: 12) {
                    themePresetLabel(preset: ThemePreset(storedCode: presetCode))
                    Image(systemName: "chevron.up.chevron.down")
                        .fontWeight(.semibold)
                        .font(.system(size: 10))
                }
            }
            .tint(.primary)
            .menuIndicator(.hidden)
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .labelStyle(.titleAndIcon)
        }
    }

    @MainActor
    private func makeImage(preset: ThemePreset) -> Image {
        let swatch = HStack(spacing: 0) {
            ForEach(ThemeRole.allCases, id: \.self) { role in
                Rectangle()
                    .fill(Color(nsColor: preset.color(role)))
            }
        }
        .frame(width: 100, height: 18)
        .clipShape(.rect(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(.separator)
        )

        let renderer = ImageRenderer(content: swatch)
        renderer.scale = 2.0 // Crisp Retina rendering

        if let nsImage = renderer.nsImage {
            return Image(nsImage: nsImage)
        }
        return Image(systemName: "swatchpalette")
    }

    @ViewBuilder
    private func themePresetLabel(preset: ThemePreset) -> some View {
        Label {
            Text(verbatim: preset.title)
                .padding(.leading, 6)
                .foregroundStyle(AppTheme.shared.foreground)
        } icon: {
            makeImage(preset: preset)
            .accessibilityHidden(true)
        }
    }
}
