//
//  SystemFunctions.swift
//

import Cocoa
import Darwin
import IOKit

let thisApplicationVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

// Define RTLD_DEFAULT for symbol lookup (computed, so there is no mutable global)
var RTLD_DEFAULT: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: -2) }

let isAtLeastMacOS13 = ProcessInfo.processInfo.isOperatingSystemAtLeast(
    OperatingSystemVersion(majorVersion: 13, minorVersion: 0, patchVersion: 0)
)

func getSysctlValueByKey(inputKey sysctlKey: String) -> String? {
    var size = 0
    guard sysctlbyname(sysctlKey, nil, &size, nil, 0) == 0, size > 0 else {
        return nil
    }

    var value = [CChar](repeating: 0, count: size)
    guard sysctlbyname(sysctlKey, &value, &size, nil, 0) == 0 else {
        return nil
    }

    return String(cString: value)
}

func getSysctlIntByKey(_ sysctlKey: String) -> Int? {
    var value: Int64 = 0
    var size = MemoryLayout<Int64>.size
    guard sysctlbyname(sysctlKey, &value, &size, nil, 0) == 0 else {
        return nil
    }
    return size == MemoryLayout<Int32>.size ? Int(Int32(truncatingIfNeeded: value)) : Int(value)
}

/// Reads an I/O Registry property as a string, decoding NUL-terminated data and numbers.
func registryString(_ entry: io_registry_entry_t, _ key: String) -> String? {
    guard entry != 0,
          let value = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
        return nil
    }

    let string: String?
    switch value {
    case let text as String: string = text
    case let data as Data: string = String(data: data, encoding: .utf8)
    case let number as NSNumber: string = number.stringValue
    default: string = nil
    }

    return string?
        .replacingOccurrences(of: "\0", with: "")
        .trimmingCharacters(in: CharacterSet.controlCharacters.union(.whitespacesAndNewlines))
        .nilIfEmpty
}

/// Reads a string property from a registry path such as `IODeviceTree:/product`.
func registryString(path: String, _ key: String) -> String? {
    let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
    defer { if entry != 0 { IOObjectRelease(entry) } }
    return registryString(entry, key)
}

/// Reads a raw `Data` property from an I/O Registry entry.
func registryData(_ entry: io_registry_entry_t, _ key: String) -> Data? {
    guard entry != 0,
          let value = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
        return nil
    }
    return value as? Data
}

/// Reads a raw `Data` property from a registry path such as `IODeviceTree:/product`.
func registryData(path: String, _ key: String) -> Data? {
    let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
    defer { if entry != 0 { IOObjectRelease(entry) } }
    return registryData(entry, key)
}

/// Value of a `Key: value` line in `system_profiler` output.
func profilerValues(_ key: String, in report: String?) -> [String] {
    let prefix = key + ":"
    return (report ?? "")
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.hasPrefix(prefix) }
        .map { $0.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces) }
}

func numericVersionComponents(from version: String) -> [Int] {
    version
        .split(whereSeparator: { !$0.isNumber })
        .compactMap { Int($0) }
}

/// Splits `3.2.0-beta.1+build` into the core version and its pre-release identifiers (build metadata is dropped).
private func splitVersionPreRelease(_ version: String) -> (core: Substring, preRelease: Substring?) {
    let withoutBuild = version.prefix { $0 != "+" }
    guard let dash = withoutBuild.firstIndex(of: "-") else {
        return (withoutBuild, nil)
    }
    return (withoutBuild[..<dash], withoutBuild[withoutBuild.index(after: dash)...])
}

