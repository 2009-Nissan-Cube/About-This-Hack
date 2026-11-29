import Cocoa
import Foundation

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var mainWindowController: WindowController?
    private var settingsWindowController: SettingsWindowController?

    /// Hosted by XCTest: skip the window, hardware probes, and the network update check.
    private var isRunningTests: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    override init() {
        super.init()
        ATHLogger.info(NSLocalizedString("log.app.starting", comment: "Application starting"), category: .system)
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        installMainMenu()
        // Start the probes before the window is built so they overlap AppKit window creation.
        if !isRunningTests {
            HardwareCollector.shared.loadInBackground()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningTests else { return }

        showMainWindow()
        UpdateController.checkForUpdates(userInitiated: false)
    }

    func applicationWillTerminate(_ notification: Notification) {
        ATHLogger.info(NSLocalizedString("log.app.terminating", comment: "Application terminating"), category: .system)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        UpdateController.isInstalling ? .terminateCancel : .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UpdateController.isInstalling
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !(mainWindowController?.window?.isVisible ?? false) {
            showMainWindow()
        }
        return true
    }

    private func showMainWindow() {
        if mainWindowController == nil {
            mainWindowController = WindowController()
        }

        mainWindowController?.showWindow(nil)
        activateApp()
        ATHLogger.info(NSLocalizedString("log.window.shown", comment: "Main window shown"), category: .ui)
    }

    private func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showView(atIndex index: Int) {
        showMainWindow()
        mainWindowController?.changeView(new: index)
    }

    @IBAction func showOverview(_ sender: Any) {
        showView(atIndex: 0)
    }

    @IBAction func showDisplays(_ sender: Any) {
        showView(atIndex: 1)
    }

    @IBAction func showStorage(_ sender: Any) {
        showView(atIndex: 2)
    }

    @objc func showSupport(_ sender: Any) {
        showView(atIndex: 3)
    }

    @IBAction func showSettings(_ sender: Any) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }

        settingsWindowController?.showWindow(nil)
        activateApp()
    }

    @objc func checkForUpdates(_ sender: Any) {
        UpdateController.checkForUpdates(userInitiated: true)
    }

    @objc func copySystemInfo(_ sender: Any) {
        mainWindowController?.copySystemInfo()
    }

    @objc private func openLink(_ sender: NSMenuItem) {
        guard let string = sender.representedObject as? String, let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let tabActions: [Selector] = [#selector(showOverview(_:)), #selector(showDisplays(_:)), #selector(showStorage(_:)), #selector(showSupport(_:))]
        if let action = menuItem.action, tabActions.contains(action) {
            menuItem.state = mainWindowController?.currentTabIndex == menuItem.tag ? .on : .off
        }
        return true
    }

    private func installMainMenu() {
        let mainMenu = NSMenu(title: "")

        let windowMenu = buildWindowMenu()
        let helpMenu = buildHelpMenu()
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu

        for submenu in [buildApplicationMenu(), buildEditMenu(), buildViewMenu(), windowMenu, helpMenu] {
            let menuItem = NSMenuItem()
            menuItem.submenu = submenu
            mainMenu.addItem(menuItem)
        }

        NSApp.mainMenu = mainMenu
    }

    private func buildApplicationMenu() -> NSMenu {
        let appName = Bundle.main.applicationName ?? "About This Hack"
        let appMenu = NSMenu(title: appName)

        appMenu.addItem(NSMenuItem(title: String(format: L("menu.about", comment: "About menu item"), appName),
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: ""))
        let checkForUpdatesItem = NSMenuItem(title: L("menu.check_updates", comment: "Check for Updates menu item"),
                                             action: #selector(checkForUpdates(_:)),
                                             keyEquivalent: "")
        checkForUpdatesItem.target = self
        appMenu.addItem(checkForUpdatesItem)
        appMenu.addItem(NSMenuItem.separator())

        let settingsTitle = isAtLeastMacOS13 ? L("menu.settings", comment: "Settings menu item") : L("menu.preferences", comment: "Preferences menu item")
        let settings = NSMenuItem(title: settingsTitle, action: #selector(showSettings(_:)), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(NSMenuItem.separator())

        appMenu.addItem(NSMenuItem(title: String(format: L("menu.hide", comment: "Hide app menu item"), appName),
                                   action: #selector(NSApplication.hide(_:)),
                                   keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: L("menu.hide_others", comment: "Hide Others menu item"),
                                    action: #selector(NSApplication.hideOtherApplications(_:)),
                                    keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(NSMenuItem(title: L("menu.show_all", comment: "Show All menu item"),
                                   action: #selector(NSApplication.unhideAllApplications(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(NSMenuItem(title: String(format: L("menu.quit", comment: "Quit app menu item"), appName),
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))

        return appMenu
    }

    private func buildEditMenu() -> NSMenu {
        let editMenu = NSMenu(title: L("menu.edit", comment: "Edit menu"))

        // Nil target sends these to the first responder, so they work in selectable text.
        editMenu.addItem(NSMenuItem(title: L("menu.copy", comment: "Copy menu item"),
                                    action: #selector(NSText.copy(_:)),
                                    keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: L("menu.select_all", comment: "Select All menu item"),
                                    action: #selector(NSText.selectAll(_:)),
                                    keyEquivalent: "a"))
        editMenu.addItem(NSMenuItem.separator())

        let copySpecs = NSMenuItem(title: L("menu.copy_specs", comment: "Copy System Info menu item"),
                                   action: #selector(copySystemInfo(_:)),
                                   keyEquivalent: "c")
        copySpecs.keyEquivalentModifierMask = [.command, .shift]
        copySpecs.target = self
        editMenu.addItem(copySpecs)

        return editMenu
    }

    private func buildViewMenu() -> NSMenu {
        let viewMenu = NSMenu(title: L("menu.view", comment: "View menu"))
        let tabs: [(String, Selector, String)] = [
            (L("segment.title.overview", comment: "Overview tab title"), #selector(showOverview(_:)), "1"),
            (L("segment.title.displays", comment: "Displays tab title"), #selector(showDisplays(_:)), "2"),
            (L("segment.title.storage", comment: "Storage tab title"), #selector(showStorage(_:)), "3"),
            (L("segment.title.support", comment: "Support tab title"), #selector(showSupport(_:)), "4")
        ]

        // Tags match the tab indexes that `changeView(new:)` expects.
        for (index, tab) in tabs.enumerated() {
            let menuItem = NSMenuItem(title: tab.0, action: tab.1, keyEquivalent: tab.2)
            menuItem.tag = index
            menuItem.target = self
            viewMenu.addItem(menuItem)
        }

        return viewMenu
    }

    private func buildHelpMenu() -> NSMenu {
        let helpMenu = NSMenu(title: L("menu.help", comment: "Help menu"))

        let support = NSMenuItem(title: L("menu.help_support", comment: "About This Hack Help menu item"),
                                 action: #selector(showSupport(_:)),
                                 keyEquivalent: "")
        support.target = self
        helpMenu.addItem(support)
        helpMenu.addItem(NSMenuItem.separator())

        helpMenu.addItem(linkItem(NSLocalizedString("menu.github_repo", value: "GitHub Repo", comment: "GitHub repository menu item"),
                                  url: InitGlobVar.athrepositoryURL))
        helpMenu.addItem(linkItem(NSLocalizedString("menu.github_issues", value: "Issues", comment: "GitHub issues menu item"),
                                  url: InitGlobVar.athrepositoryURL + "/issues"))
        helpMenu.addItem(linkItem(L("support.mac_user_guide", comment: "Mac User Guide menu item"),
                                  url: InitGlobVar.MacBasicsURL))

        return helpMenu
    }

    private func linkItem(_ title: String, url: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(openLink(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = url
        return item
    }

    private func buildWindowMenu() -> NSMenu {
        let windowMenu = NSMenu(title: L("menu.window", comment: "Window menu"))
        windowMenu.addItem(NSMenuItem(title: L("menu.minimize", comment: "Minimize menu item"),
                                      action: #selector(NSWindow.miniaturize(_:)),
                                      keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: L("menu.close", comment: "Close menu item"),
                                      action: #selector(NSWindow.performClose(_:)),
                                      keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(NSMenuItem(title: L("menu.bring_all_to_front", comment: "Bring All to Front menu item"),
                                      action: #selector(NSApplication.arrangeInFront(_:)),
                                      keyEquivalent: ""))
        return windowMenu
    }
}
