//
//  CanvasView.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 10/24/26.
//

import SwiftUI
import AppKit

/// Shared window chrome. Feature state belongs to the selected workspace view.
struct CanvasView<Content: View, Sidebar: View, Inspector: View, ExportControl: View, InspectorMenu: ToolbarContent, SidebarMenu: View, EditorToolbar: ToolbarContent>: View {

    /// Namespaces the workspace's toolbar items.
    let toolbarID: String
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
    @State private var columnVisibility = NavigationSplitViewVisibility.detailOnly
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
                .foregroundStyle(AppTheme.shared.foreground)
                .toolbar {
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer()
                            .sharedBackgroundVisibility(.hidden)
                    }
                    ToolbarItem {
                        if SidebarMenu.self != EmptyView.self {
                            sidebarMenuContent(showsSidebar)
                        } else {
                            SidebarToggleMenu(isShown: showsSidebar)
                        }
                    }
                }
                .fontDesign(.serif)
                .toolbar(removing: .sidebarToggle)
                .listItemTint(Color.accentColor)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 350)
                .background(theme.sidePaneBackground)
        } detail: {
            content
                .navigationSplitViewColumnWidth(min: 765, ideal: 850)
                // Keep pane ownership without a shared AppKit customization family.
                .toolbar {
                    if EditorToolbar.self != CustomizableEmptyToolbarContent.self {
                        editorToolbar
                    }
                }
                .foregroundStyle(AppTheme.shared.foreground)
                .fontDesign(.serif)
                .toolbarRole(.editor)
        } .inspector(isPresented: $showsInspector) {
            inspector
                .foregroundStyle(AppTheme.shared.foreground)
                .inspectorColumnWidth(250)
                .background(theme.sidePaneBackground)
                .toolbar {
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.flexible)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    if ExportControl.self != EmptyView.self {
                        ToolbarItem {
                            // Keep one native item when a workspace swaps a group for a menu.
                            HStack(spacing: 0) { exportControl }
                                .foregroundStyle(AppTheme.shared.foreground)
                        }
                    }
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.fixed)
                            .sharedBackgroundVisibility(.hidden)
                    }
                    if InspectorMenu.self != EmptyView.self {
                        inspectorMenuContent
                    } else {
                        ToolbarItem {
                            Button {
                                showsInspector.toggle()
                            } label: {
                                Label(
                                    showsInspector ? String(localized: "Hide inspector") : String(localized: "Show inspector"),
                                    systemImage: "sidebar.trailing"
                                )
                            }
                            .help(showsInspector ? String(localized: "Hide inspector") : String(localized: "Show inspector"))
                            .foregroundStyle(AppTheme.shared.foreground)
                        }
                    }
                }
                .fontDesign(.serif)
        }
        .focusedSceneValue(\.sidebarIsShown, showsSidebar)
        .focusedSceneValue(\.inspectorIsShown, $showsInspector)
    }
}

struct EmptyToolbarContent: ToolbarContent {
    var body: some ToolbarContent {}
}

struct CustomizableEmptyToolbarContent: CustomizableToolbarContent {
    var body: some CustomizableToolbarContent {}
}

extension CanvasView where SidebarMenu == EmptyView {
    /// For workspaces with no export control and single-tab panels, which get
    /// the plain sidebar and inspector toggles.
    init(
        toolbarID: String,
        showsInspector: Binding<Bool>,
        @ViewBuilder content: () -> Content,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder inspector: () -> Inspector,
        @ViewBuilder editorToolbar: () -> EditorToolbar,
        @ViewBuilder exportControl: () -> ExportControl,
        @ViewBuilder inspectorMenuContent: () -> InspectorMenu
    ) {
        self.init(
            toolbarID: toolbarID,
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

extension CanvasView where SidebarMenu == EmptyView, EditorToolbar == CustomizableEmptyToolbarContent {
    /// For workspaces with no export control and single-tab panels, which get
    /// the plain sidebar and inspector toggles.
    init(
        toolbarID: String,
        showsInspector: Binding<Bool>,
        @ViewBuilder content: () -> Content,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder inspector: () -> Inspector,
        @ViewBuilder exportControl: () -> ExportControl,
        @ViewBuilder inspectorMenuContent: () -> InspectorMenu
    ) {
        self.init(
            toolbarID: toolbarID,
            showsInspector: showsInspector,
            content: content,
            sidebar: sidebar,
            inspector: inspector,
            editorToolbar: { CustomizableEmptyToolbarContent() },
            exportControl: exportControl,
            inspectorMenuContent: inspectorMenuContent,
            sidebarMenuContent: { _ in EmptyView() }
        )
    }
}


