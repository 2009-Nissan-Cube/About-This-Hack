import Foundation
import IOKit

final class HCSerialNumber: @unchecked Sendable {
    static let shared = HCSerialNumber()

    private let serialNumber: String
    private let hardwareUUID: String?
    /// Firmware and board lines for the tooltip. None of them identify this machine.
    private let firmwareLines: [String]

    private init() {
        let platform = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if platform != 0 { IOObjectRelease(platform) } }

        serialNumber = registryString(platform, kIOPlatformSerialNumberKey)
            ?? NSLocalizedString("serial.unavailable", comment: "Shown when the serial number cannot be read")
        hardwareUUID = registryString(platform, kIOPlatformUUIDKey)

        var lines: [String] = []
        if HCCPU.isAppleSilicon {
            if let system = registryString(path: "IODeviceTree:/chosen", "system-firmware-version") {
                lines.append("System Firmware Version: \(Self.stripBootPrefix(system))")
            }
            if let loader = registryString(path: "IODeviceTree:/chosen", "firmware-version") {
                lines.append("OS Loader Version: \(Self.stripBootPrefix(loader))")
            }
        } else {
            if let rom = registryString(path: "IODeviceTree:/rom", "version") {
                lines.append("System Firmware Version: \(rom)")
            }
            if let board = registryString(platform, "board-id") {
                lines.append("Board-ID: \(board)")
            }
        }
        firmwareLines = lines
    }

    /// "iBoot-11881.1.2" -> "11881.1.2"
    private static func stripBootPrefix(_ value: String) -> String {
        for prefix in ["iBoot-", "mBoot-"] where value.hasPrefix(prefix) {
            return String(value.dropFirst(prefix.count))
        }
        return value
    }

    /// The serial number, or a localized "Unavailable" when the platform does not report one.
    func getSerialNumber() -> String {
        serialNumber
    }

    /// Firmware and board details, plus the Hardware UUID unless `hideSensitive` is true.
    func getSerialNumberInfo(hideSensitive: Bool = false) -> String {
        var lines = firmwareLines
        if !hideSensitive, let hardwareUUID {
            lines.append("Hardware UUID: \(hardwareUUID)")
        }
        return lines.joined(separator: "\n")
    }

    /// Kept for existing callers; prefer `getSerialNumberInfo(hideSensitive:)`.
    func getHardwareInfo() -> String {
        getSerialNumberInfo()
    }
}
