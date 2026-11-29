import AppKit
import CoreGraphics

/// One connected display. Native fields are panel pixels; logical fields are the "Looks like" size.
struct DisplaySnapshot: Identifiable, Sendable {
    let displayID: CGDirectDisplayID
    let name: String
    let isBuiltIn: Bool
    let vendorNumber: UInt32
    let modelNumber: UInt32
    let nativeWidth: Int
    let nativeHeight: Int
    let logicalWidth: Int
    let logicalHeight: Int
    let diagonalInches: Double?
    let refreshRate: Double?
    let scaleFactor: Double
    let isMirrored: Bool

    var id: CGDirectDisplayID { displayID }
}

/// Connected displays, including mirrored secondaries. Cached until `invalidate()` on screen changes.
/// AppKit reads hop to the main thread when called from elsewhere, so no caller can trap.
final class HCDisplay: @unchecked Sendable {
    static let shared = HCDisplay()
    private init() {}

    /// `kDisplayModeNativeFlag`: marks the mode that matches the panel's physical pixels.
    private static let nativeModeFlag: UInt32 = 0x0200_0000

    private let lock = NSLock()
    private var cachedDisplays: [DisplaySnapshot]?

    private var displays: [DisplaySnapshot] {
        if let cached = locked({ cachedDisplays }) { return cached }
        let computed = Self.onMain { Self.computeSnapshots() }
        locked { cachedDisplays = computed }
        return computed
    }

    func invalidate() {
        locked { cachedDisplays = nil }
    }

    func getDisplaySnapshots() -> [DisplaySnapshot] {
        displays
    }

    func getDisp() -> String {
        guard let primary = displays.first else {
            return Self.label("display.unknown", "Unknown Display")
        }
        return "\(primary.name) (\(Self.resolution(primary.nativeWidth, primary.nativeHeight)))"
    }

    func getDispInfo() -> String {
        let all = displays
        guard !all.isEmpty else {
            return Self.label("display.unknown", "Unknown Display")
        }
        return all.map(Self.tooltip).joined(separator: "\n\n")
    }

    func getDisplayNames() -> [String] {
        displays.map(\.name)
    }

    func getDisplayResolutions() -> [String] {
        displays.map { Self.resolution($0.nativeWidth, $0.nativeHeight) }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Runs `work` on the main thread, inline when already there. Never traps off the main thread.
    private static func onMain<T>(_ work: () -> T) -> T {
        Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work)
    }

    private static func computeSnapshots() -> [DisplaySnapshot] {
        var snapshots = NSScreen.screens.compactMap { screen -> DisplaySnapshot? in
            guard let id = displayID(of: screen) else { return nil }
            return snapshot(of: id, name: screen.localizedName)
        }

        // Mirrored secondaries are missing from NSScreen.screens, so add them from the online list.
        let known = Set(snapshots.map(\.displayID))
        for id in onlineDisplayIDs() where !known.contains(id) && CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay {
            snapshots.append(snapshot(of: id))
        }
        return snapshots
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) }
    }

    private static func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func snapshot(of displayID: CGDirectDisplayID, name: String? = nil) -> DisplaySnapshot {
        let current = CGDisplayCopyDisplayMode(displayID)
        let native = nativeMode(of: displayID) ?? current
        // 90° and 270° rotations swap the width and height the user sees.
        let rotated = Int(CGDisplayRotation(displayID)) % 180 != 0
        let panel = oriented(native?.pixelWidth ?? 0, native?.pixelHeight ?? 0, rotated: rotated)
        let logical = oriented(current?.width ?? 0, current?.height ?? 0, rotated: rotated)
        let refreshRate = current?.refreshRate ?? 0
        let scale = current.map { $0.width > 0 ? Double($0.pixelWidth) / Double($0.width) : 1 } ?? 1

        return DisplaySnapshot(
            displayID: displayID,
            name: name ?? label("display.unknown", "Unknown Display"),
            isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
            vendorNumber: CGDisplayVendorNumber(displayID),
            modelNumber: CGDisplayModelNumber(displayID),
            nativeWidth: panel.width,
            nativeHeight: panel.height,
            logicalWidth: logical.width,
            logicalHeight: logical.height,
            diagonalInches: diagonalInches(of: displayID, pixelWidth: native?.pixelWidth ?? 0, pixelHeight: native?.pixelHeight ?? 0),
            refreshRate: refreshRate > 0 ? refreshRate : nil,
            scaleFactor: scale,
            isMirrored: CGDisplayIsInMirrorSet(displayID) != 0
        )
    }

    /// The panel's own mode, which differs from the active mode when the display is scaled.
    private static func nativeMode(of displayID: CGDirectDisplayID) -> CGDisplayMode? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]
        return modes?.first { $0.ioFlags & nativeModeFlag != 0 }
    }

    /// CGDisplayScreenSize falls back to 72 DPI when EDID has no physical size. That invents sizes such as
    /// "31-inch" for projectors, TVs, and virtual displays, so those are dropped.
    private static func diagonalInches(of displayID: CGDirectDisplayID, pixelWidth: Int, pixelHeight: Int) -> Double? {
        let millimeters = CGDisplayScreenSize(displayID)
        guard millimeters.width > 0, millimeters.height > 0 else { return nil }

        // Apple's built-in panels always carry real sizes.
        if CGDisplayIsBuiltin(displayID) == 0 {
            let dpiX = Double(pixelWidth) / Double(millimeters.width / 25.4)
            let dpiY = Double(pixelHeight) / Double(millimeters.height / 25.4)
            let hasNoEDID = CGDisplayVendorNumber(displayID) == 0 && CGDisplayModelNumber(displayID) == 0
            if hasNoEDID || ((69...75).contains(dpiX) && (69...75).contains(dpiY)) {
                return nil
            }
        }
        return Double((millimeters.width * millimeters.width + millimeters.height * millimeters.height).squareRoot() / 25.4)
    }

    private static func tooltip(for display: DisplaySnapshot) -> String {
        var lines = [display.name]
        lines.append("\(label("display.resolution", "Resolution:")) \(resolution(display.nativeWidth, display.nativeHeight))")
        if (display.logicalWidth, display.logicalHeight) != (display.nativeWidth, display.nativeHeight) {
            lines.append("\(label("display.looks_like", "Looks like:")) \(resolution(display.logicalWidth, display.logicalHeight))")
        }
        if let inches = display.diagonalInches {
            let value = String(format: label("display.inch_format", "%@-inch"), inchText(inches))
            lines.append("\(label("display.size", "Size:")) \(value)")
        }
        if let hz = display.refreshRate {
            lines.append("\(label("display.refresh_rate", "Refresh Rate:")) \(String(format: "%g Hz", hz))")
        }
        let yesNo = display.isBuiltIn ? label("display.yes", "Yes") : label("display.no", "No")
        lines.append("\(label("display.built_in", "Built-In:")) \(yesNo)")
        if display.scaleFactor != 1 {
            lines.append("\(label("display.scale", "Scale:")) \(String(format: "%gx", display.scaleFactor))")
        }
        return lines.joined(separator: "\n")
    }

    private static func oriented(_ width: Int, _ height: Int, rotated: Bool) -> (width: Int, height: Int) {
        rotated ? (height, width) : (width, height)
    }

    private static func resolution(_ width: Int, _ height: Int) -> String {
        "\(width) × \(height)"
    }

    /// One decimal place, with a trailing ".0" dropped: 13.6, 27.
    private static func inchText(_ inches: Double) -> String {
        let text = String(format: "%.1f", inches)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    private static func label(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, value: fallback, comment: "")
    }
}
