//
//  UpdateController.swift
//

import AppKit
import Security
import ZIPFoundation

enum UpdateController {
    struct Release: Decodable {
        let tagName: String
        /// GitHub returns `null` (or omits it) for releases created without a title.
        let name: String?
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name", name, assets
        }

        var version: String? {
            sanitizedVersion(tagName) ?? sanitizedVersion(name ?? "")
        }
    }

    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name, browserDownloadURL = "browser_download_url"
        }

        var isZip: Bool { name.lowercased().hasSuffix(".zip") }
        var isDiskImage: Bool { name.lowercased().hasSuffix(".dmg") }
    }

    /// A localized alert title (`update.alert.<key>`) plus technical detail.
    private struct UpdateError: Error {
        let message: String
        let detail: String

        init(_ key: String, _ detail: String) {
            message = NSLocalizedString("update.alert.\(key)", comment: "Update error title")
            self.detail = detail
        }
    }

    private static let skippedVersionKey = "skippedUpdateVersion"
    private static let lastCheckKey = "lastUpdateCheckDate"
    /// Launch checks run at most once a day. Manual checks ignore this throttle.
    private static let launchCheckInterval: TimeInterval = 24 * 60 * 60
    private static let installFlag = InstallFlag()
    private static var appName: String { InitGlobVar.thisApplicationName }

    /// True while an update is downloading or installing. `AppDelegate` uses it to block quitting mid-install.
    static var isInstalling: Bool { installFlag.isSet }

    /// Checks GitHub for a newer release.
    /// Launch checks (`userInitiated: false`) stay silent on every failure, honor the daily throttle and "Skip This Version".
    /// Manual checks (`userInitiated: true`) always query GitHub and always report the outcome.
    static func checkForUpdates(userInitiated: Bool = false) {
        guard !isInstalling, let url = URL(string: InitGlobVar.latestReleaseAPIURL) else { return }

        let defaults = UserDefaults.standard
        if !userInitiated, let last = defaults.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < launchCheckInterval {
            return
        }
        defaults.set(Date(), forKey: lastCheckKey)

        URLSession.shared.dataTask(with: request(url, timeout: 10)) { data, response, error in
            let result = parseLatestRelease(data: data, response: response, error: error)
            Task { @MainActor in await handleCheck(result, userInitiated: userInitiated) }
        }.resume()
    }

    // MARK: - Check

    @MainActor
    private static func handleCheck(_ result: Result<Release, UpdateError>, userInitiated: Bool) async {
        let release: Release
        switch result {
        case .success(let found):
            release = found
        case .failure(let error):
            // parseLatestRelease has already logged the HTTP status and rate-limit header.
            if userInitiated { presentAlert(makeErrorAlert(error)) }
            return
        }

        guard let remoteVersion = release.version else {
            report(UpdateError("cant_get_version", InitGlobVar.latestReleaseAPIURL), userInitiated: userInitiated)
            return
        }
        ATHLogger.info("Local version \(thisApplicationVersion), remote version \(remoteVersion)", category: .system)

        guard compareVersionStrings(thisApplicationVersion, remoteVersion) == .orderedAscending else {
            if userInitiated { showUpToDate() }
            return
        }
        if !userInitiated, UserDefaults.standard.string(forKey: skippedVersionKey) == remoteVersion {
            return
        }
        guard let asset = selectAsset(in: release.assets) else {
            report(UpdateError("cant_find_extension", InitGlobVar.athrepositoryURL), userInitiated: userInitiated)
            return
        }
        await offerUpdate(asset: asset, remoteVersion: remoteVersion)
    }

    @MainActor
    private static func offerUpdate(asset: Asset, remoteVersion: String) async {
        let canInstall = canUpdateInPlace()
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("update.alert.update_found", comment: "Update found!")
        if canInstall {
            alert.informativeText = String(format: NSLocalizedString("update.alert.latest_version", comment: "Latest version info"),
                                           remoteVersion, thisApplicationVersion)
            alert.addButton(withTitle: NSLocalizedString("update.alert.button.update", comment: "Update"))
        } else {
            alert.informativeText = NSLocalizedString("update.alert.readonly_detail", comment: "Cannot update in place detail")
            alert.addButton(withTitle: NSLocalizedString("update.alert.open_releases", comment: "Open Releases Page"))
        }
        alert.addButton(withTitle: NSLocalizedString("update.alert.skip_version", comment: "Skip This Version"))
        alert.addButton(withTitle: NSLocalizedString("update.alert.button.skip", comment: "Skip"))

        switch await runAlert(alert) {
        case .alertFirstButtonReturn:
            if canInstall {
                startInstall(asset: asset, remoteVersion: remoteVersion)
            } else if let url = URL(string: InitGlobVar.athrepositoryURL + "/releases/latest") {
                NSWorkspace.shared.open(url)
            }
        case .alertSecondButtonReturn:
            UserDefaults.standard.set(remoteVersion, forKey: skippedVersionKey)
        default:
            break
        }
    }

    @MainActor
    private static func showUpToDate() {
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("update.alert.up_to_date", comment: "You're Up to Date")
        alert.informativeText = String(format: NSLocalizedString("update.alert.up_to_date_detail", comment: "Current version is the newest"),
                                       thisApplicationVersion)
        alert.addButton(withTitle: NSLocalizedString("update.alert.button.return", comment: "Return"))
        presentAlert(alert)
    }

    /// In-place updates need a writable folder for the app, a writable volume, and a copy that isn't App Translocated.
    private static func canUpdateInPlace() -> Bool {
        let installed = InitGlobVar.installedApplicationURL
        let parent = installed.deletingLastPathComponent()
        let volumeReadOnly = (try? parent.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
        return FileManager.default.isWritableFile(atPath: parent.path)
            && !volumeReadOnly
            && !installed.path.contains("/AppTranslocation/")
    }

    /// Prefers a zip over a disk image, and an asset named for this app over any other. Only HTTPS downloads qualify.
    private static func selectAsset(in assets: [Asset]) -> Asset? {
        let candidates = assets.filter { $0.browserDownloadURL.scheme == "https" && ($0.isZip || $0.isDiskImage) }
        let prefixes = [appName, "About.This.Hack", "About This Hack"].map { $0.lowercased() }
        func isNamed(_ asset: Asset) -> Bool {
            let name = asset.name.lowercased()
            return prefixes.contains { name.hasPrefix($0) }
        }
        return candidates.first(where: { $0.isZip && isNamed($0) })
            ?? candidates.first(where: { $0.isDiskImage && isNamed($0) })
            ?? candidates.first(where: \.isZip)
            ?? candidates.first(where: \.isDiskImage)
    }

    /// Strips whitespace and a leading "v" (`v3.2.0-beta.1` becomes `3.2.0-beta.1`). Pre-release suffixes stay
    /// so `compareVersionStrings` can order them. Returns nil when the value has no digits.
    private static func sanitizedVersion(_ value: String) -> String? {
        let stripped = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "v" || $0 == "V" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.contains(where: { $0.isNumber }) ? stripped : nil
    }

    private static func parseLatestRelease(data: Data?, response: URLResponse?, error: Error?) -> Result<Release, UpdateError> {
        let http = response as? HTTPURLResponse
        guard let data, http?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data) else {
            let status = http?.statusCode ?? 0
            let remaining = http?.value(forHTTPHeaderField: "X-RateLimit-Remaining") ?? "n/a"
            ATHLogger.error("Update check failed: HTTP \(status), X-RateLimit-Remaining \(remaining)",
                            category: .system, privateDetail: error?.localizedDescription)
            return .failure(UpdateError("cant_get_version", error?.localizedDescription ?? "HTTP \(status)"))
        }
        return .success(release)
    }

    private static func request(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AboutThisHack/\(thisApplicationVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }

    // MARK: - Install

    @MainActor
    private static func startInstall(asset: Asset, remoteVersion: String) {
        guard installFlag.acquire() else { return }
        let progress = UpdateProgressWindow()
        progress.show()

        let task = Task { @MainActor in
            do {
                try await install(asset: asset, remoteVersion: remoteVersion, progress: progress)
                installFlag.release()
                progress.close()
                relaunch()
            } catch {
                installFlag.release()
                progress.close()
                guard !(error is CancellationError) else { return }
                present(error as? UpdateError
                        ?? UpdateError("cant_replace_app", "\(InitGlobVar.thisAppliLocation)\n\(error.localizedDescription)"))
            }
        }
        progress.onCancel = { task.cancel() }
    }

    /// Downloads, verifies and swaps in the update. Runs off the main actor and reports through `progress`.
    /// Everything is staged in a per-user directory on the installed app's volume, removed on every exit path.
    private static func install(asset: Asset, remoteVersion: String, progress: UpdateProgressWindow) async throws {
        let fileManager = FileManager.default
        let stagingDir = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                             appropriateFor: InitGlobVar.installedApplicationURL, create: true)
        defer { try? fileManager.removeItem(at: stagingDir) }

        let archive = stagingDir.appendingPathComponent(asset.isZip ? "update.zip" : "update.dmg")
        try await download(asset, to: archive, progress: progress)

        var candidate = archive
        if asset.isZip {
            await progress.setStatus(NSLocalizedString("update.notify.unzipping", comment: "Unzipping Archive"))
            let extracted = stagingDir.appendingPathComponent("Extracted", isDirectory: true)
            let unzipDetail = String(format: NSLocalizedString("update.alert.cant_unzip_detail", comment: "Archive unzip detail"),
                                     archive.path, extracted.path)
            do {
                try fileManager.unzipItem(at: archive, to: extracted)
            } catch {
                throw UpdateError("cant_unzip", "\(unzipDetail)\n\(error.localizedDescription)")
            }
            guard let found = findBundle(in: extracted, extensions: ["app", "dmg"]) else {
                throw UpdateError("cant_find_extension", unzipDetail)
            }
            candidate = found
        }
        if candidate.pathExtension.lowercased() == "dmg" {
            candidate = try await copyApplication(fromDiskImage: candidate, to: stagingDir, progress: progress)
        }

        await progress.setStatus(String(format: NSLocalizedString("update.notify.checking_allowed", comment: "Checking if new app is allowed"),
                                        remoteVersion))
        try verify(candidate)
        try Task.checkCancellation()
        await progress.setStatus(NSLocalizedString("update.progress.installing", comment: "Installing update"))
        try replaceInstalledApplication(with: candidate)
    }

    private static func download(_ asset: Asset, to destination: URL, progress: UpdateProgressWindow) async throws {
        await progress.setStatus(NSLocalizedString("update.progress.downloading", comment: "Downloading update"))
        let delegate = DownloadDelegate(destination: destination) { fraction in
            Task { @MainActor in progress.setProgress(fraction) }
        }
        do {
            try await delegate.download(request(asset.browserDownloadURL, timeout: 120))
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw UpdateError("cant_download", "\(asset.name)\n\(error.localizedDescription)")
        }
    }

    /// Finds the bundle to install. Prefers "<this app>.app", skips `__MACOSX` metadata, and never descends into an `.app`.
    private static func findBundle(in directory: URL, extensions: [String]) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else {
            return nil
        }
        var matches: [URL] = []
        for case let url as URL in enumerator {
            if url.lastPathComponent == "__MACOSX" {
                enumerator.skipDescendants()
                continue
            }
            let ext = url.pathExtension.lowercased()
            guard extensions.contains(ext) else { continue }
            matches.append(url)
            if ext == "app" { enumerator.skipDescendants() }
        }

        if let preferred = matches.first(where: { $0.lastPathComponent == "\(appName).app" }) {
            return preferred
        }
        for ext in extensions {
            if let match = matches.first(where: { $0.pathExtension.lowercased() == ext }) {
                return match
            }
        }
        return nil
    }

    private static func copyApplication(fromDiskImage diskImage: URL, to directory: URL, progress: UpdateProgressWindow) async throws -> URL {
        await progress.setStatus(NSLocalizedString("update.notify.mounting_dmg", comment: "Try to mount dmg"))
        let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
        let attach = executeProcess(executableURL: hdiutil, arguments: ["attach", diskImage.path, "-nobrowse", "-plist"], timeout: 60)
        guard attach.succeeded,
              let plist = try? PropertyListSerialization.propertyList(from: Data(attach.stdout.utf8), format: nil) as? [String: Any],
              let mountPath = (plist["system-entities"] as? [[String: Any]])?.compactMap({ $0["mount-point"] as? String }).first else {
            throw UpdateError("cant_mount_dmg", "\(diskImage.path)\n\(attach.combinedOutput)")
        }
        defer {
            executeProcess(executableURL: hdiutil, arguments: ["detach", mountPath, "-force", "-quiet"], timeout: 60)
        }

        let copyDetail = String(format: NSLocalizedString("update.alert.cant_copy_app_detail", comment: "Can't copy app detail"),
                                mountPath, appName)
        guard let mountedApp = findBundle(in: URL(fileURLWithPath: mountPath, isDirectory: true), extensions: ["app"]) else {
            throw UpdateError("cant_copy_app", copyDetail)
        }
        let stagedApp = directory.appendingPathComponent("\(appName).app", isDirectory: true)
        do {
            try FileManager.default.copyItem(at: mountedApp, to: stagedApp)
        } catch {
            throw UpdateError("cant_copy_app", "\(copyDetail)\n\(error.localizedDescription)")
        }
        return stagedApp
    }

    /// Rejects a candidate unless its identity, version, minimum OS and code signature all check out.
    private static func verify(_ candidate: URL) throws {
        func reject(_ reason: String) -> UpdateError {
            UpdateError("cant_replace_app", "\(reason)\n\(candidate.path)")
        }

        let infoPlistURL = candidate.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: infoPlistURL) as? [String: Any] else {
            throw reject("Missing or unreadable Info.plist")
        }
        guard let bundleID = Bundle.main.bundleIdentifier, (info["CFBundleIdentifier"] as? String) == bundleID else {
            throw reject("Bundle identifier does not match \(Bundle.main.bundleIdentifier ?? "this app")")
        }
        guard let newVersion = info["CFBundleShortVersionString"] as? String,
              compareVersionStrings(thisApplicationVersion, newVersion) == .orderedAscending else {
            throw reject("Bundle version is not newer than \(thisApplicationVersion)")
        }
        // A missing LSMinimumSystemVersion means no minimum.
        if let minimum = (info["LSMinimumSystemVersion"] as? String)?.nilIfEmpty {
            let current = HCVersion.shared.osNumber
            guard isVersion(current, atLeast: minimum) else {
                throw UpdateError("update_cant_be_achieved",
                                  String(format: NSLocalizedString("update.alert.update_cant_be_achieved_detail", comment: "Update can't be achieved detail"),
                                         minimum, current))
            }
        }

        guard let code = staticCode(at: candidate) else { throw reject("Unreadable code signature") }
        if let teamID = runningTeamIdentifier() {
            // Developer ID build: the candidate must be signed by Apple's chain for the same team.
            let requirementText = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
            var requirementRef: SecRequirement?
            guard SecRequirementCreateWithString(requirementText as CFString, SecCSFlags(), &requirementRef) == errSecSuccess,
                  let requirement = requirementRef,
                  SecStaticCodeCheckValidity(code, SecCSFlags(), requirement) == errSecSuccess else {
                throw reject("Code signature is not from team \(teamID)")
            }
        } else {
            // Ad-hoc or unsigned build: require a structurally valid signature. Unsigned bundles are logged and accepted.
            let status = SecStaticCodeCheckValidity(code, SecCSFlags(), nil)
            if status == errSecCSUnsigned {
                ATHLogger.warning("Installing an unsigned update; its signature was not verified", category: .system)
            } else if status != errSecSuccess {
                throw reject("Invalid code signature (OSStatus \(status))")
            }
        }
    }

    private static func staticCode(at url: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess else { return nil }
        return code
    }

    /// Team ID of the running app, or nil when it is ad-hoc or unsigned.
    private static func runningTeamIdentifier() -> String? {
        guard let code = staticCode(at: Bundle.main.bundleURL) else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &information) == errSecSuccess,
              let info = information as? [String: Any] else {
            return nil
        }
        return (info[kSecCodeInfoTeamIdentifier as String] as? String)?.nilIfEmpty
    }

    /// Swaps the candidate in. It sits on the installed app's volume, so `replaceItemAt` is an atomic replace.
    private static func replaceInstalledApplication(with candidate: URL) throws {
        let fileManager = FileManager.default
        let installed = InitGlobVar.installedApplicationURL
        do {
            if fileManager.fileExists(atPath: installed.path) {
                _ = try fileManager.replaceItemAt(installed, withItemAt: candidate, backupItemName: nil, options: .usingNewMetadataOnly)
            } else {
                try fileManager.moveItem(at: candidate, to: installed)
            }
        } catch {
            throw UpdateError("cant_replace_app", "\(installed.path)\n\(error.localizedDescription)")
        }
    }

    /// Opens the new bundle as a new instance, then quits this one. The install flag is already cleared, so quitting is allowed.
    @MainActor
    private static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: InitGlobVar.installedApplicationURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    present(UpdateError("cant_replace_app", "\(InitGlobVar.thisAppliLocation)\n\(error.localizedDescription)"))
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    // MARK: - Alerts

    /// Logs a failure only when it was a launch check, and shows it when the user asked for the check.
    @MainActor
    private static func report(_ error: UpdateError, userInitiated: Bool) {
        if userInitiated {
            present(error)
        } else {
            ATHLogger.error(error.message, category: .system, privateDetail: error.detail)
        }
    }

    @MainActor
    private static func present(_ error: UpdateError) {
        ATHLogger.error(error.message, category: .system, privateDetail: error.detail)
        presentAlert(makeErrorAlert(error))
    }

    @MainActor
    private static func makeErrorAlert(_ error: UpdateError) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = error.message
        alert.informativeText = error.detail
        alert.alertStyle = .critical
        alert.addButton(withTitle: NSLocalizedString("update.alert.button.return", comment: "Return"))
        return alert
    }

    /// Fire-and-forget alert for callers that don't need the answer.
    @MainActor
    private static func presentAlert(_ alert: NSAlert) {
        Task { @MainActor in _ = await runAlert(alert) }
    }

    /// Shows a sheet on the key or main window. Falls back to a modal alert when no window is up yet, such as at launch.
    @MainActor
    private static func runAlert(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return alert.runModal() }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }
}

