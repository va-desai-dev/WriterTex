import AppKit
import SwiftUI

// Find & Replace items shared by every pane. Each pane arranges them into its own
// rows inside `FindBarContent`; nothing here knows which pane it sits in.

/// One bordered input row: icon and label, the native find input, an optional
/// status message, a clear button, then whatever trailing items the caller adds.
struct FindField<Label: View, Trailing: View>: View {
    @Binding var text: String
    let isCompact: Bool
    let placeholder: String
    let identifier: String
    let message: String?
    let focusRequest: Int
    let onSubmit: () -> Void
    let onDismiss: () -> Void
    let label: Label?
    let trailing: Trailing

    init(text: Binding<String>, isCompact: Bool = false, placeholder: String, identifier: String,
         message: String? = nil, focusRequest: Int = 0,
         onSubmit: @escaping () -> Void, onDismiss: @escaping () -> Void,
         @ViewBuilder label: () -> Label?, @ViewBuilder trailing: () -> Trailing) {
        _text = text
        self.isCompact = isCompact
        self.placeholder = placeholder
        self.identifier = identifier
        self.message = message
        self.focusRequest = focusRequest
        self.onSubmit = onSubmit
        self.onDismiss = onDismiss
        self.label = label()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center) {
            if let label { label }
            FindInput(text: $text, placeholder: placeholder, focusRequest: focusRequest,
                      identifier: identifier, onSubmit: onSubmit, onDismiss: onDismiss)
            if let message {
                Text(message).monospacedDigit().foregroundStyle(.tertiary).fixedSize()
            }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
                .accessibilityLabel("Clear Text")
            }
            trailing
        }
        .padding(.horizontal, 4)
        .frame(height: FindBarContent.rowHeight)
        .glassOrMaterial(in: .capsule)
        // Dividers sit directly in this row so they run the field's full height.
        // Callers separate their own trailing items with `Divider()` the same way.
    }
}

struct ToolbarSearchField: ToolbarContent {
    @Binding var text: String
    let prompt: LocalizedStringKey
    let width: CGFloat

    var body: some ToolbarContent {
        ToolbarItem {
            HStack(alignment: .center, spacing: 2) {
                Image(systemName: "magnifyingglass")
                    .padding(.leading, 6)
                TextField(prompt, text: $text, prompt: Text(prompt))
                    .focusEffectDisabled()
            }
            .frame(width: width)
        }
    }
}

extension FindField where Trailing == EmptyView {
    init(text: Binding<String>, placeholder: String, identifier: String,
         message: String? = nil, focusRequest: Int = 0,
         onSubmit: @escaping () -> Void, onDismiss: @escaping () -> Void,
         @ViewBuilder label: () -> Label) {
        self.init(text: text, placeholder: placeholder, identifier: identifier,
                  message: message, focusRequest: focusRequest, onSubmit: onSubmit, onDismiss: onDismiss,
                  label: label) { EmptyView() }
    }
}
