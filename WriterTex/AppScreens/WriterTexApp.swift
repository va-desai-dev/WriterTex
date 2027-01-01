//
//  WriterTexApp.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 9/12/26.
//

import SwiftUI
import Combine
import ObjectiveC

enum ActiveWorkspaceType: CaseIterable, Identifiable, Hashable, Sendable {
    var id: Int { self.hashValue }

    case welcome
    case manuscript
    case notebook
    case settings
    case biblibrary
    var importableTypes: [Self] {
        let i: [ActiveWorkspaceType] = [.biblibrary, .notebook]
        return i
    }
    var editableTypes: [Self] {
        let e: [ActiveWorkspaceType] = [.biblibrary, .manuscript, .notebook]
        return e
    }
    func areWorkspaces(for workspace: Self) -> Bool {
        if editableTypes.contains(workspace) { return true }
        return false
    }
    func canImport(for workspace: Self) -> Bool {
        if importableTypes.contains(workspace) { return true }
        return false
    }
}

struct WorkspaceTypeKey: FocusedValueKey {
    typealias Value = ActiveWorkspaceType
}

extension FocusedValues {
    var workspaceType: ActiveWorkspaceType? {
        get { self[WorkspaceTypeKey.self] }
        set { self[WorkspaceTypeKey.self] = newValue }
    }
}

final class WorkspaceSessionManager: ObservableObject {
    @Published var activeLibrary: BibLibrary?
}



// 1. This reads your Xcode Organizer version automatically
public struct AppVersion {
    public static var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as! String
    }

    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    }
}

@main
struct WriterTexApp: App {
    @NSApplicationDelegateAdaptor(WriterTexAppDelegate.self) private var appDelegate
    @State private var citeTex = CiteTexTargets.shared
    @Environment(\.openWindow) private var openWindow
    @StateObject private var sessionManager = WorkspaceSessionManager()



    static let welcomeID = "welcome"

    init() {
        GlobalSerifAppearance.install()
        AppDefaults.register()
        // Starts following the main window before the first one opens.
        _ = MainWindowCommands.shared
        _ = BibLibraryStore.shared
    }

    var body: some Scene {
        Window("Welcome to WriterTex", id: Self.welcomeID) {
            EntryView()
                .tint(Color.accentColor)
                .focusedSceneValue(\.workspaceType, .welcome)
                .fontDesign(.serif)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) { NewDocumentCommands() }
            TextEditingCommands()
            // Always installed and only disabled, never removed, so their shortcuts
            // stay registered. They act on the main window's `MainWindowCommands`
            // context. Reading focus here instead would re-evaluate every scene
            // whenever the key window changes, rebuilding windows mid-open.
            ManuscriptCommands()
            NotebookCommands()
            ResearchLibraryCommands()
            ImportExportCommandGroup()
            // View ▸ Show/Hide Sidebar (⌃⌘S) and Inspector (⌃⌘I), handled
            // natively by NavigationSplitView and `.inspector`.
            SidebarCommands()
            SidebarTabCommands()
            InspectorTabCommands()
            InspectorCommands()
            PaperModeCommands()
            ToolbarCommands()
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    openWindow(id: "settings")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(after: .help) {
                Divider()
                Button("Reset All Tips") {
                    withAnimation {
                        TipStore.shared.resetAll()
                    }
                }
            }
        }
        DocumentGroup(newDocument: { ManuscriptFile() }) { file in
            ManuscriptWindow(file: file.document, fileURL: file.fileURL)
                .environmentObject(sessionManager) // <-- Add this modifier here
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .manuscript)
                .fontDesign(.serif)
        }
        .defaultSize(width: 1100, height: 720)
        DocumentGroup(newDocument: { NotebookFile() }) { file in
            NotebookWindow(file: file.document, fileURL: file.fileURL)
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .notebook)
                .fontDesign(.serif)
            
        }
        .defaultSize(width: 1100, height: 720)
        WindowGroup("Research Library", id: "research-library") {
            ResearchLibraryWindow()
                .tint(Color.accentColor)
                .frame(minHeight: 420)
                .focusedSceneValue(\.workspaceType, .biblibrary)
                .fontDesign(.serif)
        }
        .defaultSize(width: 1100, height: 720)
        MenuBarExtra("CiteTex", systemImage: "safari", isInserted: .constant(!citeTex.targets.isEmpty)) {
            CiteTexMenu(targets: citeTex)
                .fontDesign(.serif)
        }
        Window("WriterTex Settings", id: "settings") {
            IDESettingsView()
                .background(AppTheme.shared.card)
                .tint(Color.accentColor)
                .focusedSceneValue(\.workspaceType, .settings)
                .fontDesign(.serif)
        }
        .persistentSystemOverlays(.automatic)
        .restorationBehavior(.disabled)
        .windowResizability(.contentSize)

        // Standard titlebar on purpose: `.hiddenTitleBar` makes the content view
        // full-size, which slides the panes' NSScrollViews under the titlebar and
        // AppKit then draws its hard scroll-edge pocket over them — something
        // `.scrollEdgeEffectHidden`/`.soft` can't reach.
    }
}
public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

import SwiftUI
import AppKit

@Observable
final class ActiveDocumentRegistry {
    static let shared = ActiveDocumentRegistry()

    // Tracks the currently active document window (never drops on toolbar/table focus)
    private(set) var mainWindowID: ObjectIdentifier?

    // Weakly maps each NSWindow to that window's document state
    private var entries: [ObjectIdentifier: WeakEntry] = [:]

    struct Entry {
        var workspace: ActiveWorkspaceType
        var bibLibrary: BibLibrary?
        var importCSV: (() -> Void)?
        var exportAction: (() -> Void)?
    }

    private final class WeakEntry {
        weak var window: NSWindow?
        var entry: Entry
        init(window: NSWindow, entry: Entry) {
            self.window = window
            self.entry = entry
        }
    }

    var current: Entry? {
        guard let id = mainWindowID else { return nil }
        return entries[id]?.entry
    }

    init() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeMainNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            self?.mainWindowID = ObjectIdentifier(window)
            self?.pruneClosedWindows()
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            let id = ObjectIdentifier(window)
            self?.entries.removeValue(forKey: id)
            if self?.mainWindowID == id {
                self?.mainWindowID = NSApp.mainWindow.map(ObjectIdentifier.init)
            }
        }
    }

    func register(window: NSWindow, entry: Entry) {
        let id = ObjectIdentifier(window)
        entries[id] = WeakEntry(window: window, entry: entry)
        if NSApp.mainWindow === window || mainWindowID == nil {
            mainWindowID = id
        }
    }

    private func pruneClosedWindows() {
        entries = entries.filter { $0.value.window != nil }
    }
}
