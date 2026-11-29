import AppKit
import SwiftUI

struct StorageView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.volumes.count > 1 {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.volumes.enumerated()), id: \.element.id) { index, volume in
                            if index > 0 {
                                Divider().padding(.horizontal, 28)
                            }
                            VolumeRow(
                                volume: volume,
                                osName: viewModel.overview.osName,
                                onManage: index == 0 ? openStorageSettings : nil
                            )
                            .padding(.horizontal, 28)
                            .padding(.vertical, 16)
                        }
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let volume = viewModel.volumes.first {
                VolumeRow(
                    volume: volume,
                    osName: viewModel.overview.osName,
                    onManage: openStorageSettings
                )
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }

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

    private func openStorageSettings() {
        openSystemSettingsPane(
            venturaURL: "x-apple.systempreferences:com.apple.settings.Storage",
            legacyURLs: ["x-apple.systempreferences:com.apple.preferences.storage"],
            fallbackFilePaths: ["/System/Library/CoreServices/Applications/Storage Management.app"]
        )
    }
}

/// Classic About This Mac horizontal storage row: drive icon + identity on the left,
/// availability headline, Manage button, and capacity bar on the right.
private struct VolumeRow: View {
    let volume: VolumeSnapshot
    let osName: String
    let onManage: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(spacing: 5) {
                Image(nsImage: storageImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 76, height: 76)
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
            .frame(width: 112)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(capacityHeadline)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 8)

                    if let onManage {
                        Button(
                            NSLocalizedString("storage.button.settings", value: "Storage Settings…", comment: "Storage Settings button"),
                            action: onManage
                        )
                        .controlSize(.small)
                    }
                }

                capacityBar

                HStack(spacing: 6) {
                    Circle()
                        .fill(barColor)
                        .frame(width: 7, height: 7)
                    Text(String(format: NSLocalizedString("storage.used_format", value: "%@ used", comment: ""), usedText))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text("\(mediumText) · \(volume.localizedLocation)")
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .font(.system(size: 11))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
        .frame(height: 18)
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

    private var totalText: String {
        guard volume.totalBytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: volume.totalBytes, countStyle: .file)
    }

    private var capacityHeadline: String {
        guard volume.totalBytes > 0 else { return "—" }
        let available = ByteCountFormatter.string(fromByteCount: volume.availableBytes, countStyle: .file)
        return String(format: L("storage.capacity_available_format", comment: "Capacity and available space"), totalText, available)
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
