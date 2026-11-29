## Languages support

Language support is kept simple, so new languages are easy to add and maintain.

### Localization Infrastructure

- 3 languages: English (base), Spanish, French
- 1 strings file per language: `Localizable.strings`. There are no `Main.strings` files and no storyboards. All UI is SwiftUI (`Views/Main`, `Views/Settings`) or AppKit code (`AppDelegate.swift`, `Views/WindowController.swift`).
- Localized items: tab titles, tooltips, menu items, the custom logo settings, update alerts, the hardware labels on each tab, and log messages.

### Using Strings in Code

- SwiftUI views use the `L(_:comment:)` helper from `Views/Main/SharedSwiftUIViews.swift`:

```swift
Text(L("overview.label.memory", comment: "Memory label"))
```

- AppKit code uses `NSLocalizedString`:

```swift
window.title = NSLocalizedString("settings.title", comment: "Custom logo settings")
```

- Format strings must keep the same specifiers in every language. Use `%@` for strings, `%ld` for Swift `Int` values, and `%g` or `%.2f` for floating-point values. A mismatched specifier prints the wrong value or crashes.

```swift
String(format: L("overview.version_format", comment: "Version format"), osNumber, buildNumber)
```

### Tabs and Tooltips

- Tab titles come from the `segment.title.*` keys. `MainView` uses them for the tab picker, and `AppDelegate` uses them for the View menu.
- Tooltips come from `tooltip.*` keys and are shown with SwiftUI `.help(...)`. `trimmedTooltip(_:)` removes blank lines but not spaces, so keep leading and trailing spaces out of tooltip strings.

### Adding a New Language

1. Create `xx.lproj/Localizable.strings` with every key from `en.lproj/Localizable.strings`, in the same order.
2. Keep the format specifiers identical to English.
3. Add the language to the project's Localizations in Xcode so it is bundled with the app.
4. Add the language code to `LocalizationTests.testLanguagesShareKeys`. That test checks the key sets of the other languages against English, and it currently lists `es` and `fr` by hand.
5. Run `plutil -lint` on the file and the test suite:

```bash
plutil -lint "About This Hack/xx.lproj/Localizable.strings"
xcodebuild test -project "About This Hack.xcodeproj" -scheme "About This Hack" -destination platform=macOS
```

### Screenshots

![English](Images/English.png)

![Spanish](Images/Spanish.png)

![French](Images/French.png)
