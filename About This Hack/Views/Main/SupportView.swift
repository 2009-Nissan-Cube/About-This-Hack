import AppKit
import SwiftUI

struct SupportView: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                supportColumn(
                    title: L("support.section.macos", comment: "macOS Help section"),
                    links: [
                        (L("support.macos_user_guide", comment: "macOS User Guide"), InitGlobVar.macOSUserGuideURL, "log.browser.opened.macos_user_guide"),
                        (L("support.whats_new", comment: "What's New in macOS"), InitGlobVar.whatsNewInMacOSURL, "log.browser.opened.whats_new"),
                        (L("support.mac_basics", comment: "Mac Basics"), InitGlobVar.MacBasicsURL, "log.browser.opened.mac_basics")
                    ]
                )

                supportColumn(
                    title: L("support.section.hardware", comment: "Hardware Help section"),
                    links: [
                        (L("support.apple_support", comment: "Apple Support"), InitGlobVar.AppleSupportURL, "log.browser.opened.apple_support"),
                        (L("support.hackintosh_guide", comment: "Hackintosh guide"), InitGlobVar.HackintoshInstallURL, "log.browser.opened.hackintosh"),
                        (L("support.mac_user_guide", comment: "Mac User Guide"), InitGlobVar.MacUserGuideURL, "log.browser.opened.mac_user_guide")
                    ]
                )
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            Text(L("support.credit", comment: "Support page credit"))
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            ATHLogger.info(NSLocalizedString("log.support_view.init", comment: "Support View initializing"), category: .ui)
        }
    }

    /// Each column takes an equal share of the width, so full-width rows line up across both cards.
    private func supportColumn(title: String, links: [(String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: title)
                .padding(.leading, 4)

            SurfaceCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                        if index > 0 {
                            Divider().padding(.leading, 14)
                        }
                        SupportLinkRow(title: link.0, urlString: link.1, logKey: link.2)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SupportLinkRow: View {
    let title: String
    let urlString: String
    let logKey: String
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(Color.primary.opacity(isHovered ? 0.05 : 0))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private func open() {
        guard let url = URL(string: urlString) else { return }

        if NSWorkspace.shared.open(url) {
            ATHLogger.info(NSLocalizedString(logKey, comment: ""), category: .ui)
        } else {
            ATHLogger.error(String(format: NSLocalizedString("log.browser.failed", comment: "Failed to open URL"), url.absoluteString), category: .ui)
        }
    }
}
