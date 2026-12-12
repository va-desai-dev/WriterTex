import AppKit
import UniformTypeIdentifiers
import SwiftUI

enum ExportFormSteps: String, CaseIterable, Sendable, Identifiable {
    var id: String { self.rawValue }
    case style = "Formatting & Citations"
    case text = "Text Formatting"
    case para = "Paragraph & Typesetting"
    case page = "Document Export"

    /// The raw value is an identifier; this is what the pane bar shows.
    var title: LocalizedStringResource {
        switch self {
        case .style: "Formatting & Citations"
        case .text: "Text Formatting"
        case .para: "Paragraph & Typesetting"
        case .page: "Document Export"
        }
    }
}

/// Asks how the manuscript should look, then exports the open WriterTex document
/// as a PDF or Word file. The look lives only here, never in the editor.
struct ManuscriptExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: FileBrowserModel


    /// The project's .bib, whose records citations are formatted from.
    let bibliography: BibLibrary?
    /// The project's output folder; nil exports beside the document.
    let outputDirectory: (@MainActor @Sendable () async throws -> URL)?

    @State private var settings = ManuscriptExportSettings.saved
    @AppStorage("ManuscriptExportFormat") private var format = ManuscriptFormat.pdf
    @State private var isBusy = false
    @State private var error: String?
    @State private var exported: URL?
    /// Cited keys the .bib didn't have in the last export.
    @State private var missing: [String] = []
    @State private var showsStyles = false
    private let styles = CitationStyleLibrary.shared
    private let styleSelection = CitationStyleLibrary.Style?(nilLiteral: ())

    @State private var isFormatSec = false

    @State private var step: ExportFormSteps = .style

    private var isFirstStep: Bool {
        step == ExportFormSteps.allCases.first
    }

    private var isLastStep: Bool {
        step == ExportFormSteps.allCases.last
    }



    // Keep the callback's Sendable qualification at the initializer boundary.
    init(model: FileBrowserModel, bibliography: BibLibrary?,
         outputDirectory: (@MainActor @Sendable () async throws -> URL)?) {
        self.model = model
        self.bibliography = bibliography
        self.outputDirectory = outputDirectory
    }

    var linespacinglabel: String {
        if settings.style.lineSpacing == CGFloat(1) { return String(localized: "Single", comment: "Line spacing.") }
        if settings.style.lineSpacing == CGFloat(2) { return String(localized: "Double", comment: "Line spacing.") }
        else {
            return settings.style.lineSpacing.formatted()
        }
    }

    var body: some View {
        Form {
            switch step {
                case .style: StyleStep
                case .text: TextFormatStep
                case .para: TypeSettingStep
                case .page: PaginatedExportStep
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(showsDivider: false) {
                Text("Setup & Export Manuscript").font(.headline)
                Spacer()
                Button(role: .cancel) { dismiss() }label:{Label(exported == nil ? String(localized: "Cancel") : String(localized: "Done"), systemImage: "xmark")}
                    .buttonStyle(.glassButton)
            } accessory: {
                PaneBar(showsDivider: true) {
                    Text(step.title)
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
        }
        .hardScrollEdge(for: .bottom)
        .safeAreaBarOrInset(edge: .bottom) {
            PaneBar(edge: .bottom) {
                regressButton
                Spacer(minLength: 70)
                Button{ settings = ManuscriptExportSettings() }label:{HStack{Text("Defaults")}.padding(.horizontal)}
                    .buttonStyle(.glassTitleButton)
                advanceButton
                if isBusy { ProgressView().controlSize(.small) }
            }
        }
        .foregroundStyle(Color.foreground)
        .onAppear {
            // A removed style falls back to APA.
            if !styles.contains(settings.citationStyle) { settings.citationStyle = "apa" }
        }
        .presentationSizing(.page)
        .frame(minHeight: 720)
    }

    @ViewBuilder
    private var PaginatedExportStep: some View {
        Section {
            PageSizePicker(selection: $settings.pageSize)
        } header: {
            Text("Page Size")
                .font(.headline)
                .bold()
        }
        Section {
            HStack {
                Text("Export As")
                    .font(.headline)
                    .bold()
                Spacer(minLength: 70)
                FillingTabStrip(
                    accessibilityLabel: String(localized: "Exported file format"),
                    tabs: ManuscriptFormat.allCases,
                    selection: $format) {
                        $0.title
                    } content: {
                        .title($0.title)
                    }
            }
        }
        if let error {
            Section {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        if !missing.isEmpty {
            Section {
                Label(String(localized: "Not in the .bib: \(missing.joined(separator: ", "))"), systemImage: "questionmark.circle.fill")
                    .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
        }
        if let exported {
            Section {
                HStack {
                    Label(exported.lastPathComponent, systemImage: "checkmark.circle.fill")
                        .textSelection(.enabled)
                    Spacer()
                    if exported.isFileURL {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([exported]) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var TypeSettingStep: some View {
        Section {
            // List IDs are shared across sections, so these can't reuse the Levels rows' 0...6.
            ForEach((0...6).map { (id: "spacing-\($0)", level: $0) }, id: \.id) { row in
                SpacingRow(title: row.level == 0 ? "P" : "H\(row.level)", level: binding(for: row.level))
            }
            HStack(spacing: 4) {
                Text("First-Line Indent")
                Spacer(minLength: 0)
                PointsField(title: "First-Line Indent", value: $settings.style.firstLineIndent)
            }
            HStack(spacing: 4) {
                Text("Reference Hanging Indent")
                Spacer(minLength: 0)
                PointsField(title: "Reference Hanging Indent", value: $settings.style.referencesHanging)
            }
        } header: {
            Text("Spacing")
                .font(.headline)
                .bold()
        } footer: {
            Text("Points of space before and after each paragraph, on top of line spacing. Indents are in points too: 36 is half an inch. The hanging indent applies when the citation style hangs its references.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section {
            FurnitureRow(furniture: $settings.header)
        } header: {
            Text("Header")
                .font(.headline)
                .bold()
        }
        Section {
            FurnitureRow(furniture: $settings.footer)
        } header: {
            Text("Footer")
                .font(.headline)
                .bold()
        } footer: {
            Text("{page}, {pages} and {title} fill in on every page.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section {
            HStack {
                Text("Reference List Header:")
                TextField("Reference List", text: $settings.referencesTitle, prompt: Text("References"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .focusEffectDisabled()
            }
        }
    }

    @ViewBuilder
    private var regressButton: some View {
        if !isFirstStep {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    let all = ExportFormSteps.allCases
                    if let currentIndex = all.firstIndex(of: step) {
                        step = all[all.index(before: currentIndex)]
                    }
                }
            } label: {
                HStack(alignment: .center) {
                    Label("Back", systemImage: "chevron.backward")
                }
                .padding(.horizontal)
            }
            .buttonStyle(.glassTitleButton)
            .keyboardShortcut(.defaultAction)
            .disabled(isBusy)
        }
    }

    @ViewBuilder
    private var advanceButton: some View {
        Button {
            let all = ExportFormSteps.allCases
            if let currentIndex = all.firstIndex(of: step) {
                let nextIndex = all.index(after: currentIndex)
                if nextIndex < all.endIndex {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        step = all[nextIndex]
                    }
                } else {
                    export()
                }
            }
        } label: {
            HStack(alignment: .center) {
                if isLastStep {
                    Label("Export", systemImage: "square.and.arrow.up")
                } else {
                    Label("Next", systemImage: "chevron.forward")
                }
            }
            .padding(.horizontal)
        }
        .buttonStyle(.glassTitleButton)
        .keyboardShortcut(.defaultAction)
        .disabled(isBusy)
    }

    @ViewBuilder
    private var TextFormatStep: some View {
        Section {
            HStack {
                Text("Text Font")
                    .font(.system(size: 14))
                Spacer(minLength: 12)
                AppKitFontMenuButton(
                    selectedFamily: settings.style.fontFamily,
                    styleDefaultFamily: nil
                ) { newFamily in
                    if let newFamily {
                        settings.style.fontFamily = newFamily
                    }
                }
            }
            // Off in every manual, so choosing one sets the type it requires.
            HStack {
                Text("Keep Editor Fonts")
                    .font(.system(size: 14))
                Spacer()
                Toggle("Keep Editor Fonts", isOn: $settings.style.keepsEditorFonts)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .help("Text you set in a font while writing keeps it; the rest uses the font above.")
            HStack {
                Text("Code Font")
                    .font(.system(size: 14))
                Spacer(minLength: 12)
                AppKitFontMenuButton(
                    selectedFamily: settings.style.monoFontFamily,
                    styleDefaultFamily: nil,
                    monoOnly: true
                ) { newFamily in
                    if let newFamily {
                        settings.style.monoFontFamily = newFamily
                    }
                }
            }
            HStack {
                Text("Keep Editor Code Font")
                    .font(.system(size: 14))
                Spacer()
                Toggle("Keep Editor Code Font", isOn: $settings.style.keepsEditorMonoFonts)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .help("Text you set for your code styles while writing will be retained if toggled on.")
            HStack {
                Text("Keep Editor Paragraph Styles")
                    .font(.system(size: 14))
                Toggle("Keep Editor Paragraph Styles", isOn: $settings.style.keepsEditorParagraphStyles)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .help("Keep paragraph alignment chosen while writing. Applying a publication manual resets this override.")
            linespacingPicker
            ForEach(0...6, id: \.self) { level in
                LevelRow(title: level == 0 ? "P" : "H\(level)", level: binding(for: level))
            }
        } header: {
            Text("Text Formatting")
                .font(.headline)
                .bold()
        }
    }

    @ViewBuilder
    private var StyleStep: some View {
        Section {
            HStack {
                Text("Style Manual")
                    .font(.system(size: 14))
                Spacer()
                Menu {
                    ForEach(ManuscriptManual.allCases) { manual in
                        Button(manual.title) { apply(manual) }
                    }
                } label: {
                    HStack {
                        Text(ManuscriptManual.matching(settings)?.title ?? String(localized: "Custom", comment: "No publication manual matches the current settings."))
                            .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8))
                            .foregroundStyle(Color.secondary)
                    }
                    .padding(.horizontal)
                    .frame(width: 240, alignment: .leading)
                }
                .menuStyle(.button)
                .buttonStyle(.glassTitleButton)
                .disabled(isBusy)
            }
        } header: {
            Text("Publication Manual")
                .font(.headline)
                .bold()
        } footer: {
            Text("Sets type, heading levels, indents, page numbers and citation style to the manual’s rules; everything below can still be adjusted.")
                .font(.caption).foregroundStyle(.secondary)
        }
        CitationStyleBrowser(
            library: styles,
            selection: $settings.citationStyle,
            type: .inline, bib: bibliography,
            shownLimit: 200
        )
    }

    private func binding(for level: Int) -> Binding<ManuscriptStyle.Level> {
        Binding(get: { settings.style.level(level) }, set: {
            if level == 0 { settings.style.body = $0 } else { settings.style.headings[level - 1] = $0 }
        })
    }

    /// Takes on a manual's settings, first downloading its citation style if it
    /// isn't installed. Without the style, the layout still changes.
    private func apply(_ manual: ManuscriptManual) {
        error = nil
        guard !styles.contains(manual.citationStyle) else {
            settings = manual.settings
            return
        }
        isBusy = true
        Task {
            do {
                try await styles.download(.init(id: manual.citationStyle, isDependent: false,
                                                name: CitationStyleLibrary.displayName(manual.citationStyle)))
                settings = manual.settings
            } catch {
                var layout = manual.settings
                layout.citationStyle = settings.citationStyle
                settings = layout
                self.error = String(localized: "The \(manual.title) citation style couldn’t be downloaded: \(error.localizedDescription)")
            }
            isBusy = false
        }
    }

    private var linespacingPicker: some View {
        HStack(spacing: 4) {
            Text("Line Spacing")
                .font(.system(size: 14))
            Spacer()
            Menu {
                Button("Single") { settings.style.lineSpacing = CGFloat(1) }
                Button("1.15") { settings.style.lineSpacing = CGFloat(1.15) }
                Button("1.5") { settings.style.lineSpacing = CGFloat(1.5) }
                Button("Double") { settings.style.lineSpacing = CGFloat(2) }
            } label : {
                HStack {
                    Text(linespacinglabel)
                        .font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8))
                        .foregroundStyle(Color.secondary)
                }
                .padding(.horizontal)
                .frame(width: 200, alignment: .leading)
            }
            .menuStyle(.button)
            .buttonStyle(.glassTitleButton)
        }
    }

    private func export() {
        settings.save()
        error = nil
        exported = nil
        missing = []

        let panel = NSSavePanel()
        panel.allowedContentTypes = [
            format == .pdf ? .pdf : UTType(filenameExtension: "docx") ?? .data
        ]
        panel.nameFieldStringValue = model.selectedFile?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled WriterTex Manuscript")
        panel.canCreateDirectories = true

        Task {
            let response = await panel.begin()
            guard response == .OK, let destinationURL = panel.url else { return }

            isBusy = true
            defer { isBusy = false }

            do {
                var citations: ManuscriptCitationSource?
                if let bibliography, !bibliography.entries.isEmpty {
                    citations = ManuscriptCitationSource(
                        style: try styles.style(settings.citationStyle),
                        items: bibliography.entries.map(\.citation),
                        referencesTitle: settings.referencesTitle.isEmpty ? String(localized: "References") : settings.referencesTitle
                    )
                }
                let result = try await model.exportManuscript(settings, as: format, to: destinationURL, citations: citations)
                exported = result.url
                missing = result.missing
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

struct PageSizePicker: View {
    @Binding var selection: ManuscriptPageSize

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ManuscriptPageSize.allCases, id: \.self) { size in
                let isSelected = selection == size
                Button {
                    selection = size
                } label: {
                    VStack(spacing: 6) {
                        // Proportional paper preview
                        ZStack {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .aspectRatio(size.aspectRatio, contentMode: .fit)
                                .frame(height: 42)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 2)
                                        .strokeBorder(
                                            isSelected ? AppTheme.shared.accent : AppTheme.shared.secondary.opacity(0.35),
                                            lineWidth: isSelected ? 1.5 : 1
                                        )
                                )
                                .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
                        }
                        .frame(height: 46)

                        VStack(spacing: 1) {
                            Text(size.title)
                                .font(.caption.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(
                                    isSelected ? AppTheme.shared.foreground : AppTheme.shared.secondary
                                )
                            Text(size.dimensionsLabel)
                                .font(.system(size: 9))
                                .foregroundStyle(AppTheme.shared.secondary.mix(with: AppTheme.shared.card, by: 0.3))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(isSelected ? AppTheme.shared.accent.opacity(0.12) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(
                                isSelected ? AppTheme.shared.accent : AppTheme.shared.secondary.opacity(0.2),
                                lineWidth: 1
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }
}


extension ManuscriptPageSize {
    var dimensionsLabel: String {
        switch self {
        case .letter: return "8.5 × 11 in"
        case .legal: return "8.5 × 14 in"
        case .a4: return "210 × 297 mm"
        }
    }

    var aspectRatio: CGFloat {
        sizeInPoints.width / sizeInPoints.height
    }
}


private struct LevelRow: View {
    let title: String
    @Binding var level: ManuscriptStyle.Level

    private var size: Binding<Double> {
        Binding(get: { Double(level.size) }, set: {
            if $0.isFinite { level.size = CGFloat(min(max($0, 6), 72)) }
        })
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14))
            Spacer(minLength: 0)
            TextField("Size", value: size, format: .number)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .focusEffectDisabled()
                .frame(width: 48)
                .multilineTextAlignment(.trailing)
            Stepper("Size", value: size, in: 6...72).labelsHidden()
            DynamicLiquidGlassStrip {
                TraitToggle(isOn: $level.bold, symbol: "bold", help: "Bold")
                TraitToggle(isOn: $level.italic, symbol: "italic", help: "Italic")
                TraitToggle(isOn: $level.underline, symbol: "underline", help: "Underline")
                Menu {
                    Button("As Typed") { level.capitalization = .asTyped }
                    Button("UPPERCASE") { level.capitalization = .upper }
                    Button("lowercase") { level.capitalization = .lower }
                    Button("Title Case") { level.capitalization = .title }
                } label: {
                    Image(systemName: "textformat")
                }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .buttonStyle(.glassSegment)
                Menu {
                    Picker("Alignment", selection: $level.alignment) {
                        ForEach(ManuscriptStyle.TextAlignment.allCases, id: \.self) { alignment in
                            Label(alignment.title, systemImage: alignment.symbol).tag(alignment)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Image(systemName: level.alignment.symbol)
                }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .buttonStyle(.glassSegment)
                .help("Alignment")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SpacingRow: View {
    let title: String
    @Binding var level: ManuscriptStyle.Level

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Spacer(minLength: 0)
            PointsField(title: "Before", value: $level.spaceBefore)
            PointsField(title: "After", value: $level.spaceAfter)
        }
    }
}

private struct PointsField: View {
    let title: LocalizedStringKey
    @Binding var value: CGFloat

    private var points: Binding<Double> {
        Binding(get: { Double(value) }, set: {
            if $0.isFinite { value = CGFloat(min(max(0, $0), 72)) }
        })
    }

    var body: some View {
        HStack(spacing: 1) {
            TextField(title, value: points, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 48)
                .labelsHidden()
                .lineLimit(1)
                .focusEffectDisabled()
            Stepper(title, value: points, in: 0...72)
                .labelsHidden()
        }
    }
}

/// Shows its state the way the editor's formatting toggles do.
private struct TraitToggle: View {
    @Binding var isOn: Bool
    let symbol: String
    let help: LocalizedStringKey

    var body: some View {
        Toggle(isOn: $isOn) {
            Label(help, systemImage: symbol)
                .labelStyle(.iconOnly)
                .fontWeight(isOn ? .bold : .regular)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
        }
        .toggleStyle(.button)
        .buttonStyle(.glassSegment)
        .help(help)
    }
}

private struct FurnitureRow: View {
    @Binding var furniture: ManuscriptExportSettings.Furniture

    var body: some View {
        HStack {
            TextField("Left", text: $furniture.left, prompt: Text("Left"))
            TextField("Center", text: $furniture.center, prompt: Text("Center")).multilineTextAlignment(.center)
            TextField("Right", text: $furniture.right, prompt: Text("Right")).multilineTextAlignment(.trailing)
        }
        .textFieldStyle(.roundedBorder)
        .focusEffectDisabled()
        .labelsHidden()
    }
}
