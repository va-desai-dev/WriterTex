import AppKit
import SwiftUI
import SwiftData

@MainActor
final class AppKitSplitShell: NSSplitViewController {
    private var didConfigureWindow = false

    init(
        sidebar: some View,
        content: some View,
        inspector: some View
    ) {
        super.init(nibName: nil, bundle: nil)

        // Each pane wraps its SwiftUI view in a NavigationStack so its own .toolbar & colors stay isolated
        let sidebarHost = NSHostingController(
            rootView: NavigationStack { sidebar }
        )
        sidebarHost.sizingOptions = []
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHost)
        sidebarItem.allowsFullHeightLayout = true
        sidebarItem.titlebarSeparatorStyle = .none

        let contentHost = NSHostingController(
            rootView: NavigationStack { content }
        )
        contentHost.sizingOptions = []
        let contentItem = NSSplitViewItem(viewController: contentHost)
        contentItem.holdingPriority = NSLayoutConstraint.Priority(240)
        contentItem.allowsFullHeightLayout = true
        contentItem.titlebarSeparatorStyle = .none

        let inspectorHost = NSHostingController(
            rootView: NavigationStack { inspector }
        )
        inspectorHost.sizingOptions = []
        let inspectorItem = NSSplitViewItem(inspectorWithViewController: inspectorHost)
        inspectorItem.allowsFullHeightLayout = true
        inspectorItem.titlebarSeparatorStyle = .line

        addSplitViewItem(sidebarItem)
        addSplitViewItem(contentItem)
        addSplitViewItem(inspectorItem)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard !didConfigureWindow, let window = view.window else { return }
        didConfigureWindow = true

        // Hide the shared window titlebar chrome so each pane's SwiftUI toolbar sits at the top edge
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
    }
}

