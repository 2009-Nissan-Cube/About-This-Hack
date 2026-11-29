import AppKit
import SwiftUI

struct SupportView: View {
    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 24)
                .padding(.top, 16)

            HStack(alignment: .top, spacing: 14) {
                supportColumn(
                    title: L("support.section.macos", comment: "macOS Help section"),
                    links: [
                        ("book.closed", L("support.macos_user_guide", comment: "macOS User Guide"), InitGlobVar.macOSUserGuideURL, "log.browser.opened.macos_user_guide"),
                        ("sparkles", L("support.whats_new", comment: "What's New in macOS"), InitGlobVar.whatsNewInMacOSURL, "log.browser.opened.whats_new"),
                        ("laptopcomputer", L("support.mac_basics", comment: "Mac Basics"), InitGlobVar.MacBasicsURL, "log.browser.opened.mac_basics")
                    ]
                )

                supportColumn(
                    title: L("support.section.hardware", comment: "Hardware Help section"),
                    links: [
                        ("lifepreserver", L("support.apple_support", comment: "Apple Support"), InitGlobVar.AppleSupportURL, "log.browser.opened.apple_support"),
                        ("wrench.and.screwdriver", L("support.hackintosh_guide", comment: "Hackintosh guide"), InitGlobVar.HackintoshInstallURL, "log.browser.opened.hackintosh"),
                        ("doc.text", L("support.mac_user_guide", comment: "Mac User Guide"), InitGlobVar.MacUserGuideURL, "log.browser.opened.mac_user_guide")
                    ]
                )
            }
            .padding(.horizontal, 24)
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

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(InitGlobVar.thisApplicationName)
                    .font(.system(size: 13, weight: .semibold))
                Text(verbatim: "v\(thisApplicationVersion)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Button(L("menu.github_repo", comment: "GitHub Repository")) {
                    openURL("https://github.com/2009-Nissan-Cube/About-This-Hack")
                }
                Button(L("menu.github_issues", comment: "Report an Issue")) {
                    openURL("https://github.com/2009-Nissan-Cube/About-This-Hack/issues")
                }
            }
            .controlSize(.small)
        }
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Each column takes an equal share of the width, so full-width rows line up across both cards.
    private func supportColumn(title: String, links: [(String, String, String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(title: title)
                .padding(.leading, 4)

            SurfaceCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                        if index > 0 {
                            Divider().padding(.leading, 36)
                        }
                        SupportLinkRow(symbol: link.0, title: link.1, urlString: link.2, logKey: link.3)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SupportLinkRow: View {
    let symbol: String
    let title: String
    let urlString: String
    let logKey: String

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.accentColor)
                    .frame(width: 16, alignment: .center)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(isHovered ? 0.05 : 0))
            .contentShape(Rectangle())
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
