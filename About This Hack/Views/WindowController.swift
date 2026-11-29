import Cocoa
import SwiftUI

@MainActor
final class WindowController: NSWindowController {
    let viewModel = MainViewModel()

    private static let frameAutosaveName = "MainWindow"
    private static let contentSize = NSSize(width: 580, height: 322)

    var currentTabIndex: Int { viewModel.selectedTab }

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        self.init(window: window)

        window.title = Bundle.main.applicationName ?? "About This Hack"
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.toolbarStyle = .unifiedCompact
        window.collectionBehavior = [.fullScreenNone]
        window.contentMinSize = Self.contentSize

        // Keep a minimum size, but let localized text grow the window instead of clipping.
        let hostingController = NSHostingController(rootView: MainView(viewModel: viewModel)
            .frame(minWidth: Self.contentSize.width, minHeight: Self.contentSize.height))
        if #available(macOS 13.0, *) {
            hostingController.sizingOptions = .preferredContentSize
        }
        window.contentViewController = hostingController
        window.setContentSize(Self.contentSize)
        restoreWindowFrame()
    }

    /// Restores the saved position, recentering unless at least a titlebar's worth of it is on a connected screen.
    private func restoreWindowFrame() {
        guard let window else { return }

        let restored = window.setFrameUsingName(Self.frameAutosaveName)
        let isOnScreen = NSScreen.screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(window.frame)
            return overlap.width >= 100 && overlap.height >= 40
        }
        if !restored || !isOnScreen {
            window.center()
        }
        window.setFrameAutosaveName(Self.frameAutosaveName)
    }

    func changeView(new index: Int) {
        viewModel.selectedTab = index
        window?.makeKeyAndOrderFront(nil)
    }

    /// Copies the formatted system summary to the general pasteboard.
    func copySystemInfo() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(viewModel.formattedSystemSummary(), forType: .string)
    }
}
