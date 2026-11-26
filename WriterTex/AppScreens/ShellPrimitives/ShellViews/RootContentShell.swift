//
//  CanvasView.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 10/24/26.
//

import SwiftUI
import AppKit

/// Shared window chrome. Feature state belongs to the selected workspace view.
struct CanvasView<Content: View, Sidebar: View, Inspector: View, ExportControl: View, InspectorMenu: View, SidebarMenu: View, EditorToolbar: CustomizableToolbarContent>: View {

    @Binding var showsInspector: Bool
    @ViewBuilder let content: Content
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let inspector: Inspector
    @ViewBuilder let editorToolbar: EditorToolbar
    /// The workspace's export button or menu, placed beside the inspector toggle.
    /// The workspace keeps the export state; the shell only places the control.
    @ViewBuilder let exportControl: ExportControl
    /// Replaces the plain inspector toggle, e.g. with a `PanelTabSwitcher` of
    /// the inspector's tabs.
    @ViewBuilder let inspectorMenuContent: InspectorMenu
    /// Replaces the plain sidebar toggle, e.g. with a `PanelTabSwitcher` of the
    /// sidebar's tabs. It's handed the shell's sidebar visibility.
    @ViewBuilder let sidebarMenuContent: (Binding<Bool>) -> SidebarMenu
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var theme = AppTheme.shared


    /// The split view's own sidebar state, as a Bool. It's the one source of
    /// truth, so the toolbar toggle, View ▸ Show Sidebar (⌃⌘S), and dragging
    /// the divider closed all stay in step.
    private var showsSidebar: Binding<Bool> {
        Binding {
            columnVisibility != .detailOnly
        } set: { shown in
            withAnimation {
                columnVisibility = shown ? .all : .detailOnly
            }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .toolbar {
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer()
                            .sharedBackgroundVisibility(.hidden)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        if SidebarMenu.self != EmptyView.self {
                            sidebarMenuContent(showsSidebar)
                        } else {
                            SidebarToggleMenu(isShown: showsSidebar)
                        }
                    }
                }
                .toolbar(removing: .sidebarToggle)
                .listItemTint(Color.accentColor)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 350)
                .background(theme.sidePaneBackground)
        } detail: {
            content
                .navigationSplitViewColumnWidth(min: 750, ideal: 850)
                .toolbar(id: "editor-bar") {
                        editorToolbar
                }
                .toolbarRole(.editor)
        } .inspector(isPresented: $showsInspector) {
            inspector
                .inspectorColumnWidth(min: 250, ideal: 300, max: 400)
                .background(theme.sidePaneBackground)
                .toolbar(id: "inspector-bar") {
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.flexible)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    if ExportControl.self != EmptyView.self {
                        ToolbarItem(id: "export") {
                            exportControl
                        }
                    }
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.fixed)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    ToolbarItem(id: "inspector-button") {
                        if InspectorMenu.self != EmptyView.self {
                            inspectorMenuContent
                        } else {
                            Button {
                                showsInspector.toggle()
                            } label: {
                                Label(
                                    showsInspector ? "Hide inspector" : "Show inspector",
                                    systemImage: "sidebar.trailing"
                                )
                            }
                            .help(showsInspector ? "Hide inspector" : "Show inspector")
                        }
                    }
                }
        }
        .focusedSceneValue(\.sidebarIsShown, showsSidebar)
    }

#if !os(macOS)
    var oldbody: some View {
        if #available(macOS 26.0, *) {
            CanvasSplitView(showsSidebar: $showsSidebar, showsInspector: $showsInspector) {
                sidebar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.sidePaneBackground)
            } content: {
                content
            } inspector: {
                inspector
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.sidePaneBackground)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    if SidebarMenu.self != EmptyView.self {
                        sidebarMenuContent($showsSidebar)
                    } else {
                        Button {
                            showsSidebar.toggle()
                        } label: {
                            Label(
                                showsSidebar ? "Hide sidebar" : "Show sidebar",
                                systemImage: "sidebar.leading"
                            )
                        }
                        .help(showsSidebar ? "Hide sidebar" : "Show sidebar")
                    }
                }
                ToolbarSpacer()
                    .sharedBackgroundVisibility(.hidden)
                if ExportControl.self != EmptyView.self {
                    ToolbarItem {
                        exportControl
                        if PageColor.self != EmptyView.self {
                            pageColor
                        }
                    }
                    ToolbarSpacer(.fixed)
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarItem {
                        if InspectorMenu.self != EmptyView.self {
                            inspectorMenuContent
                        } else {
                            Button {
                                showsInspector.toggle()
                            } label: {
                                Label(
                                    showsInspector ? "Hide inspector" : "Show inspector",
                                    systemImage: "sidebar.trailing"
                                )
                            }
                            .help(showsInspector ? "Hide inspector" : "Show inspector")
                        }
                    }
                }
            }
        } else {
            CanvasSplitView(showsSidebar: $showsSidebar, showsInspector: $showsInspector) {
                sidebar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.sidePaneBackground)
            } content: {
                content
            } inspector: {
                inspector
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(theme.sidePaneBackground)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    if SidebarMenu.self != EmptyView.self {
                        sidebarMenuContent($showsSidebar)
                    } else {
                        Button {
                            showsSidebar.toggle()
                        } label: {
                            Label(
                                showsSidebar ? "Hide sidebar" : "Show sidebar",
                                systemImage: "sidebar.leading"
                            )
                        }
                        .help(showsSidebar ? "Hide sidebar" : "Show sidebar")
                    }
                }
                if ExportControl.self != EmptyView.self {
                    ToolbarItem {
                        exportControl
                    }
                }
                if PageColor.self != EmptyView.self {
                    ToolbarItem {
                        pageColor
                    }
                }
                ToolbarItem {
                    if InspectorMenu.self != EmptyView.self {
                        inspectorMenuContent
                    } else {
                        Button {
                            showsInspector.toggle()
                        } label: {
                            Label(
                                showsInspector ? "Hide inspector" : "Show inspector",
                                systemImage: "sidebar.trailing"
                            )
                        }
                        .help(showsInspector ? "Hide inspector" : "Show inspector")
                    }
                }
            }
        }
    }
#endif
}
struct EmptyToolbarContent: ToolbarContent {
    var body: some ToolbarContent {}
}

extension CanvasView where SidebarMenu == EmptyView {
    /// For workspaces with no export control and single-tab panels, which get
    /// the plain sidebar and inspector toggles.
    init(
        showsInspector: Binding<Bool>,
        @ViewBuilder content: () -> Content,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder inspector: () -> Inspector,
        @ViewBuilder editorToolbar: () -> EditorToolbar,
        @ViewBuilder exportControl: () -> ExportControl,
        @ViewBuilder inspectorMenuContent: () -> InspectorMenu
    ) {
        self.init(
            showsInspector: showsInspector,
            content: content,
            sidebar: sidebar,
            inspector: inspector,
            editorToolbar: editorToolbar,
            exportControl: exportControl,
            inspectorMenuContent: inspectorMenuContent,
            sidebarMenuContent: { _ in EmptyView() }
        )
    }
}


