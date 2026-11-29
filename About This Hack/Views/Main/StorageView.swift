import AppKit
import SwiftUI

struct StorageView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            volumesContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            MainFooter()
                .padding(.bottom, 12)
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
    private var volumesContent: some View {
        if viewModel.volumes.count > 1 {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.volumes.enumerated()), id: \.element.id) { index, volume in
                        if index > 0 {
                            Divider().padding(.horizontal, 24)
                        }
                        VolumeRow(
                            volume: volume,
                            osName: viewModel.overview.osName,
                            showManageButton: index == 0,
                            showMetadataStrip: false
                        )
                        .padding(.horizontal, 24)
                        .padding(.vertical, 16)
                    }
                }
            }
            .padding(.top, 6)
        } else if let volume = viewModel.volumes.first {
            SurfaceCard(padding: 18) {
                VolumeRow(
                    volume: volume,
                    osName: viewModel.overview.osName,
                    showManageButton: true,
                    showMetadataStrip: true
                )
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    static func openStorageSettings() {
        openSystemSettingsPane(
            venturaURL: "x-apple.systempreferences:com.apple.settings.Storage",
            legacyURLs: ["x-apple.systempreferences:com.apple.preferences.storage"],
            fallbackFilePaths: ["/System/Library/CoreServices/Applications/Storage Management.app"]
        )
    }
}

/// Classic About This Mac horizontal storage panel with optional 3-column hardware metadata footer
/// so a single startup disk fills the 580×322 canvas purposefully without empty voids.
private struct VolumeRow: View {
    let volume: VolumeSnapshot
    let osName: String
    let showManageButton: Bool
    let showMetadataStrip: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 20) {
                VStack(spacing: 5) {
                    Image(nsImage: storageImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 72, height: 72)
                        .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
                        .accessibilityHidden(true)

                    Text(volume.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(volume.name)

                    Text(totalText)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(width: 102)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(capacityHeadline)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 8)

                        if showManageButton {
                            Button(
                                NSLocalizedString("storage.button.settings", value: "Storage Settings…", comment: "Storage Settings button"),
                                action: StorageView.openStorageSettings
                            )
                            .controlSize(.small)
                        }
                    }

                    capacityBar

                    HStack(spacing: 6) {
                        Circle()
                            .fill(barColor)
                            .frame(width: 7, height: 7)
                        Text(usedLegendText)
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
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if showMetadataStrip {
                Divider()

                HStack(spacing: 0) {
                    metaCell(title: L("storage.label.kind", comment: "Storage kind label"), value: mediumText)
                    Divider().frame(height: 26)
                    metaCell(title: L("storage.label.connection", comment: "Storage connection label"), value: volume.localizedLocation)
                    Divider().frame(height: 26)
                    metaCell(title: L("storage.label.capacity", comment: "Storage capacity label"), value: interfaceOrCapacity)
                }
            }
        }
    }

    private func metaCell(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
        .contextMenu { copyMenuItem(value) }
    }

    /// Rounded macOS-style storage bar that stays vibrant even when the window is unfocused.
    private var capacityBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(barGradient)
                    .frame(width: max(proxy.size.width * percentUsed, percentUsed > 0 ? 6 : 0))
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
        }
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("storage.label.capacity", comment: "Storage capacity label"))
        .accessibilityValue("\(Int(round(percentUsed * 100)))%")
    }

    private var mediumText: String {
        switch volume.mediumType {
        case .ssd: return "SSD"
        case .hdd: return "HDD"
        case .unknown: return L("storage.unknown_medium", comment: "Drive when the medium type is unknown")
        }
    }

    private var interfaceOrCapacity: String {
        if !volume.protocolName.isEmpty {
            return "\(totalText) (\(volume.protocolName))"
        }
        return totalText
    }

    private var totalText: String {
        guard volume.totalBytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: volume.totalBytes, countStyle: .file)
    }

    private var capacityHeadline: String {
        guard volume.totalBytes > 0 else { return "—" }
        let available = ByteCountFormatter.string(fromByteCount: volume.availableBytes, countStyle: .file)
        return String(format: L("storage.capacity_available_format", comment: "Capacity and available space"), totalText, available)
    }

    private var usedLegendText: String {
        let used = ByteCountFormatter.string(fromByteCount: volume.usedBytes, countStyle: .file)
        let pct = Int(round(percentUsed * 100))
        return "\(String(format: NSLocalizedString("storage.used_format", value: "%@ used", comment: ""), used)) (\(pct)%)"
    }

    private var availableLegendText: String {
        guard volume.totalBytes > 0 else { return "—" }
        let available = ByteCountFormatter.string(fromByteCount: volume.availableBytes, countStyle: .file)
        return "\(available) \(L("storage.available", comment: "Available storage suffix"))"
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
        LinearGradient(colors: [barColor, barColor.opacity(0.84)], startPoint: .leading, endPoint: .trailing)
    }

    /// Release-specific medium art, falling back to the bare medium, then to the Finder icon.
    private var storageImage: NSImage {
        guard let medium = volume.assetMediumKey else {
            return NSWorkspace.shared.icon(forFile: volume.url.path)
        }
        return namedImage("\(osName) \(volume.locationKey) \(medium)", fallback: medium)
    }
}
