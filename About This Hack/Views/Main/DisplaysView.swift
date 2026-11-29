import AppKit
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            content
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            HStack {
                Spacer()
                Button(L("displays.button.preferences", comment: "Display Preferences button"), action: openDisplayPreferences)
                    .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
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
            ScrollView(.horizontal, showsIndicators: true) {
                cardRow(displays)
                    .padding(.vertical, 4)
            }
        } else {
            cardRow(displays)
        }
    }

    private func cardRow(_ displays: [DisplaySnapshot]) -> some View {
        let isSingle = displays.count == 1
        return HStack(alignment: .top, spacing: 28) {
            ForEach(displays) { display in
                DisplayCard(display: display, isIMac: viewModel.overview.isIMac, isSingle: isSingle)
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
                .frame(width: isSingle ? 140 : 108, height: isSingle ? 108 : 84)
                .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
                .accessibilityLabel(display.name)

            VStack(spacing: 3) {
                // The artwork carries the name for VoiceOver, so the text is hidden to avoid reading it twice.
                Text(display.name)
                    .font(.system(size: isSingle ? 14 : 13, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .accessibilityHidden(true)

                Text(verbatim: "\(display.nativeWidth) × \(display.nativeHeight)")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)

                if let meta = metaLine {
                    Text(meta)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: isSingle ? 220 : 150)
        }
        .help(trimmedTooltip(tooltipText))
        .accessibilityElement(children: .combine)
    }

    private var metaLine: String? {
        var parts: [String] = []
        if let refreshRate = display.refreshRate {
            parts.append(String(format: "%g Hz", refreshRate))
        }
        if let inches = display.diagonalInches {
            let formatted = String(format: "%g", (inches * 10).rounded() / 10)
            parts.append(String(format: L("display.inch_format", comment: "Diagonal size, such as 27-inch"), formatted))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var tooltipText: String {
        var lines: [String] = []
        if display.logicalWidth != display.nativeWidth || display.logicalHeight != display.nativeHeight {
            lines.append("\(L("display.looks_like", comment: "Logical scaled resolution")) \(display.logicalWidth) × \(display.logicalHeight)")
        }
        let builtInValue = L(display.isBuiltIn ? "display.yes" : "display.no", comment: "Built-in flag")
        lines.append("\(L("display.built_in", comment: "Built-in display")) \(builtInValue)")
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
