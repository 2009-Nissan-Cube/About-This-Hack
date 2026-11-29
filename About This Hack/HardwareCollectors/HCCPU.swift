import Foundation

final class HCCPU: @unchecked Sendable {
    static let shared = HCCPU()
    static let isAppleSilicon = getSysctlIntByKey("hw.optional.arm64") == 1

    /// Display name, e.g. "Apple M4 Pro (14-Core)" or "3.6 GHz 8-Core Intel Core i9-9900K".
    private let name: String
    /// Core layout, frequency, and cache sizes, one per line.
    private let details: String

    private init() {
        let brand = getSysctlValueByKey(inputKey: "machdep.cpu.brand_string")?.collapsingWhitespace.nilIfEmpty ?? "Unknown CPU"
        let packages = max(getSysctlIntByKey("hw.packages") ?? 1, 1)
        let cores = (getSysctlIntByKey("hw.physicalcpu") ?? 0) / packages
        name = Self.displayName(brand: brand, coresPerPackage: cores, packages: packages)
        details = Self.detailLines()
        ATHLogger.debug(String(format: NSLocalizedString("log.cpu.brand", comment: "CPU Brand"), name), category: .hardware)
    }

    static func displayName(brand: String, coresPerPackage cores: Int, packages: Int) -> String {
        var model = brand
        for noise in ["(R)", "(TM)", "(tm)", " CPU", " Processor"] {
            model = model.replacingOccurrences(of: noise, with: "")
        }

        // "Intel Core i9-9900K @ 3.60GHz" -> "3.6 GHz" + "Intel Core i9-9900K"
        var frequency = ""
        if let at = model.range(of: "@") {
            let raw = model[at.upperBound...].trimmingCharacters(in: .whitespaces)
            let number = raw.prefix { $0.isNumber || $0 == "." }
            if let value = Double(number) {
                // Only the leading letters are the unit: "2.50GHz processor" -> "GHz".
                let unit = raw.dropFirst(number.count).prefix { $0.isLetter }
                frequency = String(format: "%g %@", value, unit.isEmpty ? "GHz" : String(unit))
            }
            model = String(model[..<at.lowerBound])
        }
        model = model.collapsingWhitespace

        let hasCoreCount = model.range(of: "-Core", options: .caseInsensitive) != nil
        let coreLabel = cores > 0 && !hasCoreCount ? "\(cores)-Core" : ""
        let packagePrefix = packages > 1 ? "\(packages) x " : ""

        if model.hasPrefix("Apple") {
            return coreLabel.isEmpty ? packagePrefix + model : "\(packagePrefix)\(model) (\(coreLabel))"
        }
        return packagePrefix + [frequency, coreLabel, model].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Core counts, nominal frequency, and cache sizes. All values come from sysctl, so they are locale-independent.
    private static func detailLines() -> String {
        var lines = [
            "\(getSysctlIntByKey("hw.physicalcpu") ?? 0) physical, \(getSysctlIntByKey("hw.logicalcpu") ?? 0) logical cores",
        ]

        // Apple silicon reports one entry per performance level (Performance, Efficiency, and Super on M6).
        for level in 0..<max(getSysctlIntByKey("hw.nperflevels") ?? 0, 0) {
            guard let levelName = getSysctlValueByKey(inputKey: "hw.perflevel\(level).name")?.nilIfEmpty,
                  let count = getSysctlIntByKey("hw.perflevel\(level).physicalcpu") else {
                continue
            }
            lines.append("\(levelName): \(count)")
        }

        // Intel reports the nominal frequency in hertz.
        if let hertz = getSysctlIntByKey("hw.cpufrequency"), hertz > 0 {
            lines.append(String(format: "%g GHz", Double(hertz) / 1_000_000_000))
        }
        if let l2 = getSysctlIntByKey("hw.l2cachesize"), l2 > 0 {
            lines.append("L2 Cache: \(formatCacheSize(l2))")
        }
        if let l3 = getSysctlIntByKey("hw.l3cachesize"), l3 > 0 {
            lines.append("L3 Cache: \(formatCacheSize(l3))")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatCacheSize(_ bytes: Int) -> String {
        bytes >= 1_048_576
            ? String(format: "%g MB", Double(bytes) / 1_048_576)
            : "\(bytes / 1024) KB"
    }

    func getCPU() -> String {
        name
    }

    /// Core layout, frequency, and cache sizes. Computed once; the CPU never changes while the app runs.
    func getCPUInfo() -> String {
        details
    }
}
