//
//  HardwareCollector.swift
//  HardwareCollector
//

import Foundation

/// Warms the native hardware probes off the main thread at launch, before any window is built.
/// `system_profiler` runs only when Metal and the IOKit PCI scan both find no GPU.
final class HardwareCollector: @unchecked Sendable {
    static let shared = HardwareCollector()
    private init() {}

    /// Posted on the main thread once the background probes finish.
    static let dataDidLoadNotification = Notification.Name("HardwareCollectorDataDidLoad")

    private let lock = NSLock()
    private var started = false

    /// Legacy. `SPHardwareDataType` is no longer spawned; native IOKit and sysctl probes replace it.
    var hardwareData: String? { nil }

    /// Legacy. `SPMemoryDataType` is no longer spawned; native sysctl probes replace it.
    var memoryData: String? { nil }

    /// Legacy. GPU profiler output is ingested by `HCGPU` directly and never stored here.
    var displaysData: String? { nil }

    /// Starts the launch probes once. Call from `applicationWillFinishLaunching`, before the window exists.
    func loadInBackground() {
        lock.lock()
        let alreadyStarted = started
        started = true
        lock.unlock()
        guard !alreadyStarted else { return }

        let group = DispatchGroup()
        let background = DispatchQueue.global(qos: .userInitiated)

        group.enter()
        background.async {
            _ = HCStartupDisk.shared.readStartupSnapshot()
            _ = HCStartupDisk.shared.readMountedLocalVolumes()
            group.leave()
        }

        group.enter()
        background.async {
            _ = HCGPU.shared.getGPU()
            if HCGPU.shared.needsProfilerFallback {
                let result = executeProcess(
                    executableURL: URL(fileURLWithPath: "/usr/sbin/system_profiler"),
                    arguments: ["-json", "-timeout", "15", "SPDisplaysDataType"],
                    timeout: 20
                )
                if result.succeeded {
                    HCGPU.shared.ingestProfilerJSON(Data(result.stdout.utf8))
                } else {
                    ATHLogger.warning("system_profiler SPDisplaysDataType failed with status \(result.terminationStatus)",
                                      category: .hardware, privateDetail: result.stderr)
                }
            }
            group.leave()
        }

        group.notify(queue: .main) {
            ATHLogger.info("Hardware data loaded", category: .system)
            NotificationCenter.default.post(name: Self.dataDidLoadNotification, object: nil)
        }
    }
}
