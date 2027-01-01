//
//  CanvasView.swift
//  TypeNBash
//
//  Created by Vedant A. Desai on 10/24/26.
//

import SwiftUI
import AppKit

/// Shared window chrome. Feature state belongs to the selected workspace view.
struct CanvasView<Content: View, Sidebar: View, Inspector: View, SidebarMenu: View>: View {

    /// Namespaces the workspace's toolbar items.
    let toolbarID: String
    @Binding var showsInspector: Bool
    @ViewBuilder let content: Content
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let inspector: Inspector
    /// The workspace's export button or menu, placed beside the inspector toggle.
    /// The workspace keeps the export state; the shell only places the control.
    /// Replaces the plain inspector toggle, e.g. with a `PanelTabSwitcher` of
    /// the inspector's tabs.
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
                .toolbar(id: "sidebar-toolbar") {
                    ToolbarItem(id: "sidebar-menu") {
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
        }
        .inspector(isPresented: $showsInspector) {
            inspector
                .foregroundStyle(AppTheme.shared.foreground)
                .inspectorColumnWidth(250)
                .background(theme.sidePaneBackground)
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
    ) {
        self.init(
            toolbarID: toolbarID,
            showsInspector: showsInspector,
            content: content,
            sidebar: sidebar,
            inspector: inspector,
            sidebarMenuContent: { _ in EmptyView() },
        )
    }
}