/// Semver pre-release precedence: dot-separated identifiers, numeric ones compared as numbers,
/// numeric ones sort before alphanumeric ones, and a longer list wins when all shared parts are equal.
private func comparePreReleaseIdentifiers(_ lhs: Substring, _ rhs: Substring) -> ComparisonResult {
    let lhsIDs = lhs.split(separator: ".", omittingEmptySubsequences: false)
    let rhsIDs = rhs.split(separator: ".", omittingEmptySubsequences: false)

    for (l, r) in zip(lhsIDs, rhsIDs) {
        switch (Int(l), Int(r)) {
        case let (lNum?, rNum?):
            if lNum != rNum { return lNum < rNum ? .orderedAscending : .orderedDescending }
        case (_?, nil):
            return .orderedAscending
        case (nil, _?):
            return .orderedDescending
        case (nil, nil):
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
    }

    if lhsIDs.count != rhsIDs.count {
        return lhsIDs.count < rhsIDs.count ? .orderedAscending : .orderedDescending
    }
    return .orderedSame
}

func compareVersionStrings(_ lhs: String, _ rhs: String) -> ComparisonResult {
    let lhsParts = splitVersionPreRelease(lhs)
    let rhsParts = splitVersionPreRelease(rhs)
    let lhsComponents = numericVersionComponents(from: String(lhsParts.core))
    let rhsComponents = numericVersionComponents(from: String(rhsParts.core))
    let maxCount = max(lhsComponents.count, rhsComponents.count)

    guard maxCount > 0 else {
        return lhs.compare(rhs, options: [.numeric, .caseInsensitive])
    }

    for index in 0..<maxCount {
        let lhsValue = index < lhsComponents.count ? lhsComponents[index] : 0
        let rhsValue = index < rhsComponents.count ? rhsComponents[index] : 0

        if lhsValue < rhsValue {
            return .orderedAscending
        }

        if lhsValue > rhsValue {
            return .orderedDescending
        }
    }

    // Equal cores: a final release outranks any pre-release of it (3.2.0-beta.1 < 3.2.0).
    switch (lhsParts.preRelease, rhsParts.preRelease) {
    case (nil, nil): return .orderedSame
    case (nil, _): return .orderedDescending
    case (_, nil): return .orderedAscending
    case let (l?, r?): return comparePreReleaseIdentifiers(l, r)
    }
}

func isVersion(_ lhs: String, atLeast rhs: String) -> Bool {
    compareVersionStrings(lhs, rhs) != .orderedAscending
}

@discardableResult
func openFirstAvailableURL(urlStrings: [String], fallbackFilePaths: [String] = []) -> Bool {
    for urlString in urlStrings {
        guard let url = URL(string: urlString) else {
            continue
        }

        if NSWorkspace.shared.open(url) {
            return true
        }
    }

    for path in fallbackFilePaths where FileManager.default.fileExists(atPath: path) {
        if NSWorkspace.shared.open(URL(fileURLWithPath: path)) {
            return true
        }
    }

    return false
}

/// Opens a System Settings pane. Ventura and later use the `x-apple.systempreferences` URL,
/// while Monterey uses the legacy `com.apple.preference.*` URLs.
/// Monterey's `NSWorkspace.open` returns true for unknown panes, so the URL must match the OS version.
@discardableResult
func openSystemSettingsPane(venturaURL: String, legacyURLs: [String], fallbackFilePaths: [String] = []) -> Bool {
    openFirstAvailableURL(urlStrings: isAtLeastMacOS13 ? [venturaURL] : legacyURLs, fallbackFilePaths: fallbackFilePaths)
}

/// Opens an app by bundle identifier, so moved apps (e.g. App Store under /System/Applications) still open.
@discardableResult
func openApplication(bundleIdentifier: String, fallbackFilePaths: [String] = []) -> Bool {
    if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
        return NSWorkspace.shared.open(appURL)
    }
    return openFirstAvailableURL(urlStrings: [], fallbackFilePaths: fallbackFilePaths)
}

extension Bundle {
    /// Application name shown under the application icon.
    var applicationName: String? {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
            object(forInfoDictionaryKey: "CFBundleName") as? String ??
            object(forInfoDictionaryKey: "CFBundleExecutable") as? String
    }
}
