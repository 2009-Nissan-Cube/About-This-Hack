# About This Hack: Your Mac's Story, Beautifully Told

![Platform](https://img.shields.io/badge/macOS-12+-green.svg)
![Platform](https://img.shields.io/badge/Xcode-27-lavender.svg)
![Downloads](https://img.shields.io/github/downloads/2009-Nissan-Cube/About-This-Hack/total?label=Downloads&color=9494ff)

<p align="center"><img width="620" alt="About This Hack Overview" src="DOCS/Images/Screenshots/Overview.png"></p>

Discover the heart of your macOS device with About This Hack: a sleek, intuitive hardware info app that brings back the beloved classic 'About This Mac' interface while offering a treasure trove of additional features. Whether you're on a Hackintosh or a real Mac, experience the best of all worlds with About This Hack!<br>

# Key Features

## Overview (Remember this?)

A throwback to the classic About This Mac view from before Ventura. You get your Mac model, macOS version, processor, memory, startup disk, display, graphics, serial number, and bootloader at a glance. Hackintosh users see their Clover or OpenCore version, like `OpenCore 1.0.0 (Release)`.

Hardware data is read directly through native macOS frameworks (`sysctl`, IOKit, Metal, CoreGraphics, and DiskArbitration) with no launch-time `system_profiler` delay or pop-in. Values can be selected and copied individually, or copied as a full spec summary with **Edit > Copy System Info** (`⇧⌘C`).

> 💡 Pro Tip: Click the eye button beside your serial number to hide it (along with your Hardware UUID) for screenshots!

## Displays

See all connected displays with their native panel resolutions, refresh rates, and physical sizes (scrolling sideways when four or more monitors are attached). The tab updates automatically when you plug in or remove a monitor.

<img width="620" alt="Displays" src="DOCS/Images/Screenshots/Displays.png">

## Storage

See your startup disk and mounted local volumes with their capacity, free space, drive type, and connection, plus a usage bar that turns orange above 80% and red above 90% full, and a direct button to open Storage Settings.

<img width="620" alt="Storage" src="DOCS/Images/Screenshots/Storage.png">

## Support

Access macOS and Hackintosh support resources in one place.

<img width="620" alt="Support" src="DOCS/Images/Screenshots/Support.png">

---

Some values show more details when you hover over them. See if you can find them all! 😉

There is also a native auto-updater with progress reporting, cancellation, **Skip This Version**, and a manual **Check for Updates…** option in the app menu.

## Customization

### Custom Logo

Want to personalize your About This Hack? You can replace the macOS logo in the Overview tab with your own custom image!

1. Go to **About This Hack > Settings…** (or **Preferences…** on macOS 12, `⌘,`)
2. Drag and drop a PNG image or click **Choose…** (must be a real PNG, 1024×1024 pixels)
3. Your custom logo appears immediately in the Overview tab
4. Click **Reset to Default** anytime to restore the original macOS logo

<img width="420" alt="Custom logo settings" src="DOCS/Images/Screenshots/Settings.png">

---

## Getting Started

1. Download the latest release [here](https://github.com/2009-Nissan-Cube/About-This-Hack/releases/latest)
2. Drag the app to your Applications folder
3. Launch and explore!
4. If you get [this error](https://user-images.githubusercontent.com/79278890/111886978-4af4cb80-89a8-11eb-90c8-522a89abb48e.png) when opening
   - On macOS 13 and newer, open `System Settings` and go to `Privacy & Security`
   - On macOS 12, open `System Preferences` and go to `Security & Privacy`
   - You'll see a notice saying About This Hack app is blocked
   - Click "Open Anyway".

## Building from Source

Open `About This Hack.xcodeproj` in Xcode and run the **About This Hack** scheme. To run the tests from the command line:

```bash
xcodebuild test -project "About This Hack.xcodeproj" -scheme "About This Hack" -destination platform=macOS
```

The 26 unit tests cover processor names (including Rosetta), OpenCore version parsing, OCLP plist parsing, GPU JSON parsing, semver pre-release comparison, tooltip trimming, GitHub release decoding, custom logo PNG/dimension validation, localization key and format-specifier parity across English, Spanish, and French, asset catalog integrity, and live hardware collector checks.
## Compatibility

- Supports macOS 12 Monterey and newer
- Not compatible with Linux or Windows.

## Credits

A big thank you to our contributors:

[matxpa](https://github.com/matxpa) for doing so much and helping add so many features. <br>
[MDNich](https://github.com/MDNich) for helping out a ton with features, code, and setting up the update server. <br>
[LordNaut](https://github.com/Nautilus704) for helping me fix stuff with AppDelegate and sorting out a bunch of minor, but important features! <br>
[Ben216k](https://github.com/Ben216k) for being awesome, providing some of the commands, and helping me debug a lot. <br>
[Snoopy](https://macosicons.com/#/u/Squid4572) for helping create the new icon. <br>
The internet for helping me with a lot of the code.

---

## Support About This Hack

About This Hack is a labor of love, bringing back the classic Mac experience with modern enhancements. If you enjoy using it, consider supporting its development:

<p align="center">
  <a href="https://opencollective.com/about-this-hack" target="_blank">
    <img src="https://opencollective.com/about-this-hack/donate/button@2x.png?color=blue" width=300 />
  </a>
</p>

