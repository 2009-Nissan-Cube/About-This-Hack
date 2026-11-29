import AppKit
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 0) {
            content
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            Divider()
                .padding(.horizontal, 20)

            HStack(spacing: 12) {
                if !viewModel.overview.graphics.isEmpty {
                    Text(viewModel.overview.graphics)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(viewModel.overview.graphicsTooltip)
                }

                Spacer(minLength: 12)

                Button(L("displays.button.preferences", comment: "Display Preferences button"), action: openDisplayPreferences)
                    .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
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
        return HStack(alignment: .center, spacing: 32) {
            ForEach(displays) { display in
                DisplayItem(display: display, isIMac: viewModel.overview.isIMac, isSingle: isSingle)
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

private struct DisplayItem: View {
    let display: DisplaySnapshot
    let isIMac: Bool
    let isSingle: Bool

    var body: some View {
        VStack(spacing: isSingle ? 12 : 9) {
            Image(nsImage: namedImage(artworkName, fallback: "genericLCD"))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: isSingle ? 168 : 120, height: isSingle ? 124 : 90)
                .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1)
                .accessibilityLabel(display.name)

            VStack(spacing: 3) {
                // The artwork carries the name for VoiceOver, so the text is hidden to avoid reading it twice.
                Text(display.name)
                    .font(.system(size: isSingle ? 14 : 12.5, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .accessibilityHidden(true)

                Text(verbatim: resolutionSummary)
                    .font(.system(size: isSingle ? 12 : 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                if let refreshLine {
                    Text(verbatim: refreshLine)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: isSingle ? 280 : 155)
        }
        .help(trimmedTooltip(tooltipText))
        .accessibilityElement(children: .combine)
    }

    /// Classic Apple format: "27-inch (3840 × 2160)" when physical size is known, otherwise "3840 × 2160".
    private var resolutionSummary: String {
        let res = "\(display.nativeWidth) × \(display.nativeHeight)"
        guard let inches = display.diagonalInches else { return res }
        let formatted = String(format: "%g", (inches * 10).rounded() / 10)
        let sizeText = String(format: L("display.inch_format", comment: "Diagonal size, such as 27-inch"), formatted)
        return "\(sizeText) (\(res))"
    }

    private var refreshLine: String? {
        var parts: [String] = []
        if let refreshRate = display.refreshRate {
            parts.append(String(format: "%g Hz", refreshRate))
        }
        if display.scaleFactor > 1 {
            parts.append("HiDPI (\(String(format: "%gx", display.scaleFactor)))")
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
