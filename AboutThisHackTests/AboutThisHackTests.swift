import AppKit
import CoreGraphics
import Foundation
import ImageIO
import IOKit
import UniformTypeIdentifiers
import XCTest
@testable import About_This_Hack

final class FormattingTests: XCTestCase {
    func testProcessorNames() {
        XCTAssertEqual(HCCPU.displayName(brand: "Apple M4 Pro", coresPerPackage: 14, packages: 1), "Apple M4 Pro (14-Core)")
        XCTAssertEqual(HCCPU.displayName(brand: "Intel(R) Core(TM) i9-9900K CPU @ 3.60GHz", coresPerPackage: 8, packages: 1),
                       "3.6 GHz 8-Core Intel Core i9-9900K")
        XCTAssertEqual(HCCPU.displayName(brand: "Intel(R) Xeon(R) CPU           X5690  @ 3.47GHz", coresPerPackage: 6, packages: 2),
                       "2 x 3.47 GHz 6-Core Intel Xeon X5690")
        XCTAssertEqual(HCCPU.displayName(brand: "AMD Ryzen 9 5950X 16-Core Processor", coresPerPackage: 16, packages: 1),
                       "AMD Ryzen 9 5950X 16-Core")
    }

    /// Rosetta reports "VirtualApple @ 2.50GHz processor". The unit must stop at the letters "GHz".
    func testRosettaProcessorNameDoesNotAttachProcessorToUnit() {
        let name = HCCPU.displayName(brand: "VirtualApple @ 2.50GHz processor", coresPerPackage: 8, packages: 1)
        XCTAssertEqual(name, "2.5 GHz 8-Core VirtualApple")
        XCTAssertFalse(name.contains("GHz processor"))
    }

