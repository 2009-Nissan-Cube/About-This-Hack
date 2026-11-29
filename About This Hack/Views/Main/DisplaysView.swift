import AppKit
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(L("displays.button.preferences", comment: "Display Preferences button"), action: openDisplayPreferences)
                .controlSize(.small)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            ATHLogger.info(NSLocalizedString("log.display_view.init", comment: "Display view initializing"), category: .ui)
        }
    }

    @ViewBuilder
    private var content: some View {
        let displays = viewModel.displays
        if displays.isEmpty {
            Text(L("displays.none", comment: "No displays message"))
                .font(.system(size: 13))
                .foregroundColor(.secondary)
        } else if displays.count > 3 {
            // Four or more displays scroll sideways so none are dropped.
            ScrollView(.horizontal, showsIndicators: true) {
                cardRow(displays)
                    .frame(maxHeight: .infinity)
            }
        } else {
            cardRow(displays)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cardRow(_ displays: [DisplaySnapshot]) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ForEach(displays) { display in
                SurfaceCard(padding: 18) {
                    DisplayCard(display: display, isIMac: viewModel.overview.isIMac, isSingle: displays.count == 1)
                }
                .frame(minWidth: displays.count == 1 ? 260 : 155)
            }
        }
    }

    private func openDisplayPreferences() {
        openSystemSettingsPane(
            venturaURL: "x-apple.systempreferences:com.apple.Displays-Settings.extension",
            legacyURLs: ["x-apple.systempreferences:com.apple.preference.displays"],
            fallbackFilePaths: [InitGlobVar.displayPrefPane]
        )
    }
}

private struct DisplayCard: View {
    let display: DisplaySnapshot
    let isIMac: Bool
    let isSingle: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: namedImage(artworkName, fallback: "genericLCD"))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: artworkSize.width, height: artworkSize.height)
                .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
                .accessibilityLabel(display.name)

            // The artwork carries the name for VoiceOver, so the text is hidden to avoid reading it twice.
            Text(display.name)
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: contentWidth)
                .accessibilityHidden(true)

            VStack(spacing: 3) {
                Text(verbatim: "\(display.nativeWidth) × \(display.nativeHeight)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)

                if !metaLine.isEmpty {
                    Text(metaLine)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: contentWidth)
        }
        .help(tooltip)
        .accessibilityElement(children: .combine)
    }

    private var artworkSize: CGSize {
        isSingle ? CGSize(width: 128, height: 96) : CGSize(width: 104, height: 80)
    }

    private var contentWidth: CGFloat {
        isSingle ? 160 : 132
    }

    /// Refresh rate and diagonal size, joined with a middle dot.
    private var metaLine: String {
        var parts: [String] = []
        if let refreshRate = display.refreshRate {
            parts.append(String(format: "%g Hz", refreshRate))
        }
        if let inches = display.diagonalInches {
            parts.append(String(format: L("display.inch_format", comment: "Diagonal size, such as 27-inch"),
                                String(format: "%g", (inches * 10).rounded() / 10)))
        }
        return parts.joined(separator: " · ")
    }

    private var tooltip: String {
        var lines: [String] = []
        if (display.logicalWidth, display.logicalHeight) != (display.nativeWidth, display.nativeHeight) {
            let looksLike = NSLocalizedString("display.looks_like", value: "Looks like:", comment: "")
            lines.append("\(looksLike) \(display.logicalWidth) × \(display.logicalHeight)")
        }
        let builtIn = NSLocalizedString("display.built_in", value: "Built-In:", comment: "")
        let yesNo = display.isBuiltIn
            ? NSLocalizedString("display.yes", value: "Yes", comment: "")
            : NSLocalizedString("display.no", value: "No", comment: "")
        lines.append("\(builtIn) \(yesNo)")
        return lines.joined(separator: "\n")
    }

    /// Chosen from the display's own facts, so it is the same in every language.
    private var artworkName: String {
        if display.isBuiltIn {
            return isIMac ? NSImage.computerName : "macbook"
        }
        if display.name.localizedCaseInsensitiveContains("iPad") {
            return "ipad"
        }
        if display.vendorNumber == 0x0610 {
            return "appledisp"
        }
        if display.name.localizedCaseInsensitiveContains("LG") && (display.name.contains("4K") || display.name.contains("5K")) {
            return "LG4K"
        }
        return "genericLCD"
    }
}
