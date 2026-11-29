
# Customization

### Custom Logo

Want to personalize your About This Hack? You can now replace the macOS logo in the Overview tab with your own custom image!

1. Go to **About This Hack > Preferences...** (or press ⌘,)
2. Drag and drop your custom PNG image (must be 1024x1024 pixels)
3. Your custom logo will instantly appear in the Overview tab
4. Click "Reset to Default" anytime to restore the original macOS logo

**Note:** The image must be in PNG format and exactly 1024x1024 pixels in size.

## Implementation

**New Components**

- `Views/Settings/SettingsWindowController.swift` - Creates the Custom logo settings window (an `NSHostingController` around `SettingsView`) and places it beside the main window
- `Views/Settings/SettingsView.swift` - SwiftUI drag-and-drop picker, plus `SettingsViewModel`, which validates the image, copies it, and handles reset
- `Utilities/CustomLogoConstants.swift` - Shared constants: the UserDefaults key (`customLogoPath`), the copied file name (`custom-logo.png`), its Application Support location, and the `customLogoDidChange` notification name

**Modified Components**

- `Views/Main/MainViewModel.swift` - Loads the stored custom logo when the app starts, falling back to the default OS image, and reloads it on `customLogoDidChange`
- `Views/Main/OverviewView.swift` - Displays the logo published by `MainViewModel`
- `AppDelegate.swift` - `showSettings(_:)` opens the settings window. The Preferences menu item is built in `buildApplicationMenu()`, so no storyboard connection is needed

**Localization**

- Strings for EN, ES, and FR live in the `Localizable.strings` file for each language. See [LOCALIZATION.md](LOCALIZATION.md).

## Behavior

The custom logo path persists in UserDefaults. The selected PNG is copied into Application Support, so the logo keeps working if the original file moves. The Overview tab updates through a notification when the logo changes or resets. Validation enforces PNG format and exact 1024x1024 dimensions, with feedback shown in the settings window.

## Custom logo screenshots

![Custom logo](Images/Custom.png)

## Default logo screenshots

![Default logo](Images/Default.png)

## Error screenshots

![Default logo](Images/Wrong-size.png)

![Default logo](Images/Not-png.png)

![Default logo](Images/Not-image.png)

