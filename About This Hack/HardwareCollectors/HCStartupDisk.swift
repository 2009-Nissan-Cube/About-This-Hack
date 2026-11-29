import DiskArbitration
import Foundation
import IOKit

/// Physical medium. `.unknown` when IOKit and the bus don't say, never a guessed HDD.
enum StorageMediumType: String, Sendable {
    case ssd = "SSD"
    case hdd = "HDD"
    case unknown = "Unknown"
}

/// One mounted local volume with its device facts resolved.
struct VolumeSnapshot: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    let name: String
    let totalBytes: Int64
    let availableBytes: Int64
    let usedBytes: Int64
    let mediumType: StorageMediumType
    /// Non-localized: "Internal" or "External".
    let locationKey: String
    let localizedLocation: String
    let isInternal: Bool
    let isStartupDisk: Bool
    /// Bus/interconnect name such as "Apple Fabric", "PCI-Express", "SATA", "USB".
    let protocolName: String
    /// Non-localized asset key: "SSD" or "HDD". Nil when the medium is unknown.
    let assetMediumKey: String?
}

/// Startup and mounted volumes. Device facts are cached; capacity is re-read after `invalidate()`.
/// Every read is lock-protected, so any thread may call it.
final class HCStartupDisk: @unchecked Sendable {
    static let shared = HCStartupDisk()
    private init() {}

    private struct Capacity {
        let volumeName: String
        let totalBytes: Int64
        let availableBytes: Int64
    }

    private struct Device {
        let isInternal: Bool
        let protocolName: String
        let mediumType: StorageMediumType
    }

    private let volumeURL = URL(fileURLWithPath: "/", isDirectory: true)
    private let lock = NSLock()
    private var cachedCapacity: Capacity?
    private var cachedDevice: Device?

    private var capacity: Capacity {
        locked {
            if let cachedCapacity { return cachedCapacity }
            let computed = Self.readCapacity(at: volumeURL)
            cachedCapacity = computed
            return computed
        }
    }