    func testOpenCoreVersion() {
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("REL-100-2024-04-01"), "OpenCore 1.0.0 (Release)")
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("DBG-097-2023-12-04"), "OpenCore 0.9.7 (Debug)")
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("REL-104-2025-01-01"), "OpenCore 1.0.4 (Release)")
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("NPT-099-2024-01-01"), "OpenCore 0.9.9 (NOOPT)")
        // Placeholder and malformed builds have no version to show.
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("UNK-000-0000-00-00"), "OpenCore")
        XCTAssertEqual(HCBootloader.parseOpenCoreVersion("REL-"), "OpenCore")
        XCTAssertNil(HCBootloader.parseOpenCoreVersion("garbage"))
    }

    func testOCLPPlistParsing() {
        let full: [String: Any] = [
            "OpenCore Legacy Patcher": "2.1.0",
            "Commit URL": "https://github.com/dortania/OpenCore-Legacy-Patcher/commit/1a2b3c4d5e",
            "Time Patched": "2024-05-01 @ 12:00:00",
        ]
        XCTAssertEqual(HCVersion.parseOCLPInfo(from: full), "OCLP 2.1.0 (1a2b3c4) (2024-05-01 12:00:00)")

        let noCommit: [String: Any] = [
            "OpenCore Legacy Patcher": "2.1.0",
            "Time Patched": "2024-05-01 @ 12:00:00",
        ]
        let noCommitResult = HCVersion.parseOCLPInfo(from: noCommit)
        XCTAssertEqual(noCommitResult, "OCLP 2.1.0 (2024-05-01 12:00:00)")
        XCTAssertFalse(noCommitResult?.contains("()") ?? true, "Empty commit must not leave an empty pair of parentheses")

        XCTAssertNil(HCVersion.parseOCLPInfo(from: [:]))
        XCTAssertNil(HCVersion.parseOCLPInfo(from: ["OpenCore Legacy Patcher": ""]))
    }

    func testGPUProfilerJSONParsing() {
        let json = #"""
        {"SPDisplaysDataType": [
            {"sppci_model": "AMD Radeon Pro 5500M", "spdisplays_vram": "8 GB",
             "sppci_cores": "24", "spdisplays_mtlgpufamilysupport": "spdisplays_metal3"},
            {"sppci_model": "Intel UHD Graphics 630", "spdisplays_vram": "1536 MB",
             "sppci_cores": 12, "spdisplays_mtlgpufamilysupport": "spdisplays_metal2"},
            {"sppci_model": ""}
        ]}
        """#
        let gpus = HCGPU.shared.parseProfilerJSON(Data(json.utf8))
        XCTAssertEqual(gpus.count, 2, "Entries without a model are dropped")
        XCTAssertEqual(gpus[0].name, "AMD Radeon Pro 5500M")
        XCTAssertEqual(gpus[0].vram, "8 GB")
        XCTAssertEqual(gpus[0].cores, 24)
        XCTAssertEqual(gpus[0].metal, "Metal 3")
        XCTAssertEqual(gpus[1].cores, 12, "Numeric core counts are accepted too")
        XCTAssertEqual(gpus[1].metal, "Metal 2")

        XCTAssertEqual(HCGPU.shared.parseProfilerJSON(Data("not json".utf8)).count, 0)
        XCTAssertEqual(HCGPU.shared.parseProfilerJSON(Data()).count, 0)
        XCTAssertEqual(HCGPU.shared.parseProfilerJSON(Data(#"{"SPDisplaysDataType": []}"#.utf8)).count, 0)
    }

    func testProfilerValuesSkipEmptySlots() {
        let report = """
              BANK 0/ChannelA-DIMM0:
                  Size: Empty
                  Type: Empty
              BANK 1/ChannelA-DIMM1:
                  Size: 16 GB
                  Type: DDR4
                  Speed: 2667 MHz
        """
        XCTAssertEqual(profilerValues("Type", in: report), ["Empty", "DDR4"])
        XCTAssertEqual(profilerValues("Speed", in: report), ["2667 MHz"])
        XCTAssertEqual(profilerValues("Type", in: nil), [])
    }

    func testVersionComparison() {
        XCTAssertTrue(isVersion("3.1.0", atLeast: "3.0.0"))
        XCTAssertTrue(isVersion("v3.0", atLeast: "3.0.0"))
        XCTAssertFalse(isVersion("2.10.0", atLeast: "3.0"))
        XCTAssertEqual(compareVersionStrings("2.10", "2.9"), .orderedDescending)

        XCTAssertEqual(compareVersionStrings("v3.1.0", "3.1"), .orderedSame)
        XCTAssertEqual(compareVersionStrings("2.0.10", "2.0.9"), .orderedDescending)

        // Semver pre-releases sort before the final release and among themselves.
        XCTAssertEqual(compareVersionStrings("3.2.0-beta.1", "3.2.0"), .orderedAscending)
        XCTAssertEqual(compareVersionStrings("3.2.0-alpha.1", "3.2.0-beta.1"), .orderedAscending)
        XCTAssertEqual(compareVersionStrings("3.2.0-beta.2", "3.2.0-beta.10"), .orderedAscending)
    }

    func testTooltipTrimming() {
        XCTAssertEqual(trimmedTooltip("a\n\n  \nb\n"), "a\nb")
    }

    /// GitHub reports `"name": null` for releases created without a title; the
    /// update check must still decode them instead of silently giving up.
    func testReleaseDecodingToleratesMissingTitle() throws {
        let decoder = JSONDecoder()
        let titled = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"v3.2.0","name":"v3.2.0","assets":[]}"#.utf8))
        let untitled = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"v3.2.0","name":null,"assets":[]}"#.utf8))
        let omitted = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"v3.2.0","assets":[]}"#.utf8))
        XCTAssertEqual(titled.version, "3.2.0")
        XCTAssertEqual(untitled.version, "3.2.0")
        XCTAssertEqual(omitted.version, "3.2.0")

        let tagless = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"","name":null,"assets":[]}"#.utf8))
        XCTAssertNil(tagless.version)

        let nonNumeric = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"latest","name":"Nightly","assets":[]}"#.utf8))
        XCTAssertNil(nonNumeric.version)

        let prerelease = try decoder.decode(UpdateController.Release.self, from: Data(#"{"tag_name":"v3.2.0-beta.1","name":null,"assets":[]}"#.utf8))
        XCTAssertEqual(prerelease.version, "3.2.0-beta.1")
    }
}

final class CustomLogoTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CustomLogoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }

    /// Every test writes only into its own temp directory. The stored logo in Application Support is never a target.
    func testRejectsJPEGRenamedToPNG() throws {
        let url = tempDirectory.appendingPathComponent("photo.png")
        try writeImage(.jpeg, width: 1024, height: 1024, to: url)
        guard case .notPNG? = validationError(for: url) else {
            return XCTFail("A JPEG with a .png extension must be rejected as notPNG")
        }
    }

    /// ImageIO may open arbitrary bytes as a source with no type, so either rejection is correct here.
    func testRejectsTextFileRenamedToPNG() throws {
        let url = tempDirectory.appendingPathComponent("notes.png")
        try Data("this is not an image".utf8).write(to: url)
        guard let error = validationError(for: url) else { return }
        switch error {
        case .notPNG, .invalidImage:
            break
        default:
            XCTFail("A text file with a .png extension was rejected as \(error), expected notPNG or invalidImage")
        }
    }

    func testRejectsMissingFile() {
        let url = tempDirectory.appendingPathComponent("missing.png")
        guard case .invalidImage? = validationError(for: url) else {
            return XCTFail("A missing file must be rejected as invalidImage")
        }
    }

    func testRejectsSmallPNG() throws {
        let url = tempDirectory.appendingPathComponent("small.png")
        try writeImage(.png, width: 64, height: 64, to: url)
        guard case .wrongSize(let width, let height)? = validationError(for: url) else {
            return XCTFail("A 64x64 PNG must be rejected as wrongSize")
        }
        XCTAssertEqual(width, 64)
        XCTAssertEqual(height, 64)
    }

    func testRejectsNonSquarePNG() throws {
        let url = tempDirectory.appendingPathComponent("wide.png")
        try writeImage(.png, width: 1024, height: 512, to: url)
        guard case .wrongSize(let width, let height)? = validationError(for: url) else {
            return XCTFail("A 1024x512 PNG must be rejected as wrongSize")
        }
        XCTAssertEqual(width, 1024)
        XCTAssertEqual(height, 512)
    }

    func testRejectsOversizedFileBeforeReadingIt() throws {
        let url = tempDirectory.appendingPathComponent("huge.png")
        try Data(count: CustomLogoStore.maxFileBytes + 1).write(to: url)
        guard case .tooLarge? = validationError(for: url) else {
            return XCTFail("A file over the size limit must be rejected as tooLarge")
        }
    }

    func testErrorDescriptionsFormatCleanly() {
        let cases: [CustomLogoValidationError] = [
            .notPNG, .invalidImage, .tooLarge(maxMB: 20), .wrongSize(width: 64, height: 64), .saveFailed,
        ]
        for error in cases {
            let text = error.errorDescription ?? ""
            XCTAssertFalse(text.isEmpty, "\(error) has no description")
            XCTAssertFalse(text.contains("%"), "Unformatted specifier in \(error): \(text)")
        }
        // Substitution must reach the message, so the dimensions and limit show up in any locale.
        XCTAssertTrue(CustomLogoValidationError.wrongSize(width: 64, height: 64).errorDescription?.contains("64x64") == true)
        XCTAssertTrue(CustomLogoValidationError.tooLarge(maxMB: 20).errorDescription?.contains("20") == true)
    }

    /// Runs validation and returns the rejection. Also checks that a rejected file leaves the stored logo alone.
    private func validationError(for url: URL) -> CustomLogoValidationError? {
        let before = storedLogoModificationDate()
        do {
            _ = try CustomLogoStore.validateAndSave(from: url)
            XCTFail("\(url.lastPathComponent) was accepted")
            return nil
        } catch let error as CustomLogoValidationError {
            XCTAssertEqual(storedLogoModificationDate(), before, "A rejected file must not replace the stored logo")
            return error
        } catch {
            XCTFail("Unexpected error type: \(error)")
            return nil
        }
    }

    private func storedLogoModificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: CustomLogoConstants.storedLogoURL.path))?[.modificationDate] as? Date
    }

    private func writeImage(_ type: UTType, width: Int, height: Int, to url: URL) throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}

final class LocalizationTests: XCTestCase {
    /// printf-style specifiers: `%@`, `%d`, `%ld`, `%f`, `%.1f`, `%1$@`, and similar.
    private static let specifierPattern = try! NSRegularExpression(
        pattern: #"%(?:\d+\$)?[-+ 0#]*(?:\d+|\*)?(?:\.\d+)?(?:hh|h|ll|l|z|t|j|L)?[@dDuUxXoOfFeEgGcCsSpaA]"#
    )

    private func table(_ language: String) throws -> [String: String] {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language))
        return try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
    }

    private func keys(_ language: String) throws -> Set<String> {
        Set(try table(language).keys)
    }

    private func specifiers(in value: String) -> [String] {
        let text = value.replacingOccurrences(of: "%%", with: "")
        return Self.specifierPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    func testLanguagesShareKeys() throws {
        let english = try keys("en")
        XCTAssertFalse(english.isEmpty)
        for language in ["es", "fr"] {
            let other = try keys(language)
            XCTAssertEqual(english.subtracting(other), [], "missing in \(language)")
            XCTAssertEqual(other.subtracting(english), [], "extra in \(language)")
        }
    }

    func testSpecifierExtractorRecognizesCommonForms() {
        XCTAssertEqual(specifiers(in: "%@ %ld %d %f %.1f %1$@ 100%% done"), ["%@", "%ld", "%d", "%f", "%.1f", "%1$@"])
    }

    /// Translations may only reorder positional specifiers (`%1$@`). Other specifiers must keep their order.
    func testFormatSpecifiersMatchAcrossLanguages() throws {
        let english = try table("en")
        for language in ["es", "fr"] {
            let translated = try table(language)
            for (key, value) in english {
                guard let other = translated[key] else { continue }  // Missing keys are reported by testLanguagesShareKeys.
                let expected = specifiers(in: value)
                let actual = specifiers(in: other)
                let positional = expected.contains { $0.contains("$") }
                XCTAssertEqual(positional ? actual.sorted() : actual,
                               positional ? expected.sorted() : expected,
                               "\(key) specifiers differ in \(language)")
            }
        }
    }

    func testTooltipStringsHaveNoSurroundingWhitespace() throws {
        for language in ["en", "es", "fr"] {
            let tooltips = try table(language).filter { $0.key.hasPrefix("tooltip.") }
            XCTAssertFalse(tooltips.isEmpty, "No tooltip strings in \(language)")
            for (key, value) in tooltips {
                XCTAssertEqual(value, value.trimmingCharacters(in: .whitespacesAndNewlines), "\(key) in \(language)")
            }
        }
    }

    /// The logo error is formatted with `Int` (64-bit) values, so it must use `%ld`. `%d` reads only 32 bits.
    func testWrongSizeMessageUsesLongSpecifier() throws {
        for language in ["en", "es", "fr"] {
            let value = try XCTUnwrap(table(language)["settings.logo.error.wrong_size"], "missing in \(language)")
            XCTAssertTrue(value.contains("%ldx%ld"), "\(language) must use %ldx%ld, got: \(value)")
            XCTAssertFalse(value.contains("%d"), "\(language) must not use 32-bit %d")
        }
    }
}

final class LiveHardwareTests: XCTestCase {
    func testCollectorsReturnRealValues() {
        // The CPU fallback reads "Unknown" because displayName strips " CPU" from "Unknown CPU".
        XCTAssertFalse(HCCPU.shared.getCPU().contains("Unknown"), "CPU fell back to: \(HCCPU.shared.getCPU())")
        XCTAssertNotEqual(HCGPU.shared.getGPU(), "Unknown GPU")
        XCTAssertNotEqual(HCMacModel.shared.modelIdentifier, "Unknown")
        XCTAssertNotEqual(HCMacModel.shared.macName, "Unknown")
        XCTAssertNotEqual(HCStartupDisk.shared.getStartupDisk(), "/")
        XCTAssertFalse(HCDisplay.shared.getDisplaySnapshots().isEmpty)
        XCTAssertTrue(HCRAM.shared.getRam().contains("GB"))
    }

    func testHiddenSerialInfoOmitsHardwareUUID() throws {
        let platform = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if platform != 0 { IOObjectRelease(platform) } }
        let uuid = try XCTUnwrap(registryString(platform, kIOPlatformUUIDKey), "Hardware UUID unavailable")

        // The UUID must really be present when it is not hidden, or the check below proves nothing.
        XCTAssertTrue(HCSerialNumber.shared.getSerialNumberInfo().contains(uuid))

        let hidden = HCSerialNumber.shared.getSerialNumberInfo(hideSensitive: true)
        XCTAssertFalse(hidden.contains(uuid))
        XCTAssertFalse(hidden.contains("Hardware UUID"))
    }
}

/// Every image name the UI asks for must exist in the app's asset catalog.
final class AssetIntegrityTests: XCTestCase {
    private let osImages = ["Monterey", "Ventura", "Sonoma", "Sequoia", "Tahoe", "Golden Gate", "Unknown"]
    private let storageOSes = ["Monterey", "Ventura", "Sonoma", "Sequoia", "Tahoe", "Golden Gate"]
    private let deviceImages = ["SSD", "HDD", "LG4K", "appledisp", "genericLCD", "ipad", "macbook"]

    func testEveryOSImageLoads() {
        XCTAssertTrue(osImages.contains(HCVersion.shared.getOSImageName()), "Live OS image \(HCVersion.shared.getOSImageName()) is not in the list")
        for name in osImages {
            XCTAssertNotNil(NSImage(named: name), "Missing OS image: \(name)")
        }
    }

    func testEveryStorageIconComboLoads() {
        for os in storageOSes {
            for location in ["Internal", "External"] {
                for medium in ["SSD", "HDD"] {
                    let name = "\(os) \(location) \(medium)"
                    XCTAssertNotNil(NSImage(named: name), "Missing storage icon: \(name)")
                }
            }
        }
    }

    func testDeviceIconsLoad() {
        for name in deviceImages {
            XCTAssertNotNil(NSImage(named: name), "Missing device icon: \(name)")
        }
    }
}
