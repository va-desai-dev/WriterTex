//
//  OnboardingStep.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/10/26.
//

import SwiftUI


enum AppTip: Hashable, CaseIterable, Identifiable {
    case researchAndEditor(ResearchAndEditor)
    case analysisNotebook(AnalysisNoteBook)
    var id: String { rawValue }

    // Combines all cases from both document types for dismissAll()
    static var allCases: [AppTip] {
        ResearchAndEditor.allCases.map { .researchAndEditor($0) } +
        AnalysisNoteBook.allCases.map { .analysisNotebook($0) }
    }

    // Unique storage key for TipStore
    var rawValue: String {
        switch self {
        case .researchAndEditor(let tip): return "editor.\(tip.rawValue)"
        case .analysisNotebook(let tip):  return "notebook.\(tip.rawValue)"
        }
    }

    var sameScopeTips: [AppTip] {
        switch self {
        case .researchAndEditor:
            return ResearchAndEditor.allCases.map { .researchAndEditor($0) }
        case .analysisNotebook:
            return AnalysisNoteBook.allCases.map { .analysisNotebook($0) }
        }
    }

    enum AnalysisNoteBook: String, CaseIterable, Identifiable {
        var id: String { rawValue }

        case dataset
        case notebook
        case datainspector
        case sidebar
        case toolbarSwap
        case toolbarMissing
        case toolbarCompute
        case toolbarMeans
        case toolbarDescriptive
        case toolbarCorr
        case toolbarActions

        var prerequisite: AnalysisNoteBook? {
            switch self {
                case .toolbarActions:
                    return .toolbarCorr
                case .toolbarCorr:
                    return .toolbarMeans
                case .toolbarMeans:
                    return .toolbarDescriptive
                case .toolbarDescriptive:
                    return .toolbarCompute
                case .toolbarCompute:
                    return .toolbarMissing
                case .toolbarMissing:
                    return .toolbarSwap
                case .toolbarSwap:
                    return .notebook
                default: return nil
            }
        }

        var title: LocalizedStringResource {
            switch self {
                case .dataset: return "Dataset View"
                case .notebook: return "Notebook View"
                case .datainspector: return "Data Outline"
                case .sidebar: return "All Datasets"
                case .toolbarSwap: return "Swap Views"
                case .toolbarMissing: return "Missing Codes"
                case .toolbarCompute: return "Transform Data"
                case .toolbarDescriptive: return "Descriptives"
                case .toolbarMeans: return "Categorical Tests"
                case .toolbarCorr: return "Correlate"
                case .toolbarActions: return "Export & More"
            }
        }
        var message: LocalizedStringResource {
            switch self {
                case .dataset: return "Edit values in each column for your dataset. Click on column headers to sort or filter your dataset."
                case .notebook: return "This is where you can view all outputs for various statistical analysis you run. Each analysis outputs as one block you can copy as formatted text!"
                case .datainspector: return "Manage all the variables in an active dataset here. Add a new column or delete entire columns from one place."
                case .sidebar: return "Manage multiple stored datasets in a single notebook package here. Duplicate an existing dataset by right-clicking on it."
                case .toolbarSwap: return "Switch between the Notebook and Dataset pane with the toggle above"
                case .toolbarMissing: return "Input what values should be considered missing data. Default is NA and blank cells."
                case .toolbarCompute: return "Recode existing categorical variables or transform numerical variables into either a new variable or existing variables."
                case .toolbarDescriptive: return "🖢 click this icon to calculate descriptive statistics such as means, kurtosis, skewness, and frequencies."
                case .toolbarMeans: return "🖢 click this icon to compare means using ANOVAs, t-tests and categorical Chi-Squares."
                case .toolbarCorr: return "🖢 click this icon to correlate, run regression models, and visually create path-models."
                case .toolbarActions: return "Copy transformed data as CSVs, or export all notebook steps as markdown, a WriterTex manuscript file, or a fully executable R script file."
            }
        }
        var systemImage: String {
            switch self {
                case .dataset: return "tablecells"
                case .datainspector: return "rectangle.grid"
                case .notebook: return "function"
                case .sidebar: return "cylinder.split.1x2"
                case .toolbarSwap: return "graph.2d"
                case .toolbarMissing: return "questionmark.circle.dashed"
                case .toolbarCompute: return "function"
                case .toolbarMeans: return "chart.pie"
                case .toolbarDescriptive: return "chart.bar.xaxis"
                case .toolbarCorr: return "chart.dots.scatter"
                case .toolbarActions: return "square.and.arrow.up"
            }
        }
    }

