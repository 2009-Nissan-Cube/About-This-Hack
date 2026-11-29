import AppKit
import SwiftUI

struct StorageView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(NSLocalizedString("storage.button.settings", value: "Storage Settings…", comment: ""), action: openStorageSettings)
                .controlSize(.small)
                .padding(.top, 10)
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

    @ViewBuilder
    private var content: some View {
        if viewModel.volumes.count > 1 {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 12) {
                    ForEach(viewModel.volumes) { volume in
                        SurfaceCard(padding: 16) {
                            VolumeCard(volume: volume, osName: viewModel.overview.osName, logoSize: 68)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 12) {
                ForEach(viewModel.volumes) { volume in
                    SurfaceCard(padding: 20) {
                        VolumeCard(volume: volume, osName: viewModel.overview.osName, logoSize: 88)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func openStorageSettings() {
        openSystemSettingsPane(
            venturaURL: "x-apple.systempreferences:com.apple.settings.Storage",
            legacyURLs: ["x-apple.systempreferences:com.apple.preferences.storage"],
            fallbackFilePaths: ["/System/Library/CoreServices/Applications/Storage Management.app"]
        )
    }
}

private struct VolumeCard: View {
    let volume: VolumeSnapshot
    let osName: String
    let logoSize: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            Image(nsImage: storageImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: logoSize, height: logoSize)
                .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(volume.name)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(volume.name)

                    Spacer(minLength: 8)

                    Text("\(mediumText) · \(volume.localizedLocation)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                capacityBar

                legend

                SpecTable(rows: rows) { row in
                    SpecValue(row: row)
                        .contextMenu { copyMenuItem(row.value) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Custom capsule bar. Unlike an AppKit ProgressView, it keeps its color when the window is unfocused.
    private var capacityBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(barGradient)
                    .frame(width: proxy.size.width * percentUsed)
                Capsule().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
        }
        .frame(height: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("storage.label.capacity", comment: "Storage capacity label"))
        .accessibilityValue("\(Int(round(percentUsed * 100)))%")
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(barColor)
                .frame(width: 7, height: 7)
            Text(String(format: NSLocalizedString("storage.used_format", value: "%@ used", comment: ""), usedText))
                .foregroundColor(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Circle()
                .fill(Color.primary.opacity(0.16))
                .frame(width: 7, height: 7)
            Text(availableLegendText)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .font(.system(size: 11))
    }

    private var rows: [SpecRow] {
        [
            SpecRow(id: "kind", title: L("storage.label.kind", comment: "Storage kind label"), value: mediumText),
            SpecRow(id: "connection", title: L("storage.label.connection", comment: "Storage connection label"),
                    value: volume.localizedLocation),
            SpecRow(id: "capacity", title: L("storage.label.capacity", comment: "Storage capacity label"), value: totalText)
        ]
    }

    private var mediumText: String {
        switch volume.mediumType {
        case .ssd: return "SSD"
        case .hdd: return "HDD"
        case .unknown: return L("storage.unknown_medium", comment: "Drive when the medium type is unknown")
        }
    }

    private var totalText: String {
        guard volume.totalBytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: volume.totalBytes, countStyle: .file)
    }

    private var availableLegendText: String {
        guard volume.totalBytes > 0 else { return "—" }
        let available = ByteCountFormatter.string(fromByteCount: volume.availableBytes, countStyle: .file)
        return "\(available) \(L("storage.available", comment: "Available storage suffix"))"
    }

    private var usedText: String {
        ByteCountFormatter.string(fromByteCount: volume.usedBytes, countStyle: .file)
    }

    private var percentUsed: Double {
        guard volume.totalBytes > 0 else { return 0 }
        return min(max(Double(volume.usedBytes) / Double(volume.totalBytes), 0), 1)
    }

    private var barColor: Color {
        if percentUsed > 0.9 { return .red }
        if percentUsed > 0.8 { return .orange }
        return .accentColor
    }

    private var barGradient: LinearGradient {
        LinearGradient(colors: [barColor, barColor.opacity(0.82)], startPoint: .leading, endPoint: .trailing)
    }

    /// Release-specific medium art, falling back to the bare medium, then to the Finder icon.
    private var storageImage: NSImage {
        guard let medium = volume.assetMediumKey else {
            return NSWorkspace.shared.icon(forFile: volume.url.path)
        }
        return namedImage("\(osName) \(volume.locationKey) \(medium)", fallback: medium)
    }
}
