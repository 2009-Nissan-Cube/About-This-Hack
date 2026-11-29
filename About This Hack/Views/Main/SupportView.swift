import AppKit
import SwiftUI

struct SupportView: View {
    var body: some View {
        VStack(spacing: 24) {
            Text(L("segment.title.support", comment: "Support tab title"))
                .font(.system(size: 25, weight: .bold))

            HStack(alignment: .top, spacing: 40) {
                supportColumn(
                    title: L("support.section.macos", comment: "macOS Help section"),
                    buttons: [
                        (L("support.macos_user_guide", comment: "macOS User Guide"), InitGlobVar.macOSUserGuideURL, "log.browser.opened.macos_user_guide"),
                        (L("support.whats_new", comment: "What's New in macOS"), InitGlobVar.whatsNewInMacOSURL, "log.browser.opened.whats_new"),
                        (L("support.mac_basics", comment: "Mac Basics"), InitGlobVar.MacBasicsURL, "log.browser.opened.mac_basics")
                    ]
                )

                supportColumn(
                    title: L("support.section.hardware", comment: "Hardware Help section"),
                    buttons: [
                        (L("support.apple_support", comment: "Apple Support"), InitGlobVar.AppleSupportURL, "log.browser.opened.apple_support"),
                        (L("support.hackintosh_guide", comment: "Hackintosh guide"), InitGlobVar.HackintoshInstallURL, "log.browser.opened.hackintosh"),
                        (L("support.mac_user_guide", comment: "Mac User Guide"), InitGlobVar.MacUserGuideURL, "log.browser.opened.mac_user_guide")
                    ]
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(L("support.credit", comment: "Support page credit"))
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            ATHLogger.info(NSLocalizedString("log.support_view.init", comment: "Support View initializing"), category: .ui)
        }
    }

    private func supportColumn(title: String, buttons: [(String, String, String)]) -> some View {
        VStack(spacing: 10) {
            SectionTitle(title: title)

            ForEach(Array(buttons.enumerated()), id: \.offset) { _, button in
                SupportLinkButton(title: button.0, urlString: button.1, logKey: button.2)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SupportLinkButton: View {
    let title: String
    let urlString: String
    let logKey: String

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Text(title)

                Image(systemName: "arrow.right.circle.fill")
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.regular)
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
