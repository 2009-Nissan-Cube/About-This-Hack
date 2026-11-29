## Convert Settings window from Storyboard to SwiftUI

The Custom logo settings window used to be loaded from `Settings.storyboard`. It is now built in code, with SwiftUI content hosted in an AppKit window. The files live in `About This Hack/Views/Settings/`.

### Created `SettingsView.swift`

- SwiftUI view in `Views/Settings/SettingsView.swift`, with a fixed frame of 422 x 334 pt
- Drag-and-drop support through the `.onDrop(of:isTargeted:perform:)` modifier
- `SettingsViewModel` holds the preview image, the status message, and the drag state. It validates each dropped file (readable image, PNG, 1024x1024) and then calls `CustomLogoConstants` to copy and store it

### Updated `SettingsWindowController.swift`

- Removed the dependency on `Settings.storyboard`
- The window is created in code. `NSHostingController` hosts `SettingsView` as the window's content view controller:

```swift
convenience init() {
    let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
    window.title = NSLocalizedString("settings.title", comment: "Custom logo settings")
    window.styleMask = [.titled, .closable, .miniaturizable]
    window.isReleasedWhenClosed = false
    self.init(window: window)
}
```

- `showWindow(_:)` places the window beside the main window (to the right if it fits, otherwise to the left) and keeps it on screen

### Updated `AppDelegate.swift`

- No storyboard instantiation. The controller is created the first time it is needed:

```swift
@IBAction func showSettings(_ sender: Any) {
    if settingsWindowController == nil {
        settingsWindowController = SettingsWindowController()
    }

    settingsWindowController?.showWindow(nil)
    settingsWindowController?.window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
}
```

- The Preferences menu item (⌘,) is built in code in `buildApplicationMenu()` and targets `showSettings(_:)`

### Removed storyboards

- `Settings.storyboard` and `Main.storyboard` are no longer in the project
- The main menu is built in code by `AppDelegate.installMainMenu()`

### Preserved Functionality

- Drag-and-drop PNG validation (1024x1024)
- UserDefaults persistence
- Notification posting to the Overview tab
- Error handling and status messages
- Window positioning next to main window
- Cmd+, keyboard shortcut still works
