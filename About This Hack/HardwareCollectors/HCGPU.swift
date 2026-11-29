import Foundation
import IOKit
import Metal

/// One GPU, as read from Metal, the IOKit PCI registry, or `system_profiler -json`.
struct GPUEntry: Sendable {
    let name: String
    /// Display-ready size, e.g. "8 GB". Empty when unknown or unified.
    let vram: String
    /// True when `vram` is Metal's working-set estimate rather than the GPU's own memory size.
    let vramIsEstimated: Bool
    let cores: Int?
    let metal: String
    let isLowPower: Bool
    let isRemovable: Bool
    let isHeadless: Bool
}

/// GPUs from Metal, then IOKit PCI display controllers, then an optional `system_profiler -json` fallback.
final class HCGPU: @unchecked Sendable {
    static let shared = HCGPU()

    /// Posted on the main thread when GPUs are added or removed, such as an eGPU being plugged in or out.
    static let gpusDidChangeNotification = Notification.Name("HCGPUsDidChange")

    private let lock = NSLock()
    private var cachedNativeGPUs: [GPUEntry]?
    private var profilerGPUs: [GPUEntry] = []
    /// Keeps the hotplug observer alive for the life of the app.
    private var deviceObserver: NSObject?

    private init() {
        // The device list is ignored here; scans run lazily on first read.
        let (_, observer) = MTLCopyAllDevicesWithObserver(handler: { [weak self] _, _ in
            self?.gpuTopologyChanged()
        })
        deviceObserver = observer
    }

    /// True only when neither Metal nor the IOKit PCI scan finds a GPU, the one case that needs `system_profiler`.
    var needsProfilerFallback: Bool {
        nativeGPUs.isEmpty
    }

    private var gpus: [GPUEntry] {
        let native = nativeGPUs
        return native.isEmpty ? locked { profilerGPUs } : native
    }

    /// Metal GPUs, or IOKit PCI display controllers when Metal sees none.
    private var nativeGPUs: [GPUEntry] {
        if let cached = locked({ cachedNativeGPUs }) { return cached }
        let metal = metalGPUs()
        let entries = metal.isEmpty ? pciGPUs() : metal
        locked { cachedNativeGPUs = entries }
        return entries
    }

    /// Feeds `system_profiler SPDisplaysDataType -json` output. Only used when the native scans find nothing.
    func ingestProfilerJSON(_ data: Data) {
        let entries = parseProfilerJSON(data)
        locked { profilerGPUs = entries }
        postChange()
    }

    /// Parses `system_profiler SPDisplaysDataType -json`. Uses stable JSON keys, so it works in every locale.
    func parseProfilerJSON(_ data: Data) -> [GPUEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPDisplaysDataType"] as? [[String: Any]] else { return [] }

        return items.compactMap { item -> GPUEntry? in
            guard let name = (item["sppci_model"] as? String)?.nilIfEmpty else { return nil }
            return GPUEntry(
                name: name,
                vram: item["spdisplays_vram"] as? String ?? "",
                vramIsEstimated: false,
                cores: (item["sppci_cores"] as? String).flatMap(Int.init) ?? Self.integer(item["sppci_cores"]),
                metal: Self.metalLabel(item["spdisplays_mtlgpufamilysupport"] as? String),
                isLowPower: false,
                isRemovable: false,
                isHeadless: false
            )
        }
    }

    private func gpuTopologyChanged() {
        locked { cachedNativeGPUs = nil }
        postChange()
    }