    enum ResearchAndEditor: String, CaseIterable, Identifiable {
        var id: String { rawValue }

        case manuscriptOutline
        case bibliographyManager
        case reviewComments
        case export
        case crossref
        case crossrefFilter
        case editor1
        case editor2
        case editor3
        case editorToolbarStyles
        case editorToolbarSymbols
        case editorToolbarReview
        case editorToolbarInsert

        var prerequisite: ResearchAndEditor? {
            switch self {
            case .crossrefFilter:
                return .crossref // Waits until .crossref is dismissed
                case .editor2:
                    return .editor1
                case .editor3:
                    return .editor2
                case .editorToolbarSymbols:
                    return .editorToolbarStyles
                case .editorToolbarReview:
                    return .editorToolbarSymbols
                case .editorToolbarInsert:
                    return .editorToolbarReview
                case .export:
                    return .editorToolbarInsert
            default:
                return nil
            }
        }
        var title: LocalizedStringResource {
            switch self {
            case .manuscriptOutline:   return "Interactive Outline"
            case .bibliographyManager: return "Your Library"
            case .reviewComments:       return "Comments & Review"
            case .export:      return "Save or Export"
                case .crossref: return "CrossRef Search"
                case .crossrefFilter: return "Filter Results"
                case .editor1: return "Paragraph Styles"
                case .editor2: return "Font Decorations"
                case .editor3: return "Page Colors"
                case .editorToolbarStyles: return "Quick Edit Styles"
                case .editorToolbarSymbols: return "Symbols"
                case .editorToolbarReview: return "Track Changes"
                case .editorToolbarInsert: return "Insert Content"
            }
        }
        var message: LocalizedStringResource {
            switch self {
            case .manuscriptOutline:
                return "Navigate to any section in your manuscript with an interactive sidebar outline."
            case .bibliographyManager:
                return "Access your connected BibTeX file or Research Library for the specific manuscript with ease. Start by importing your BibTeX library from another reference manager, or make a blank one for WriterTex instead!"
                case .reviewComments:
                return "Close, open, reply, and list all comments in your document with the Review sidebar."
                case .export:
                return "When you are done authoring a draft or manuscript, simply save a manuscript file as .wrtx or export it as a fully compiled .docx or .pdf file."
                case .crossref: return "Search and cross-reference DOIs, URLs, and names of various scholarly sources to get references without even leaving the app."
                case .crossrefFilter: return "Use the options menu above to filter by year, range of years, and keywords."
                case .editor1: return "The editor pane lets you modify styles of your paragraphs, headings, indents, and fonts."
                case .editor2: return "Use inline font decorations like emphasis, bold, underlines, or highlighting. You can also select individual words and characters to change their font color."
                case .editor3: return "The page color override applies to the whole document."
                case .editorToolbarStyles: return "Edit inline text styles, baseline superscript and subscripts, and paragraph alignment. Switch between different heading levels and paragraph styles too!"
                case .editorToolbarSymbols: return "Insert useful math and scientific notations by clicking 􀆪 on the toolbar."
                case .editorToolbarReview: return "Switch between edit and review mode for track changes by clicking on the 􂛥 icon. Click on the 􁌶 icon to access document wide options for accepting or rejecting changes."
                case .editorToolbarInsert: return "Insert tables, figures, and equations. Select the Insert Path Figure option to show the canvas sheet where you can draw your own simple path diagram."
            }
        }
        var systemImage: String {
            switch self {
            case .manuscriptOutline:   return "list.bullet"
            case .bibliographyManager: return "books.vertical"
                case .reviewComments:       return "bubble.left.and.text.bubble.right.fill.rtl"
                case .export:      return "square.and.arrow.up"
                case .crossref: return "globe"
                case .crossrefFilter: return "line.3.horizontal.decrease.circle"
                case .editor1: return "textformat"
                case .editor2: return "swatchpalette.fill"
                case .editor3: return "paintpalette.fill"
                case .editorToolbarStyles: return "text.cursor"
                case .editorToolbarSymbols: return "x.squareroot"
                case .editorToolbarReview: return "questionmark.bubble"
                case .editorToolbarInsert: return "plus"
            }
        }
    }
}

