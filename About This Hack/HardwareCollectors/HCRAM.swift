import Foundation
import IOKit

final class HCRAM: @unchecked Sendable {
    static let shared = HCRAM()

    /// Memory type, speed, and DIMM vendor. Any field is nil when it cannot be read.
    struct Info: Sendable {
        var type: String?
        var speed: String?
        var vendor: String?
    }

    /// Values that SMBIOS tables and profiler output use for empty or fake slots.
    private static let placeholders: Set<String> = ["", "-", "other", "unknown", "dram", "empty", "0 mhz", "not specified"]

    /// SMBIOS Type 17 "Memory Type" codes that a DIMM can report today.
    private static let smbiosMemoryTypes: [UInt8: String] = [
        0x12: "DDR", 0x13: "DDR2", 0x18: "DDR3", 0x1A: "DDR4", 0x22: "DDR5",
        0x1B: "LPDDR", 0x1C: "LPDDR2", 0x1D: "LPDDR3", 0x1E: "LPDDR4", 0x23: "LPDDR5",
    ]

    private let total: String
    /// Read at launch: the device tree on Apple silicon, SMBIOS on Intel.
    private let native: Info?
    private let lock = NSLock()
    /// Filled from `system_profiler` only when the native probes find no memory type.
    private var profiled: Info?

    private init() {
        total = ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
        native = Self.nativeInfo()
        if native == nil {
            loadProfilerInfo()
        }
    }

    /// e.g. "48 GB LPDDR5" or "16 GB 2667 MHz DDR4". Empty parts are left out.
    func getRam() -> String {
        Self.summary(total: total, info: currentInfo())
    }

    /// Tooltip with the total, type, speed, and DIMM vendor. `hideSensitive` leaves the vendor out.
    func getMemInfo(hideSensitive: Bool = false) -> String {
        let info = currentInfo()
        let vendor = hideSensitive ? nil : info.vendor.map { "Vendor: \($0)" }
        return [Self.summary(total: total, info: info), vendor].compactMap { $0 }.joined(separator: "\n")
    }

    private static func summary(total: String, info: Info) -> String {
        [total, info.speed, info.type].compactMap { $0 }.joined(separator: " ")
    }

    private func currentInfo() -> Info {
        if let native {
            return native
        }
        lock.lock()
        defer { lock.unlock() }
        return profiled ?? Info()
    }

