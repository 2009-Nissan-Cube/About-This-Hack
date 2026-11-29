import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Shared Constants
struct CustomLogoConstants {
    static let customLogoPathKey = "customLogoPath"
    static let customLogoFileName = "custom-logo.png"

    /// Stable Application Support directory for the custom logo copy.
    static var supportDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let bundleID = Bundle.main.bundleIdentifier ?? "AboutThisHack"
        return base.appendingPathComponent(bundleID, isDirectory: true)
    }

    static var storedLogoURL: URL {
        supportDirectoryURL.appendingPathComponent(customLogoFileName)
    }
}

// MARK: - Notification Extension
extension Notification.Name {
    static let customLogoDidChange = Notification.Name("customLogoDidChange")
}

// MARK: - Validation
enum CustomLogoValidationError: LocalizedError {
    case notPNG
    case invalidImage
    case tooLarge(maxMB: Int)
    case wrongSize(width: Int, height: Int)
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .notPNG:
            return NSLocalizedString("settings.logo.error.not_png", value: "The custom logo must be a PNG file.", comment: "Custom logo is not a PNG")
        case .invalidImage:
            return NSLocalizedString("settings.logo.error.invalid_image", value: "The file is not a readable image.", comment: "Custom logo could not be decoded")
        case .tooLarge(let maxMB):
            return String(format: NSLocalizedString("settings.logo.error.too_large", value: "Image file is too large (max %ld MB)", comment: "Custom logo file too large"), maxMB)
        case .wrongSize(let width, let height):
            return String(format: NSLocalizedString("settings.logo.error.wrong_size", value: "Image must be 1024x1024 pixels (got %ldx%ld)", comment: "Custom logo has the wrong dimensions"), width, height)
        case .saveFailed:
            return NSLocalizedString("settings.logo.error.save_failed", value: "Could not save custom logo", comment: "Custom logo could not be written")
        }
    }
}

// MARK: - Store
enum CustomLogoStore {
    static let maxFileBytes = 20 * 1024 * 1024
    private static let requiredPixelSize = 1024
    private static let displayPixelSize = 320

    /// True when a custom logo copy exists. Runs the one-time legacy migration first.
    static var hasCustomLogo: Bool {
        migrateLegacyLogoIfNeeded()
        return FileManager.default.fileExists(atPath: CustomLogoConstants.storedLogoURL.path)
    }

    /// Downsampled image for the UI. Never decodes the full-size bitmap.
    static func loadDisplayImage(maxPixelSize: Int = displayPixelSize) -> NSImage? {
        migrateLegacyLogoIfNeeded()
        guard let source = CGImageSourceCreateWithURL(CustomLogoConstants.storedLogoURL as CFURL, nil) else {
            return nil
        }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    /// Validates a PNG (by its real format, not its extension), copies it into Application Support,
    /// and returns a display thumbnail.
    static func validateAndSave(from sourceURL: URL) throws -> NSImage {
        let fileSize = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard fileSize <= maxFileBytes else {
            throw CustomLogoValidationError.tooLarge(maxMB: maxFileBytes / (1024 * 1024))
        }
        guard let data = try? Data(contentsOf: sourceURL),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw CustomLogoValidationError.invalidImage
        }
        guard CGImageSourceGetType(source) as String? == UTType.png.identifier else {
            throw CustomLogoValidationError.notPNG
        }
        // Header-only read: no pixel decoding happens here.
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw CustomLogoValidationError.invalidImage
        }
        guard width == requiredPixelSize, height == requiredPixelSize else {
            throw CustomLogoValidationError.wrongSize(width: width, height: height)
        }
        guard let image = thumbnail(from: source, maxPixelSize: displayPixelSize) else {
            throw CustomLogoValidationError.invalidImage
        }

        do {
            try FileManager.default.createDirectory(at: CustomLogoConstants.supportDirectoryURL, withIntermediateDirectories: true)
            try data.write(to: CustomLogoConstants.storedLogoURL, options: .atomic)
        } catch {
            ATHLogger.error("Custom logo save failed: \(error.localizedDescription)", category: .ui,
                            privateDetail: CustomLogoConstants.storedLogoURL.path)
            throw CustomLogoValidationError.saveFailed
        }
        UserDefaults.standard.set(CustomLogoConstants.storedLogoURL.path, forKey: CustomLogoConstants.customLogoPathKey)
        return image
    }

    /// Removes the stored logo copy and its defaults entry. Touches nothing else.
    static func reset() throws {
        let url = CustomLogoConstants.storedLogoURL
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        UserDefaults.standard.removeObject(forKey: CustomLogoConstants.customLogoPathKey)
    }

    /// Older builds stored a path to the user's original file. Copy it into the app's own
    /// directory once, then drop the legacy pointer whether or not the copy succeeded.
    private static func migrateLegacyLogoIfNeeded() {
        let defaults = UserDefaults.standard
        guard !FileManager.default.fileExists(atPath: CustomLogoConstants.storedLogoURL.path),
              let legacyPath = defaults.string(forKey: CustomLogoConstants.customLogoPathKey),
              legacyPath != CustomLogoConstants.storedLogoURL.path else {
            return
        }
        do {
            _ = try validateAndSave(from: URL(fileURLWithPath: legacyPath))
        } catch {
            defaults.removeObject(forKey: CustomLogoConstants.customLogoPathKey)
            ATHLogger.warning("Legacy custom logo was not migrated: \(error.localizedDescription)", category: .data,
                              privateDetail: legacyPath)
        }
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
