import SwiftUI

/// The same searchable library chooser serves manuscripts and workspace groups.
struct BibLibraryPicker: View {
    @ObservedObject var store: BibLibraryStore
    let onSelect: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: UUID?

    var body: some View {
        List(selection: $selection) {
            ForEach(store.items.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { item in
                VStack(alignment: .leading) {
                    Text(item.name)
                    Text("\(store.library(item.id)?.entries.count ?? 0) citations")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .tag(item.id)
            }
        }
        .scrollContentBackground(.hidden)
        .toolbarBackground(AppTheme.shared.paneBackground, for: .windowToolbar)
        .toolbarBackgroundVisibility(.hidden)
        .hardScrollEdge(for: .all)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(showsDivider: false) {
                if let message = store.errorMessage {
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Text(message)
                        .foregroundStyle(.red)
                        .font(.callout)
                } else {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .buttonStyle(.glassButton)
                    Spacer()
                    searchBar
                }
            }
        }
        .safeAreaBarOrInset(edge: .bottom, content: {
            PaneBar(edge: .bottom, showsDivider: false) {
                Button("Import .bib Files…", systemImage: "square.and.arrow.down") {
                    if let id = store.chooseBibliographies().last { selection = id }
                }
                .buttonStyle(.glassButton)
                Button("New Bibliography", systemImage: "plus") { selection = store.createBibliography() }
                    .buttonStyle(.glassButton)
                Spacer()
                Button("Use Bibliography", systemImage: "checkmark") {
                    if let selection { onSelect(selection); dismiss() }
                }
                .buttonStyle(.glassButton)
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        })
    }
    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .font(.body)
            TextField(
                "Search author, title, key",
                text: $search,
                axis: .horizontal
            )
            .fixedSize(horizontal: false, vertical: true)
            .textFieldStyle(.plain)
            .lineLimit(1)
            .focusEffectDisabled()
            Spacer()
            if !search.isEmpty {
                Button("clear", systemImage: "xmark.circle.fill", action: {
                    search.removeAll()
                })
                .labelStyle(.iconOnly)
                .foregroundStyle(Color.secondary)
                .buttonStyle(.plain)
                .font(.system(size: 10))
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 10)
        .glassOrMaterial()
        .safeAreaPadding(.vertical, 10)
        .safeAreaPadding(.horizontal, 10)
    }
}

struct BibLibraryChooser: ViewModifier {
    @ObservedObject var library: BibLibrary

    func body(content: Content) -> some View {
        content.sheet(isPresented: $library.showsLibraryPicker) {
            BibLibraryPicker(store: library.libraryStore, onSelect: library.selectManaged)
                .presentationSizing(.form)
                .presentationBackground(AppTheme.shared.paneBackground)
        }
    }
}
