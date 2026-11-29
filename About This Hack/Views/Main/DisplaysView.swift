import AppKit
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 14) {
            Text(L("segment.title.displays", comment: "Displays tab title"))
                .font(.system(size: 25, weight: .bold))

            content
                .frame(maxHeight: .infinity)

            Button(L("displays.button.preferences", comment: "Display Preferences button"), action: openDisplayPreferences)
                .controlSize(.small)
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
            }
        } else {
            cardRow(displays)
        }
    }

    private func cardRow(_ displays: [DisplaySnapshot]) -> some View {
        HStack(alignment: .top, spacing: 22) {
            ForEach(displays) { display in
                DisplayCard(display: display, isIMac: viewModel.overview.isIMac)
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

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: namedImage(artworkName, fallback: "genericLCD"))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 118, height: 96)
                .accessibilityLabel(display.name)

            // The artwork carries the name for VoiceOver, so the text is hidden to avoid reading it twice.
            Text(display.name)
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 145)
                .accessibilityHidden(true)

            VStack(spacing: 2) {
                Text(verbatim: "\(display.nativeWidth) × \(display.nativeHeight)")
                if let refreshRate = display.refreshRate {
                    Text(String(format: "%g Hz", refreshRate))
                }
                if let inches = display.diagonalInches {
                    Text(String(format: L("display.inch_format", comment: "Diagonal size, such as 27-inch"),
                                String(format: "%g", (inches * 10).rounded() / 10)))
                }
            }
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .frame(width: 145)
        }
        .accessibilityElement(children: .combine)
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