extension AppTip {
    var prerequisite: AppTip? {
        switch self {
        case .researchAndEditor(let tip):
            if let prereq = tip.prerequisite {
                return .researchAndEditor(prereq)
            }
            return nil
        case .analysisNotebook(let tip):
            if let prereq = tip.prerequisite {
                return .analysisNotebook(prereq)
            }
            return nil
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .researchAndEditor(let tip): return tip.title
        case .analysisNotebook(let tip):  return tip.title
        }
    }

    var message: LocalizedStringResource {
        switch self {
        case .researchAndEditor(let tip): return tip.message
        case .analysisNotebook(let tip):  return tip.message
        }
    }

    var systemImage: String {
        switch self {
        case .researchAndEditor(let tip): return tip.systemImage
        case .analysisNotebook(let tip):  return tip.systemImage
        }
    }
}




/// Tracks which inline tips the user has dismissed, persisted across launches.
@Observable
final class TipStore {
    static let shared = TipStore()

    private static let defaultsKey = "dismissedAppTips"

    private(set) var dismissedIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(dismissedIDs), forKey: Self.defaultsKey)
        }
    }

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []
        self.dismissedIDs = Set(saved)
    }

    /// A tip shows once it hasn't been dismissed and its prerequisite (if any) has been.
    func shouldShow(_ tip: AppTip) -> Bool {
        guard !isDismissed(tip) else { return false }
        if let prerequisite = tip.prerequisite {
            return isDismissed(prerequisite)
        }
        return true
    }

    func isDismissed(_ tip: AppTip) -> Bool {
        dismissedIDs.contains(tip.rawValue)
    }

    func dismiss(_ tip: AppTip) {
        _ = withAnimation(.easeInOut(duration: 0.2)) {
            dismissedIDs.insert(tip.rawValue)
        }
    }

    func dismissAll(for tip: AppTip) {
        withAnimation(.easeInOut(duration: 0.2)) {
            dismissedIDs.formUnion(tip.sameScopeTips.map(\.rawValue))
        }
    }

    func resetAll() {
        dismissedIDs.removeAll()
    }
}

struct InlineTipBanner: View {
    let tip: AppTip
    private var store = TipStore.shared

    var body: some View {
        if store.shouldShow(tip) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tip.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .safeAreaInset(edge: .top) {
                HStack(alignment: .top, spacing: 10) {
                    HStack(alignment: .center) {
                        Image(systemName: tip.systemImage)
                            .font(.title3)
                            .foregroundStyle(.tint)
                        Text(tip.title)
                            .font(.subheadline.bold())
                    }
                    Spacer(minLength: 4)
                    HStack(alignment: .center) {
                        Button {
                            store.dismissAll(for: tip)
                        } label: {
                            Text("Skip All")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        Button {
                            store.dismiss(tip)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            )
            .macOSSwipeToDismiss { store.dismiss(tip) }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

