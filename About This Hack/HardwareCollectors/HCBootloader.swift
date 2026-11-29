import Foundation
import IOKit

final class HCBootloader: @unchecked Sendable {
    static let shared = HCBootloader()

    /// Bootloader known from native sources; nil means "check the profiler report for Clover, else Apple UEFI".
    private let nativeBootloader: String?

    private init() {
        if HCCPU.isAppleSilicon {
            nativeBootloader = "Apple iBoot"
        } else {
            nativeBootloader = Self.intelBootloader()
        }
    }

    func getBootloader() -> String {
        if let nativeBootloader {
            return nativeBootloader
        }
        if let line = (HardwareCollector.shared.hardwareData ?? "")
            .components(separatedBy: .newlines)
            .first(where: { $0.localizedCaseInsensitiveContains("Clover") }) {
            let version = (line.split(separator: ":", maxSplits: 1).last.map(String.init) ?? "")
                .replacingOccurrences(of: "Clover", with: "", options: .caseInsensitive)
                .collapsingWhitespace
            return version.isEmpty ? "Clover" : "Clover \(version)"
        }
        return "Apple UEFI"
    }

    /// OpenCore's NVRAM version, then Clover's firmware vendor, then a VM. Nil means real Apple firmware.
    private static func intelBootloader() -> String? {
        if let version = registryString(path: "IODeviceTree:/options", InitGlobVar.nvramOpencoreVersion).flatMap(parseOpenCoreVersion) {
            return version
        }
        if isCloverFirmware() {
            return "Clover"
        }
        if getSysctlIntByKey("kern.hv_vmm_present") == 1 {
            return "Virtual Machine UEFI"
        }
        return nil
    }

    /// Clover sets the EFI `firmware-vendor` to "CLOVER", stored as UTF-16LE or UTF-8.
    private static func isCloverFirmware() -> Bool {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/efi")
        defer { if entry != 0 { IOObjectRelease(entry) } }
        guard entry != 0,
              let value = IORegistryEntryCreateCFProperty(entry, "firmware-vendor" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return false
        }

        let bytes = (value as? Data) ?? (value as? String).map { Data($0.utf8) }
        let utf16 = Data("CLOVER".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
        guard let bytes else {
            return false
        }
        return bytes.range(of: Data("CLOVER".utf8)) != nil || bytes.range(of: utf16) != nil
    }

    /// "REL-100-2024-04-01" -> "OpenCore 1.0.0 (Release)"
    /// Placeholder builds ("UNK-000-...") and malformed values without a version return plain "OpenCore".
    static func parseOpenCoreVersion(_ rawValue: String) -> String? {
        let components = rawValue.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        guard components.count >= 2 else {
            return nil
        }

        let buildType = String(components[0])
        let digits = String(components[1])
        guard buildType != "UNK", !digits.isEmpty, digits != "000" else {
            return "OpenCore"
        }

        let version = digits.count == 3 && digits.allSatisfy(\.isNumber)
            ? digits.map(String.init).joined(separator: ".")
            : digits
        let labels = ["REL": "Release", "DBG": "Debug", "NPT": "NOOPT"]
        let label = labels[buildType] ?? buildType
        return label.isEmpty ? "OpenCore \(version)" : "OpenCore \(version) (\(label))"
    }
}
