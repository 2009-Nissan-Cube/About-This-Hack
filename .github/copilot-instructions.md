# Copilot instructions: About This Hack

Short, actionable notes to help an AI coding assistant be productive in this repo.

- **Repo type & targets:** native macOS app written in Swift, using SwiftUI views inside AppKit windows. Deployment target is macOS 12.0. There is no Objective-C, no bridging header, no storyboard, and no `.xcworkspace`. Open `About This Hack.xcodeproj` in Xcode.

- **Build & test commands:**
  - Build Debug: `xcodebuild -project "About This Hack.xcodeproj" -scheme "About This Hack" -configuration Debug build`
  - Run tests: `xcodebuild test -project "About This Hack.xcodeproj" -scheme "About This Hack" -destination platform=macOS`
  - The built `.app` is under `Build/Products/Debug` in Xcode's DerivedData.
  - Use `git grep "HardwareCollector\|MainView\|SettingsView" -- '*.swift'` to find the UI and hardware code quickly.

- **Entry point & lifecycle:**
  - `About This Hack/main.swift` creates `NSApplication`, sets `AppDelegate` as its delegate, and runs it.
  - `AppDelegate.swift` builds the main menu (`installMainMenu()`), shows the main window, and calls `UpdateController.checkForUpdates()` on launch. Its initializer calls `HardwareCollector.shared.loadInBackground()`.
  - The View menu and Preferences item (`showSettings(_:)`) route to tabs and the settings window.

- **Architecture map:**
  - `Views/WindowController.swift`: `WindowController` owns the main window (580x322, frame autosave) and hosts `MainView` with an `NSHostingController`.
  - `Views/Main/`: SwiftUI screens. `MainView` shows the four tabs (Overview, Displays, Storage, Support) through a `Picker` bound to `MainViewModel.selectedTab`. `MainViewModel` also loads the logo and listens for `.customLogoDidChange`. Other files: `OverviewView`, `DisplaysView`, `StorageView`, `SupportView`, and `SharedSwiftUIViews.swift` (`InfoRow`, `SectionTitle`, `MainFooter`, `namedImage(_:fallback:)`, the `L(_:comment:)` helper, and `trimmedTooltip(_:)`).
  - `Views/Settings/`: `SettingsWindowController` creates the window and places it beside the main window. `SettingsView` is the drag-and-drop logo picker, and `SettingsViewModel` validates and stores the image.
  - `HardwareCollector.swift`: the aggregator and cache. It is a singleton that loads the slow `system_profiler` reports (`SPHardwareDataType`, `SPMemoryDataType`, and `SPDisplaysDataType` only when Metal finds no GPU) once, on a background queue. It then posts `HardwareCollector.dataDidLoadNotification` on the main thread. First paint comes from native APIs, so keep that ordering when you change collection logic.
  - `HardwareCollectors/`: one `final class` singleton per area (`HCCPU`, `HCGPU`, `HCDisplay`, `HCRAM`, `HCVersion`, `HCSerialNumber`, `HCStartupDisk`, `HCMacModel`, `HCBootloader`). They use native frameworks (IOKit, Darwin/sysctl, Metal, CoreGraphics, DiskArbitration). Prefer a native API over a new command.
  - `Utilities/`: `Shell.swift` (`executeProcess(executableURL:arguments:timeout:)`), `ATHLogger.swift`, and `CustomLogoConstants.swift`.
  - `Models/`: `UpdateController.swift` (GitHub release checks, download, and install), `InitGlobalVariables.swift` (`InitGlobVar`: paths and URLs), and `SystemFunctions.swift`.
  - `Assets.xcassets`: OS and display artwork. `HCVersion.getOSImageName()` picks the OS image, and `DisplaysView.swift` maps display names to image names such as `LG4K` and `genericLCD`.

- **Localization:**
  - All strings live in `About This Hack/{en,es,fr}.lproj/Localizable.strings`. There are no `Main.strings` files.
  - Load strings with `L("key", comment: "...")` in SwiftUI or `NSLocalizedString` in AppKit code.
  - Every language file must have the same key set and the same format specifiers. Use `%ld` for Swift `Int` values. `LocalizationTests.testLanguagesShareKeys` checks the key sets.
  - Validate edited files with `plutil -lint`.

- **Custom logo:**
  - `CustomLogoConstants` defines the UserDefaults key (`customLogoPath`), the copied file name (`custom-logo.png` in Application Support), and `Notification.Name.customLogoDidChange`.
  - `SettingsViewModel` accepts only PNG files at 1024x1024, copies the image into Application Support, stores the path, and posts the notification. `MainViewModel` reloads the logo on that notification.

- **Patterns & conventions to follow:**
  - Use existing singletons (`HardwareCollector.shared`, `HCGPU.shared`, and so on) instead of adding new global state.
  - Keep UI state in the `ObservableObject` view models (`MainViewModel`, `SettingsViewModel`).
  - Avoid manual `project.pbxproj` edits. Use Xcode for file references and project settings.

- **Integration points & cautions:**
  - `Shell.swift` runs commands through `executeProcess`. Treat every input as untrusted, and never build a command from unsanitized user input.
  - `UpdateController.swift` talks to the GitHub releases API, downloads the release, and stages a new app bundle for installation. Review it carefully before changing update logic, endpoints, or copy steps.
  - `InitGlobalVariables.swift` holds the update, release, and system-file paths. Update it when you change those paths.
  - `About_This_Hack.entitlements` and `Info.plist` hold the permissions and entitlements. Change them together when you change capabilities.

- **Small examples:**
  - To change which image a display gets, edit the name-to-image mapping in `Views/Main/DisplaysView.swift`, then add the image to `Assets.xcassets`.
  - To add a localized label, add the same key to all three `Localizable.strings` files, then use `L("key", comment: "...")` in the view.

- **Tests:** `AboutThisHackTests/AboutThisHackTests.swift` contains XCTest cases for CPU and OpenCore parsing, profiler value parsing, version comparison, tooltip trimming, release decoding, localization key parity (`LocalizationTests`), and a live smoke test of the hardware collectors (`LiveHardwareTests`).

- **When opening PRs / making changes:**
  - Keep changes small and focused. UI behavior often spans `Views/Main`, `MainViewModel`, and `HardwareCollector`.
  - If you change what a collector returns, or how the update flow works, say so in the PR description.
