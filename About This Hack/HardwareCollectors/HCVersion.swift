import Foundation

enum MacOSVersion {
    case monterey, ventura, sonoma, sequoia, tahoe, goldenGate, unknown
}

/// macOS version, build, SIP and OpenCore details. Everything here is fixed for the
/// life of the app, so it is read once in `init` and `getOSBuildInfo()` is a plain read.
final class HCVersion: @unchecked Sendable {
    static let shared = HCVersion()

    /// Flags `csrutil disable` clears. A config that has all of them set is fully disabled.
    private static let sipDisabledMask: UInt32 = 0x67

    let osPrefix = "macOS"
    let osNumber: String
    let osBuildNumber: String
    let osVersion: MacOSVersion
    private let osBuildInfo: String

    private init() {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        osNumber = version.patchVersion == 0
            ? "\(version.majorVersion).\(version.minorVersion)"
            : "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        osBuildNumber = getSysctlValueByKey(inputKey: "kern.osversion")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown"

        switch version.majorVersion {
        case 27: osVersion = .goldenGate
        case 26: osVersion = .tahoe
        case 15: osVersion = .sequoia
        case 14: osVersion = .sonoma
        case 13: osVersion = .ventura
        case 12: osVersion = .monterey
        default: osVersion = .unknown
        }

        osBuildInfo = [
            getSysctlValueByKey(inputKey: "kern.version")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            Self.sipStatus(),
            Self.oclpInfo(),
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }

    /// Marketing name, or an empty string for unknown releases.
    var osName: String {
        osVersion == .unknown ? "" : getOSImageName()
    }

    /// Asset name of the release artwork.
    func getOSImageName() -> String {
        switch osVersion {
        case .monterey: return "Monterey"
        case .ventura: return "Ventura"
        case .sonoma: return "Sonoma"
        case .sequoia: return "Sequoia"
        case .tahoe: return "Tahoe"
        case .goldenGate: return "Golden Gate"
        case .unknown: return "Unknown"
        }
    }

    /// Kernel version, SIP status, and OpenCore details, one per line.
    func getOSBuildInfo() -> String {
        osBuildInfo
    }

    private static func sipStatus() -> String {
        typealias CSRGetActiveConfig = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32
        let unknown = NSLocalizedString("version.sip_unknown", comment: "SIP status could not be read")

        // A missing symbol or a failing call is "unknown", never "enabled".
        guard let symbol = dlsym(RTLD_DEFAULT, "csr_get_active_config") else {
            return unknown
        }
        var config: UInt32 = 0
        guard unsafeBitCast(symbol, to: CSRGetActiveConfig.self)(&config) == 0 else {
            return unknown
        }

        if config == 0 {
            return NSLocalizedString("version.sip_enabled", comment: "SIP is fully enabled")
        }
        let hex = String(format: "(0x%08x)", config)
        let key = (config & Self.sipDisabledMask) == Self.sipDisabledMask ? "version.sip_disabled" : "version.sip_partial"
        return "\(NSLocalizedString(key, comment: "SIP status with its raw configuration")) \(hex)"
    }

    private static func oclpInfo() -> String {
        guard let plist = NSDictionary(contentsOfFile: InitGlobVar.oclpXmlFilePath) as? [String: Any] else {
            return ""
        }
        return parseOCLPInfo(from: plist) ?? ""
    }

    /// "OCLP 2.1.0 (1a2b3c4) (2024-05-01 12:00:00)". Parts that are missing are left out.
    static func parseOCLPInfo(from plistDict: [String: Any]) -> String? {
        guard let version = (plistDict["OpenCore Legacy Patcher"] as? String)?.nilIfEmpty else {
            return nil
        }

        // The commit hash is the last path component of the commit URL.
        let commit = (plistDict["Commit URL"] as? String)?
            .split(separator: "/").last
            .map { String($0.prefix(7)) } ?? ""
        let date = ((plistDict["Time Patched"] as? String) ?? "")
            .replacingOccurrences(of: "@", with: "")
            .collapsingWhitespace

        return [
            "OCLP \(version)",
            commit.isEmpty ? nil : "(\(commit))",
            date.isEmpty ? nil : "(\(date))",
        ]
        .compactMap { $0 }
        .joined(separator: " ")
    }
}

extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }

    /// Collapses runs of whitespace into single spaces.
    var collapsingWhitespace: String {
        split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
