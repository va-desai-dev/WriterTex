//
//  MainWindowCommands.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//

import SwiftUI
import AppKit

/// What one window offers the menu bar. Windows publish this with
/// `.menuCommands(_:)`; the Commands read the main window's through
/// `MainWindowCommands.shared` instead of focused values.
struct WindowCommandContext {
    var workspace: ActiveWorkspaceType
    var editor: EditorSession?
    var showsExport: Binding<Bool>?
    var notebook: NotebookModel?
    var notebookComposing: Binding<AnalysisOperationKind?>?
    var notebookMutating: Binding<DataMutation?>?
    var notebookImporting: Binding<Bool>?
    var notebookExporter: NotebookExporter?
    var researchLibrary: ResearchLibraryModel?
    /// Pushed in by the library: its model is an `ObservableObject`, which the
    /// menu bar can't observe, so the window republishes when its selection changes.
    var researchHasSelection = false

    /// Whether both act on the same objects. Bindings are left out: each points at
    /// its view's state for that view's lifetime, so a newer copy changes nothing.
    fileprivate func targetsSame(as other: WindowCommandContext) -> Bool {
        workspace == other.workspace
            && editor === other.editor
            && notebook === other.notebook
            && researchLibrary === other.researchLibrary
            && notebookExporter?.notebookURL == other.notebookExporter?.notebookURL
            && researchHasSelection == other.researchHasSelection
    }
}

/// The main window's command context, the way AppKit's responder chain picks a
/// target: from the window in front when the menu is used, not from SwiftUI's
/// focus. Main rather than key, so panels, sheets and the system's glass windows
/// in front of a document don't take its menus away.
@Observable final class MainWindowCommands {
    static let shared = MainWindowCommands()

    /// The main window's context; nil while no window that publishes one is main.
    private(set) var current: WindowCommandContext?
    @ObservationIgnored private weak var currentWindow: NSWindow?
    @ObservationIgnored private var contexts: [ObjectIdentifier: WindowCommandContext] = [:]

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { notification in
            MainActor.assumeIsolated {
                guard let window = notification.object as? NSWindow else { return }
                MainWindowCommands.shared.makeCurrent(window)
            }
        }
        // No resign-main observer: transient windows (Look Up, sheets, popovers)
        // take main for a moment, and clearing then restoring the context
        // rebuilt the menus mid-frame, which dismissed the Look Up popover.
        // A context stays until another window publishes one or its own goes away.
    }

    fileprivate func register(_ context: WindowCommandContext, for window: NSWindow) {
        contexts[ObjectIdentifier(window)] = context
        // A window's content can appear after the window became main, when no
        // notification is coming; so a main window takes effect right away.
        if window.isMainWindow || NSApp.mainWindow === window { setCurrent(context, window: window) }
    }

    fileprivate func unregister(_ window: NSWindow) {
        contexts[ObjectIdentifier(window)] = nil
        if window === currentWindow { setCurrent(nil, window: nil) }
    }

    /// Only windows that publish a context take over the menus.
    private func makeCurrent(_ window: NSWindow) {
        guard let context = contexts[ObjectIdentifier(window)] else { return }
        setCurrent(context, window: window)
    }

    /// Writes only on a real change: every write re-evaluates the Commands and
    /// rebuilds the menus, and windows republish on each of their updates.
    private func setCurrent(_ context: WindowCommandContext?, window: NSWindow?) {
        if window === currentWindow, let context, let current, context.targetsSame(as: current) { return }
        if window === currentWindow, context == nil, current == nil { return }
        currentWindow = window
        current = context
    }
}

extension View {
    /// Publishes what this window offers the menu bar while it's the main window.
    func menuCommands(_ context: WindowCommandContext) -> some View {
        background(MainWindowRegistrar(commandContext: context))
    }
}

/// Finds its window and keeps its context registered for that window.
private struct MainWindowRegistrar: NSViewRepresentable {
    let commandContext: WindowCommandContext

    func makeNSView(context: Context) -> RegistrarView { RegistrarView() }

    func updateNSView(_ view: RegistrarView, context: Context) {
        view.commandContext = commandContext
    }

    static func dismantleNSView(_ view: RegistrarView, coordinator: ()) {
        view.commandContext = nil
    }

    final class RegistrarView: NSView {
        var commandContext: WindowCommandContext? { didSet { publish() } }
        private weak var registeredWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            publish()
        }

        // Sits behind the content; clicks pass through to the window.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func publish() {
            if let old = registeredWindow, old !== window || commandContext == nil {
                MainWindowCommands.shared.unregister(old)
                registeredWindow = nil
            }
            guard let window, let commandContext else { return }
            registeredWindow = window
            MainWindowCommands.shared.register(commandContext, for: window)
        }
    }
}