    private var device: Device {
        locked {
            if let cachedDevice { return cachedDevice }
            let computed = Self.readDevice(at: volumeURL)
            cachedDevice = computed
            return computed
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func invalidate() {
        locked { cachedCapacity = nil }
    }

    var mediumType: StorageMediumType { device.mediumType }
    var isSolidState: Bool { mediumType == .ssd }
    var deviceProtocol: String { device.protocolName }
    var totalGB: Double { Double(capacity.totalBytes) / 1e9 }
    var availableGB: Double { Double(capacity.availableBytes) / 1e9 }
    var percentUsed: Double { totalGB > 0 ? 1 - availableGB / totalGB : 0 }

    /// Non-localized asset keys. Use these for image lookups, never for display text.
    var assetLocationKey: String { device.isInternal ? "Internal" : "External" }
    var assetMediumKey: String? { Self.assetMediumKey(for: mediumType) }
    /// Same value as `assetLocationKey`, kept for existing callers.
    var deviceLocation: String { assetLocationKey }

    /// Localized display labels.
    var localizedLocation: String { Self.locationLabel(isInternal: device.isInternal) }
    var localizedMedium: String { Self.mediumLabel(mediumType) }

    func getStartupDisk() -> String {
        capacity.volumeName
    }

    /// e.g. "2 TB (1.2 TB Available - 40.00%)"
    func getCapacityInfo() -> String {
        let current = capacity
        let freePercent = current.totalBytes > 0 ? Double(current.availableBytes) / Double(current.totalBytes) * 100 : 0
        let available = Self.formatBytes(current.availableBytes)
        return "\(Self.formatBytes(current.totalBytes)) (\(available) \(Self.label("storage.available", "Available")) - \(String(format: "%.2f%%", freePercent)))"
    }

    /// e.g. "Internal Apple Fabric SSD"
    func getDeviceInfo() -> String {
        let medium: String? = mediumType == .unknown ? nil : localizedMedium
        return [localizedLocation, deviceProtocol, medium].compactMap { $0 }.joined(separator: " ")
    }

    func getStartupDiskInfo() -> String {
        "\(getStartupDisk()) (\(getDeviceInfo()))\n\(getCapacityInfo())"
    }

    /// The startup volume. Safe off the main thread, and it warms the capacity and device caches.
    func readStartupSnapshot() -> VolumeSnapshot {
        Self.makeSnapshot(url: volumeURL, capacity: capacity, device: device, isStartupDisk: true)
    }

    /// Startup disk first, then local writable volumes.
    func readMountedLocalVolumes() -> [VolumeSnapshot] {
        let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeIsReadOnlyKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []

        var volumes = [readStartupSnapshot()]
        for url in urls where url.path != volumeURL.path && !url.path.hasPrefix("/System/Volumes/") {
            // The Data volume shares the startup container with "/", so it is skipped above.
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.volumeIsLocal == true, values.volumeIsReadOnly != true else { continue }
            volumes.append(Self.makeSnapshot(url: url, capacity: Self.readCapacity(at: url), device: Self.readDevice(at: url), isStartupDisk: false))
        }
        return volumes
    }

    private static func makeSnapshot(url: URL, capacity: Capacity, device: Device, isStartupDisk: Bool) -> VolumeSnapshot {
        VolumeSnapshot(
            id: url.path,
            url: url,
            name: capacity.volumeName,
            totalBytes: capacity.totalBytes,
            availableBytes: capacity.availableBytes,
            usedBytes: max(0, capacity.totalBytes - capacity.availableBytes),
            mediumType: device.mediumType,
            locationKey: device.isInternal ? "Internal" : "External",
            localizedLocation: locationLabel(isInternal: device.isInternal),
            isInternal: device.isInternal,
            isStartupDisk: isStartupDisk,
            protocolName: device.protocolName,
            assetMediumKey: assetMediumKey(for: device.mediumType)
        )
    }

    private static func readCapacity(at url: URL) -> Capacity {
        let values = try? url.resourceValues(forKeys: [
            .volumeNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey
        ])
        let important = values?.volumeAvailableCapacityForImportantUsage ?? 0
        return Capacity(
            volumeName: values?.volumeName?.nilIfEmpty ?? url.lastPathComponent,
            totalBytes: Int64(values?.volumeTotalCapacity ?? 0),
            availableBytes: important > 0 ? important : Int64(values?.volumeAvailableCapacity ?? 0)
        )
    }

    /// DiskArbitration and IOKit facts for the disk behind a volume.
    private static func readDevice(at url: URL) -> Device {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let description = DADiskCopyDescription(disk) as? [String: Any] else {
            return Device(isInternal: true, protocolName: "Unknown", mediumType: .unknown)
        }

        let media = DADiskCopyIOMedia(disk)
        defer { if media != 0 { IOObjectRelease(media) } }
        let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        let characteristics = IORegistryEntrySearchCFProperty(media, kIOServicePlane, "Device Characteristics" as CFString, kCFAllocatorDefault, options) as? [String: Any]
        let protocolName = (description[kDADiskDescriptionDeviceProtocolKey as String] as? String)?.nilIfEmpty ?? "Unknown"

        return Device(
            isInternal: description[kDADiskDescriptionDeviceInternalKey as String] as? Bool ?? true,
            protocolName: protocolName,
            mediumType: mediumType(medium: characteristics?["Medium Type"] as? String, protocolName: protocolName)
        )
    }

    /// IOKit's "Medium Type" wins. Without it, only buses that are always flash count as SSD.
    private static func mediumType(medium: String?, protocolName: String) -> StorageMediumType {
        switch medium?.lowercased() {
        case "solid state": return .ssd
        case "rotational": return .hdd
        default: break
        }
        let flashBuses: Set<String> = ["Apple Fabric", "PCI-Express", "NVMe"]
        return flashBuses.contains(protocolName) ? .ssd : .unknown
    }

    private static func assetMediumKey(for type: StorageMediumType) -> String? {
        type == .unknown ? nil : type.rawValue
    }

    private static func locationLabel(isInternal: Bool) -> String {
        isInternal ? label("storage.internal", "Internal") : label("storage.external", "External")
    }

    private static func mediumLabel(_ type: StorageMediumType) -> String {
        switch type {
        case .ssd: return "SSD"
        case .hdd: return "HDD"
        case .unknown: return label("storage.unknown_medium", "Drive")
        }
    }

    /// Locale-aware, and switches to TB at 1 TB ("2 TB", not "2000 GB").
    private static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private static func label(_ key: String, _ fallback: String) -> String {
        NSLocalizedString(key, value: fallback, comment: "")
    }
}