    private func postChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.gpusDidChangeNotification, object: self)
        }
    }

    /// High-performance internal GPUs first, then eGPUs, then integrated ones.
    /// MTLCopyAllDevices does not force a GPU switch on dual-GPU MacBook Pros.
    private func metalGPUs() -> [GPUEntry] {
        MTLCopyAllDevices().sorted { rank($0) < rank($1) }.map { device in
            let memory = device.hasUnifiedMemory ? (text: "", estimated: false) : dedicatedMemory(of: device)
            return GPUEntry(
                name: device.name,
                vram: memory.text,
                vramIsEstimated: memory.estimated,
                cores: registryInt("gpu-core-count", registryID: device.registryID),
                metal: metalVersion(of: device),
                isLowPower: device.isLowPower,
                isRemovable: device.isRemovable,
                isHeadless: device.isHeadless
            )
        }
    }

    private func rank(_ device: MTLDevice) -> Int {
        device.isLowPower ? 2 : (device.isRemovable ? 1 : 0)
    }

    private func metalVersion(of device: MTLDevice) -> String {
        if #available(macOS 26.0, *), device.supportsFamily(.metal4) {
            return "Metal 4"
        }
        if #available(macOS 13.0, *), device.supportsFamily(.metal3) {
            return "Metal 3"
        }
        return device.supportsFamily(.mac2) ? "Metal 2" : "Metal"
    }

    /// Exact VRAM from the registry when present. Otherwise Metal's working-set size, flagged as an estimate.
    private func dedicatedMemory(of device: MTLDevice) -> (text: String, estimated: Bool) {
        if let megabytes = registryInt("VRAM,totalMB", registryID: device.registryID), megabytes > 0 {
            return (Self.formatMegabytes(megabytes), false)
        }
        let bytes = device.recommendedMaxWorkingSetSize
        return bytes > 0 ? (Self.formatMegabytes(Int(bytes / 1_048_576)), true) : ("", false)
    }

    private func registryInt(_ key: String, registryID: UInt64) -> Int? {
        guard let matching = IORegistryEntryIDMatching(registryID) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        return Self.integer(IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault, options))
    }

    /// IOPCIDevice display controllers (class code 0x03xxxx). Finds GPUs on Hackintoshes where Metal sees nothing.
    private func pciGPUs() -> [GPUEntry] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPCIDevice"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var entries: [GPUEntry] = []
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            guard let classCode = Self.integer(Self.property("class-code", of: service)), classCode >> 16 == 0x03 else {
                continue
            }

            let vramMB = Self.integer(Self.property("VRAM,totalMB", of: service))
                ?? Self.integer(Self.property("VRAM,totalsize", of: service)).map { $0 / 1_048_576 }
                ?? Self.integer(Self.property("ATY,memsize", of: service)).map { $0 / 1_048_576 }
            let removable = (Self.integer(Self.property("IOPCITunnelled", of: service)) ?? 0) != 0

            entries.append(GPUEntry(
                name: Self.string(Self.property("model", of: service))?.nilIfEmpty ?? Self.label("gpu.unknown", "Unknown GPU"),
                vram: vramMB.flatMap { $0 > 0 ? Self.formatMegabytes($0) : nil } ?? "",
                vramIsEstimated: false,
                cores: nil,
                metal: "",
                isLowPower: false,
                // IOPCITunnelled is set for devices behind a Thunderbolt or external PCIe tunnel (eGPUs only).
                isRemovable: removable,
                isHeadless: false
            ))
        }
        return entries
    }

    private static func property(_ key: String, of service: io_object_t) -> Any? {
        IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault, 0)
    }

    /// Registry numbers arrive as `NSNumber`, or as little-endian `Data`.
    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let data = value as? Data, !data.isEmpty, data.count <= 8 {
            return data.reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        return nil
    }

    /// Registry strings arrive as `String`, or as NUL-terminated C strings in `Data`.
    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let data = value as? Data { return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self) }
        return nil
    }

    /// "spdisplays_metal3" -> "Metal 3". Anything else yields "".
    private static func metalLabel(_ raw: String?) -> String {
        guard let last = raw?.last, last.isNumber else { return "" }
        return "Metal \(last)"
    }

    private static func formatMegabytes(_ megabytes: Int) -> String {
        megabytes >= 1024
            ? String(format: "%g GB", (Double(megabytes) / 1024 * 10).rounded() / 10)
            : "\(megabytes) MB"
    }

    private static func label(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, value: fallback, comment: "")
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func summary(_ gpu: GPUEntry) -> String {
        let details = [
            gpu.vram.isEmpty ? "" : (gpu.vramIsEstimated ? "~" : "") + gpu.vram,
            gpu.cores.map { "\($0)-Core" } ?? "",
            gpu.metal,
            gpu.isHeadless ? Self.label("gpu.headless", "Headless: Yes").components(separatedBy: ":").first?.trimmingCharacters(in: .whitespaces) ?? "Headless" : ""
        ].filter { !$0.isEmpty }
        return details.isEmpty ? gpu.name : "\(gpu.name) (\(details.joined(separator: ", ")))"
    }

    /// e.g. "Apple M4 Pro (20-Core, Metal 4)" or "AMD Radeon Pro 5500M (8 GB, Metal 3)".
    func getGPU() -> String {
        gpus.first.map { summary($0) } ?? Self.label("gpu.unknown", "Unknown GPU")
    }

    func getGPUInfo() -> String {
        let blocks = gpus.map { gpu -> String in
            var lines = [gpu.name]
            if !gpu.vram.isEmpty {
                let vramLabel = gpu.vramIsEstimated
                    ? Self.label("gpu.vram_estimated", "VRAM (Estimated):")
                    : Self.label("gpu.vram", "VRAM:")
                lines.append("\(vramLabel) \(gpu.vram)")
            }
            if let cores = gpu.cores {
                lines.append("\(Self.label("gpu.cores", "Cores:")) \(cores)")
            }
            if !gpu.metal.isEmpty { lines.append("Metal: \(gpu.metal)") }
            if gpu.isLowPower { lines.append(Self.label("gpu.low_power", "Low Power: Yes")) }
            if gpu.isRemovable { lines.append(Self.label("gpu.removable", "Removable: Yes")) }
            if gpu.isHeadless { lines.append(Self.label("gpu.headless", "Headless: Yes")) }
            return lines.joined(separator: "\n")
        }
        return ([Self.label("gpu.graphics", "Graphics")] + blocks).joined(separator: "\n")
    }
}
