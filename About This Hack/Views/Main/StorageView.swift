import AppKit
import SwiftUI

struct StorageView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 14) {
            Text(L("storage.label.startup_disk", comment: "Startup Disk storage title"))
                .font(.system(size: 25, weight: .bold))

            if viewModel.volumes.count > 1 {
                ScrollView(.vertical, showsIndicators: true) {
                    volumeCards
                }
            } else {
                volumeCards
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            ATHLogger.info(NSLocalizedString("log.storage.init", comment: "Storage view initializing"), category: .ui)
        }
        // Re-reads free space every 30 seconds while this tab is visible. Cancelled when the tab goes away.
        .task {
            while !Task.isCancelled {
                viewModel.refreshStorageInBackground()
                try? await Task.sleep(nanoseconds: 30_000_000_000)
            }
        }
    }

    private var volumeCards: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(viewModel.volumes) { volume in
                VolumeCard(volume: volume, osName: viewModel.overview.osName)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct VolumeCard: View {
    let volume: VolumeSnapshot
    let osName: String

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(nsImage: storageImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text(volume.name)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(volume.name)

                SpecTable(rows: rows) { row in
                    SpecValue(row: row)
                        .contextMenu { copyMenuItem(row.value) }
                }

                ProgressView(value: percentUsed)
                    .tint(percentUsed > 0.9 ? Color.red : Color.accentColor)
                    .accessibilityLabel(L("storage.label.capacity", comment: "Storage capacity label"))
                    .accessibilityValue("\(Int(round(percentUsed * 100)))%")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rows: [SpecRow] {
        [
            SpecRow(id: "kind", title: L("storage.label.kind", comment: "Storage kind label"), value: mediumText),
            SpecRow(id: "connection", title: L("storage.label.connection", comment: "Storage connection label"),
                    value: volume.localizedLocation),
            SpecRow(id: "capacity", title: L("storage.label.capacity", comment: "Storage capacity label"), value: capacityText)
        ]
    }

    private var mediumText: String {
        switch volume.mediumType {
        case .ssd: return "SSD"
        case .hdd: return "HDD"
        case .unknown: return L("storage.unknown_medium", comment: "Drive when the medium type is unknown")
        }
    }

    private var capacityText: String {
        guard volume.totalBytes > 0 else { return "—" }
        return String(format: L("storage.capacity_available_format", comment: "Capacity and available space"),
                      ByteCountFormatter.string(fromByteCount: volume.totalBytes, countStyle: .file),
                      ByteCountFormatter.string(fromByteCount: volume.availableBytes, countStyle: .file))
    }

    private var percentUsed: Double {
        guard volume.totalBytes > 0 else { return 0 }
        return min(max(Double(volume.usedBytes) / Double(volume.totalBytes), 0), 1)
    }

    /// Release-specific medium art, falling back to the bare medium, then to the Finder icon.
    private var storageImage: NSImage {
        guard let medium = volume.assetMediumKey else {
            return NSWorkspace.shared.icon(forFile: volume.url.path)
        }
        return namedImage("\(osName) \(volume.locationKey) \(medium)", fallback: medium)
    }
}