// MARK: - Helpers

/// Lock-protected "install in progress" flag, readable from any thread.
private final class InstallFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false

    var isSet: Bool { lock.locked { active } }

    /// Returns false when an install already holds the flag.
    func acquire() -> Bool {
        lock.locked {
            guard !active else { return false }
            active = true
            return true
        }
    }

    func release() {
        lock.locked { active = false }
    }
}

private extension NSLock {
    /// Runs `body` while holding the lock.
    func locked<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}

/// Drives one `URLSessionDownloadTask`. The finished file is moved to `destination` inside the delegate callback,
/// because the system deletes its temporary copy as soon as that callback returns.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var moveFailure: Error?

    init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    /// Suspends until the download finishes or fails. Cancelling the surrounding task cancels the transfer.
    func download(_ request: URLRequest) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                start(request, continuation: continuation)
            }
        } onCancel: {
            cancelTransfer()
        }
    }

    private func start(_ request: URLRequest, continuation: CheckedContinuation<Void, Error>) {
        lock.locked {
            // A cancel that landed before this point must not start the transfer.
            guard !Task.isCancelled else {
                continuation.resume(throwing: CancellationError())
                return
            }
            self.continuation = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = session
            task = session.downloadTask(with: request)
            task?.resume()
        }
    }

    private func cancelTransfer() {
        lock.locked { task?.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard let http = downloadTask.response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            lock.locked { moveFailure = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.locked {
            if let failure = error ?? moveFailure {
                continuation?.resume(throwing: failure)
            } else {
                continuation?.resume()
            }
            continuation = nil
            self.session = nil
        }
        session.finishTasksAndInvalidate()
    }
}

/// Progress panel shown while an update downloads and installs. Cancel calls `onCancel`, which cancels the install task.
@MainActor
private final class UpdateProgressWindow: NSObject {
    var onCancel: (() -> Void)?
    private let panel: NSPanel
    private let statusLabel = NSTextField(labelWithString: "")
    private let indicator = NSProgressIndicator()

    override init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        super.init()
        panel.title = NSLocalizedString("update.progress.title", comment: "Updating About This Hack")
        indicator.style = .bar
        indicator.minValue = 0
        indicator.maxValue = 1
        indicator.widthAnchor.constraint(equalToConstant: 320).isActive = true

        let cancelButton = NSButton(title: NSLocalizedString("update.progress.cancel", comment: "Cancel"),
                                    target: self, action: #selector(cancelPressed))
        cancelButton.keyEquivalent = "\u{1b}"

        let stack = NSStackView(views: [statusLabel, indicator, cancelButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        panel.contentView = stack
        panel.setContentSize(stack.fittingSize)
    }

    func show() {
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel.orderOut(nil)
        onCancel = nil
    }

    /// Sets the phase text and switches the bar to an indeterminate spinner.
    func setStatus(_ text: String) {
        statusLabel.stringValue = text
        indicator.isIndeterminate = true
        indicator.startAnimation(nil)
    }

    func setProgress(_ fraction: Double) {
        if indicator.isIndeterminate {
            indicator.stopAnimation(nil)
            indicator.isIndeterminate = false
        }
        indicator.doubleValue = fraction
    }

    @objc private func cancelPressed() {
        onCancel?()
    }
}
