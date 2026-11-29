import AppKit
import Combine

/// Saved preference keys for the Main window.
enum MainPreferences {
    static let selectedTab = "selectedTab"
    static let hideSerial = "hideSerial"
}

/// Everything the Overview tab shows. Built off the main thread, and tooltips are already trimmed.
struct OverviewSnapshot: Equatable, Sendable {
    var osName = ""
    var osPrefix = ""
    var osVersionString = ""
    var osBuildTooltip = ""
    var osImageName = ""
    var macModelTitle = ""
    var macModelTooltip = ""
    var cpu = ""
    var cpuTooltip = ""
    var memory = ""
    var memoryTooltip = ""
    var memoryTooltipRedacted = ""
    var startupDisk = ""
    var startupDiskTooltip = ""
    var displaySummary = ""
    var displayTooltip = ""
    var graphics = ""
    var graphicsTooltip = ""
    var serialNumber = ""
    var serialTooltip = ""
    var serialTooltipRedacted = ""
    var bootloader = ""
    var bootloaderTooltip = ""
    /// Selects the iMac artwork for built-in displays.
    var isIMac = false
}

extension OverviewSnapshot {
    /// Reads every Overview collector. Call off the main thread, since the collectors cache their results.
    static func make() -> OverviewSnapshot {
        let version = HCVersion.shared
        let model = HCMacModel.shared
        let cpu = HCCPU.shared
        let memory = HCRAM.shared
        let disk = HCStartupDisk.shared
        let serial = HCSerialNumber.shared
        let modelLine = "\(model.macName) - \(model.modelIdentifier)"

        return OverviewSnapshot(
            osName: version.osName,
            osPrefix: version.osPrefix,
            osVersionString: String(format: L("overview.version_format", comment: "Version format"), version.osNumber, version.osBuildNumber),
            osBuildTooltip: trimmedTooltip(version.getOSBuildInfo()),
            osImageName: version.getOSImageName(),
            macModelTitle: modelLine.count > 60 ? model.macName : modelLine,
            macModelTooltip: trimmedTooltip("\(modelLine)\n\(HCGPU.shared.getGPUInfo())"),
            cpu: cpu.getCPU(),
            cpuTooltip: trimmedTooltip(cpu.getCPU() + "\n" + cpu.getCPUInfo()),
            memory: memory.getRam(),
            memoryTooltip: trimmedTooltip(memory.getMemInfo()),
            memoryTooltipRedacted: trimmedTooltip(memory.getMemInfo(hideSensitive: true)),
            startupDisk: disk.getStartupDisk(),
            startupDiskTooltip: trimmedTooltip(disk.getStartupDiskInfo()),
            displaySummary: HCDisplay.shared.getDisp(),
            displayTooltip: trimmedTooltip(HCDisplay.shared.getDispInfo()),
            graphics: HCGPU.shared.getGPU(),
            graphicsTooltip: trimmedTooltip(HCGPU.shared.getGPUInfo()),
            serialNumber: serial.getSerialNumber(),
            serialTooltip: trimmedTooltip(serial.getSerialNumberInfo()),
            serialTooltipRedacted: trimmedTooltip(serial.getSerialNumberInfo(hideSensitive: true)),
            bootloader: HCBootloader.shared.getBootloader(),
            // HCBootloader has no detail source beyond its name, so the tooltip repeats it.
            bootloaderTooltip: HCBootloader.shared.getBootloader(),
            isIMac: model.modelIdentifier.hasPrefix("iMac")
        )
    }
}

/// Owns the Main window's state. Collectors run off the main thread, and SwiftUI bodies only read the
/// published snapshots below.
@MainActor
final class MainViewModel: ObservableObject {
    enum Tab: Int, CaseIterable {
        case overview = 0
        case displays = 1
        case storage = 2
        case support = 3

        var titleKey: String {
            switch self {
            case .overview: return "segment.title.overview"
            case .displays: return "segment.title.displays"
            case .storage: return "segment.title.storage"
            case .support: return "segment.title.support"
            }
        }
    }

    /// Persisted. `-selectedTab N` on the command line launches straight to a tab.
    @Published var selectedTab: Int {
        didSet { UserDefaults.standard.set(selectedTab, forKey: MainPreferences.selectedTab) }
    }
    @Published private(set) var overview = OverviewSnapshot()
    @Published private(set) var displays: [DisplaySnapshot] = []
    @Published private(set) var volumes: [VolumeSnapshot] = []
    /// The custom logo when one is set, otherwise the release artwork.
    @Published private(set) var logo = NSImage()

    /// Cancelled automatically with the view model.
    private var observers = Set<AnyCancellable>()
    private var displayRefresh: Task<Void, Never>?

    init() {
        selectedTab = Self.clampedTab(UserDefaults.standard.integer(forKey: MainPreferences.selectedTab))
        observeSystemChanges()
        refreshOverview()
        refreshLogo()
        refreshStorageInBackground()
        refreshDisplays()
    }

    /// Selects a tab by index.
    func changeView(new: Int) {
        selectedTab = Self.clampedTab(new)
    }

