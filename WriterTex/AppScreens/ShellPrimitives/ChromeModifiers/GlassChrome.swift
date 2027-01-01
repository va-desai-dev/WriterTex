//
//  GlassChrome.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 1/1/27.
//

import SwiftUI


// MARK: - Text editing

struct GlassButtonLabelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 26, height: 26)
            .glassOrMaterial(in: Circle())
    }
}

struct GlassTitleLabelStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(height: 26)
            .glassOrMaterial(in: Capsule())
    }
}

struct GlassTitleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.95 : 1.0)
            .labelStyle(.titleOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

struct GlassAlternativeTitleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .opacity(configuration.isPressed ? 0.95 : 1.0)
            .labelStyle(.titleOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

struct GlassFullLabelButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassTitleLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .labelStyle(.titleAndIcon)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

struct GlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pickerStyle(.menu)
            .modifier(GlassButtonLabelStyle())
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
    }
}

extension ButtonStyle where Self == GlassFullLabelButtonStyle {
    static var glassFullButton: GlassFullLabelButtonStyle { GlassFullLabelButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassButton: GlassButtonStyle { GlassButtonStyle() }
}

extension ButtonStyle where Self == GlassTitleButtonStyle {
    static var glassTitleButton: GlassTitleButtonStyle { GlassTitleButtonStyle() }
}

extension ButtonStyle where Self == GlassAlternativeTitleButtonStyle {
    static var glassAltTitleButton: GlassAlternativeTitleButtonStyle { GlassAlternativeTitleButtonStyle() }
}


struct GlassControlGroupButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Color.foreground : Color.secondary)
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 26, height: 26)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
    }
}

extension ButtonStyle where Self == GlassControlGroupButtonStyle {
    static var glassSegment: GlassControlGroupButtonStyle { GlassControlGroupButtonStyle() }
}

/// Icon controls fused into one Liquid Glass capsule with hairlines between
/// them, the way Pages and Notes group their editing controls. One glass
/// shape for the whole strip: per-item unions re-materialize every time a
/// control comes or goes, which is what made the bar assemble a piece at a time.
struct DynamicLiquidGlassStrip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Group(subviews: content) { subviews in
            HStack(spacing: 0) {
                ForEach(subviews) { subview in
                    subview
                    if subview.id != subviews.last?.id {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor).opacity(0.4))
                            .frame(width: 0.5, height: 14)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 26)
        .glassOrMaterial(in: Capsule())
        // The set of controls follows the open document; when it changes the
        // capsule should snap to its new width, not tween through each step.
        .transaction { $0.animation = nil }
    }
}

/// A full-width option row in a glass capsule that fills with the accent color when on.
/// A `Toggle(sources:)` that is only partly on shows a faded fill; clicking it turns every source on.
struct SelectionCapsuleToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer()
            }
            .padding(.horizontal)
            .contentShape(.capsule)
        }
        .buttonStyle(.glassTitleButton)
        .background(fill(for: configuration), in: .capsule)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }

    private func fill(for configuration: Configuration) -> Color {
        if configuration.isMixed { return Color.accentColor.opacity(0.4) }
        return configuration.isOn ? Color.accentColor : Color.clear
    }
}

extension ToggleStyle where Self == SelectionCapsuleToggleStyle {
    static var selectionCapsule: SelectionCapsuleToggleStyle { SelectionCapsuleToggleStyle() }
}

extension Binding where Value: Equatable {
    /// A radio-style toggle binding: on while this binding holds `value`; turning it on selects `value`.
    /// Turning it off does nothing, so one option always stays selected.
    func selects(_ value: Value) -> Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue == value },
            set: { if $0 { wrappedValue = value } }
        )
    }
}