    private static func nativeInfo() -> Info? {
        if HCCPU.isAppleSilicon {
            guard let type = clean(registryString(path: "IODeviceTree:/chosen", "dram-type")) else {
                return nil
            }
            return Info(type: type, speed: nil, vendor: clean(registryString(path: "IODeviceTree:/chosen", "dram-vendor")))
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMBIOS"))
        defer { if service != 0 { IOObjectRelease(service) } }
        guard service != 0,
              let table = IORegistryEntryCreateCFProperty(service, "SMBIOS" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data else {
            return nil
        }
        return parseSMBIOS([UInt8](table))
    }

    /// Reads the first populated Type 17 (Memory Device) record from an SMBIOS table.
    static func parseSMBIOS(_ bytes: [UInt8]) -> Info? {
        var offset = 0
        while offset + 4 <= bytes.count {
            let type = bytes[offset]
            let length = Int(bytes[offset + 1])
            // Type 127 is the end-of-table marker.
            guard length >= 4, offset + length <= bytes.count, type != 127 else {
                break
            }
            if type == 17, length >= 0x17, let info = memoryDevice(bytes, offset, length) {
                return info
            }
            // Skip the formatted area, then the string set, which ends with an empty string (a double NUL).
            var end = offset + length
            while end + 1 < bytes.count, !(bytes[end] == 0 && bytes[end + 1] == 0) {
                end += 1
            }
            offset = end + 2
        }
        return nil
    }

    private static func memoryDevice(_ bytes: [UInt8], _ start: Int, _ length: Int) -> Info? {
        // Size 0 is an empty slot.
        guard word(bytes, start + 0x0C) != 0,
              let type = smbiosMemoryTypes[bytes[start + 0x12]] else {
            return nil
        }
        // Speed is in MT/s. 0xFFFF means the 32-bit extended speed at 0x54 applies.
        var mhz = word(bytes, start + 0x15)
        if mhz == 0xFFFF, length >= 0x58 {
            mhz = dword(bytes, start + 0x54)
        }
        return Info(
            type: type,
            speed: mhz > 0 ? clean("\(mhz) MHz") : nil,
            vendor: clean(smbiosString(bytes, index: Int(bytes[start + 0x17]), from: start + length))
        )
    }

    /// SMBIOS string number `index` (1-based) from the string set that starts at `start`.
    private static func smbiosString(_ bytes: [UInt8], index: Int, from start: Int) -> String? {
        guard index > 0 else {
            return nil
        }
        var position = start
        for _ in 1..<index {
            guard let nul = bytes[position...].firstIndex(of: 0) else {
                return nil
            }
            position = nul + 1
        }
        guard position < bytes.count, let end = bytes[position...].firstIndex(of: 0) else {
            return nil
        }
        return String(decoding: bytes[position..<end], as: UTF8.self)
    }

    private static func word(_ bytes: [UInt8], _ index: Int) -> Int {
        Int(bytes[index]) | Int(bytes[index + 1]) << 8
    }

    private static func dword(_ bytes: [UInt8], _ index: Int) -> Int {
        word(bytes, index) | word(bytes, index + 2) << 16
    }

    /// Reads the first DIMM entry with a usable type from `system_profiler -json SPMemoryDataType`.
    /// Its keys are fixed strings, unlike the localized text report.
    static func parseProfilerJSON(_ data: Data) -> Info? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        for item in memoryItems(in: root) {
            if let type = clean(item["dimm_type"] as? String) {
                return Info(
                    type: type,
                    speed: clean(item["dimm_speed"] as? String),
                    vendor: clean(item["dimm_manufacturer"] as? String)
                )
            }
        }
        return nil
    }

    private static func memoryItems(in value: Any) -> [[String: Any]] {
        if let dictionary = value as? [String: Any] {
            let own = dictionary["dimm_type"] == nil ? [] : [dictionary]
            return own + dictionary.values.flatMap { memoryItems(in: $0) }
        }
        if let array = value as? [Any] {
            return array.flatMap { memoryItems(in: $0) }
        }
        return []
    }

    /// Trims a value and drops it when it is empty or a placeholder.
    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !placeholders.contains(trimmed.lowercased()) else {
            return nil
        }
        return trimmed
    }

    /// Runs `system_profiler -json` in the background, at most once per model and memory size.
    private func loadProfilerInfo() {
        let key = "HCRAM.profilerInfo.\(getSysctlValueByKey(inputKey: "hw.model") ?? "unknown").\(ProcessInfo.processInfo.physicalMemory)"
        if let cached = UserDefaults.standard.dictionary(forKey: key) as? [String: String], let type = cached["type"]?.nilIfEmpty {
            profiled = Info(type: type, speed: cached["speed"]?.nilIfEmpty, vendor: cached["vendor"]?.nilIfEmpty)
            return
        }

        DispatchQueue.global(qos: .utility).async { [self] in
            let result = executeProcess(executableURL: URL(fileURLWithPath: "/usr/sbin/system_profiler"), arguments: ["-json", "SPMemoryDataType"])
            guard result.succeeded,
                  let info = Self.parseProfilerJSON(Data(result.stdout.utf8)),
                  let type = info.type else {
                return
            }

            UserDefaults.standard.set(
                ["type": type, "speed": info.speed ?? "", "vendor": info.vendor ?? ""],
                forKey: key
            )
            lock.lock()
            profiled = info
            lock.unlock()
            // Views already refresh on this notification when the profiler reports load, so reuse it.
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: HardwareCollector.dataDidLoadNotification, object: nil)
            }
        }
    }
}