    /// Plain-text spec summary for Copy System Info. Reads only the published snapshot, never a collector.
    func formattedSystemSummary(hideSerial: Bool = UserDefaults.standard.bool(forKey: MainPreferences.hideSerial)) -> String {
        let s = overview
        var lines = [
            "\(s.osPrefix) \(s.osName) \(s.osVersionString)",
            s.macModelTitle,
            "\(L("overview.label.processor", comment: "Processor label")): \(s.cpu)",
            "\(L("overview.label.memory", comment: "Memory label")): \(s.memory)",
            "\(L("overview.label.startup_disk", comment: "Startup Disk label")): \(s.startupDisk)",
            "\(L("overview.label.display", comment: "Display label")): \(s.displaySummary)",
            "\(L("overview.label.graphics", comment: "Graphics label")): \(s.graphics)"
        ]
        if !hideSerial {
            lines.append("\(L("overview.label.serial_number", comment: "Serial Number label")): \(s.serialNumber)")
        }
        lines.append("\(L("overview.label.bootloader", comment: "Bootloader label")): \(s.bootloader)")
        return lines.joined(separator: "\n")
    }

    /// Re-reads the Overview collectors in the background.
    func refreshOverview() {
        Task.detached(priority: .utility) { [weak self] in
            let snapshot = OverviewSnapshot.make()
            await self?.applyOverview(snapshot)
        }
    }

    /// Re-reads mounted volumes and the startup disk in the background. Used on activation, on mount
    /// changes, and every 30 seconds while the Storage tab is visible.
    func refreshStorageInBackground() {
        Task.detached(priority: .utility) { [weak self] in
            HCStartupDisk.shared.invalidate()
            let volumes = HCStartupDisk.shared.readMountedLocalVolumes()
            let startupName = HCStartupDisk.shared.getStartupDisk()
            let startupInfo = trimmedTooltip(HCStartupDisk.shared.getStartupDiskInfo())
            await self?.applyStorage(volumes: volumes, startupName: startupName, startupInfo: startupInfo)
        }
    }

    /// Reloads the custom logo as a downsampled thumbnail, or the release artwork when there is none.
    func refreshLogo() {
        Task.detached(priority: .utility) { [weak self] in
            let custom = Unchecked(value: CustomLogoStore.loadDisplayImage(maxPixelSize: 320))
            let osImageName = HCVersion.shared.getOSImageName()
            await self?.applyLogo(custom.value, osImageName: osImageName)
        }
    }

    private static func clampedTab(_ index: Int) -> Int {
        min(max(index, 0), Tab.allCases.count - 1)
    }

    private func observeSystemChanges() {
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        observe(HardwareCollector.dataDidLoadNotification, on: center) { $0.refreshOverview() }
        observe(HCGPU.gpusDidChangeNotification, on: center) { $0.refreshOverview() }
        observe(NSApplication.didChangeScreenParametersNotification, on: center) { $0.scheduleDisplayRefresh() }
        observe(NSApplication.didBecomeActiveNotification, on: center) { $0.refreshStorageInBackground() }
        observe(NSWorkspace.didMountNotification, on: workspace) { $0.refreshStorageInBackground() }
        observe(NSWorkspace.didUnmountNotification, on: workspace) { $0.refreshStorageInBackground() }
        observe(.customLogoDidChange, on: center) { $0.refreshLogo() }
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter,
                         _ action: @escaping @MainActor @Sendable (MainViewModel) -> Void) {
        center.publisher(for: name)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    action(self)
                }
            }
            .store(in: &observers)
    }

    /// Debounced: screen changes arrive in bursts while a display is connected or rearranged.
    private func scheduleDisplayRefresh() {
        displayRefresh?.cancel()
        displayRefresh = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            self?.refreshDisplays()
        }
    }

    /// Screen APIs require the main thread, so displays are read here. Only the display fields of
    /// the overview change.
    private func refreshDisplays() {
        HCDisplay.shared.invalidate()
        displays = HCDisplay.shared.getDisplaySnapshots()
        var updated = overview
        updated.displaySummary = HCDisplay.shared.getDisp()
        updated.displayTooltip = trimmedTooltip(HCDisplay.shared.getDispInfo())
        applyOverview(updated)
    }

    private func applyOverview(_ next: OverviewSnapshot) {
        if next != overview {
            overview = next
        }
    }

    private func applyStorage(volumes next: [VolumeSnapshot], startupName: String, startupInfo: String) {
        if next != volumes {
            volumes = next
        }
        var updated = overview
        updated.startupDisk = startupName
        updated.startupDiskTooltip = startupInfo
        applyOverview(updated)
    }

    private func applyLogo(_ custom: NSImage?, osImageName: String) {
        logo = custom ?? namedImage(osImageName, fallback: "Unknown")
    }
}

/// Carries an AppKit object across the detached load. The image is created off the main thread and
/// is only used on the main thread afterward.
private struct Unchecked<T>: @unchecked Sendable {
    let value: T
}
