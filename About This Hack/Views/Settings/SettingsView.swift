//
//  SettingsView.swift
//  About This Hack
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @StateObject private var viewModel = SettingsViewModel()

    var body: some View {
        VStack(spacing: 12) {
            Text(NSLocalizedString("settings.title", comment: "Custom logo settings"))
                .font(.system(size: 16, weight: .bold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(NSLocalizedString("settings.logo.info", comment: "Drag and drop a PNG image (1024x1024 pixels) to customize the macOS logo in the Overview tab."))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            logoDropTarget

            Text(viewModel.statusMessage)
                .font(.system(size: 13))
                .foregroundColor(viewModel.statusColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button(NSLocalizedString("settings.logo.choose", comment: "Choose a PNG file for the custom logo")) {
                    viewModel.chooseLogo()
                }
                Button(NSLocalizedString("settings.logo.reset", comment: "Reset to Default")) {
                    viewModel.resetToDefault()
                }
                .disabled(!viewModel.hasCustomLogo)
            }
        }
        .padding(20)
        .frame(minWidth: 380)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            viewModel.loadCurrentLogo()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            // Settings is a reused window, so onAppear may not fire on reopen. Refresh and clear stale messages here.
            guard (notification.object as? NSWindow)?.contentViewController is NSHostingController<SettingsView> else { return }
            Task { @MainActor in viewModel.loadCurrentLogo() }
        }
    }

    private var logoDropTarget: some View {
        Image(nsImage: viewModel.currentLogo)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 180, height: 180)
            .background(Color(NSColor.textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(viewModel.isDragging ? Color.accentColor : Color.gray, lineWidth: 2)
            )
            .onDrop(of: [.fileURL], isTargeted: $viewModel.isDragging) { providers in
                viewModel.handleDrop(providers: providers)
            }
            .accessibilityLabel(NSLocalizedString("settings.logo.drop_target", value: "Logo preview", comment: "Accessibility label for the custom logo drop target"))
            .accessibilityHint(NSLocalizedString("settings.logo.info", comment: "Drag and drop a PNG image (1024x1024 pixels) to customize the macOS logo in the Overview tab."))
    }
}

// ViewModel for SettingsView
@MainActor
final class SettingsViewModel: ObservableObject {
    private static let thumbnailPixelSize = 320

    @Published var currentLogo: NSImage = SettingsViewModel.defaultLogo()
    @Published var statusMessage: String = ""
    @Published var isError: Bool = false
    @Published var isDragging: Bool = false
    @Published var hasCustomLogo: Bool = false

    var statusColor: Color {
        isError ? .red : (hasCustomLogo ? .green : .gray)
    }

    /// Shows the stored custom logo, or the default OS logo. Clears any previous error.
    func loadCurrentLogo() {
        if CustomLogoStore.hasCustomLogo,
           let image = CustomLogoStore.loadDisplayImage(maxPixelSize: Self.thumbnailPixelSize) {
            currentLogo = image
            hasCustomLogo = true
            statusMessage = NSLocalizedString("settings.logo.custom_active", comment: "Custom logo active")
        } else {
            currentLogo = Self.defaultLogo()
            hasCustomLogo = false
            statusMessage = NSLocalizedString("settings.logo.default_active", comment: "Default logo active")
        }
        isError = false
    }

    func chooseLogo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        handleFileURL(url)
    }

    /// Returns false only when there is no item to read. Items without a usable file URL show an error.
    func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            Task { @MainActor in
                guard let url, url.isFileURL else {
                    self.showError(NSLocalizedString("settings.logo.error.invalid_image", value: "The file is not a readable image.", comment: "Custom logo could not be decoded"))
                    return
                }
                self.handleFileURL(url)
            }
        }
        return true
    }

    /// Validates and stores a dropped or chosen PNG. The file work runs off the main thread.
    func handleFileURL(_ url: URL) {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    _ = try CustomLogoStore.validateAndSave(from: url)
                }.value
                currentLogo = CustomLogoStore.loadDisplayImage(maxPixelSize: 320) ?? Self.defaultLogo()
                hasCustomLogo = true
                statusMessage = NSLocalizedString("settings.logo.success", comment: "Custom logo applied successfully")
                isError = false
                NotificationCenter.default.post(name: .customLogoDidChange, object: nil)
            } catch {
                ATHLogger.warning("Custom logo rejected: \(error.localizedDescription)", category: .ui, privateDetail: url.path)
                showError(error.localizedDescription)
            }
        }
    }

    func resetToDefault() {
        do {
            try CustomLogoStore.reset()
        } catch {
            ATHLogger.error("Custom logo reset failed: \(error.localizedDescription)", category: .ui,
                            privateDetail: CustomLogoConstants.storedLogoURL.path)
            showError(error.localizedDescription)
            return
        }

        currentLogo = Self.defaultLogo()
        hasCustomLogo = false
        statusMessage = NSLocalizedString("settings.logo.reset_success", comment: "Logo reset to default")
        isError = false
        NotificationCenter.default.post(name: .customLogoDidChange, object: nil)
    }

    private func showError(_ message: String) {
        statusMessage = message
        isError = true
        NSSound.beep()
    }

    private static func defaultLogo() -> NSImage {
        NSImage(named: HCVersion.shared.getOSImageName())
            ?? NSImage(named: "Unknown")
            ?? NSImage(named: NSImage.applicationIconName)
            ?? NSImage(systemSymbolName: "questionmark.square", accessibilityDescription: nil)!
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
