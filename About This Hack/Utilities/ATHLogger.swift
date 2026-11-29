import Foundation
import os

/// Unified logging with one category per app area. Debug messages are compiled
/// into Debug builds only, so Release never pays to format them.
///
/// Pass sensitive values (paths, serial numbers) as `privateDetail`. They are
/// logged with `.private` privacy, so they stay out of public sysdiagnose logs.
enum ATHLogger {
    enum Category: String, CaseIterable {
        case ui = "UI", data = "Data", hardware = "Hardware", system = "System", general = "General"
    }

    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.0xCUBE.About-This-Hack"

    /// One Logger per category, created once.
    private static let loggers: [Category: Logger] = Dictionary(uniqueKeysWithValues: Category.allCases.map {
        ($0, Logger(subsystem: subsystem, category: $0.rawValue))
    })

    static func debug(_ message: @autoclosure () -> String, category: Category = .general, privateDetail: String? = nil) {
        #if DEBUG
        log(.debug, message(), privateDetail, category)
        #endif
    }

    static func info(_ message: @autoclosure () -> String, category: Category = .general, privateDetail: String? = nil) {
        log(.info, message(), privateDetail, category)
    }

    static func warning(_ message: @autoclosure () -> String, category: Category = .general, privateDetail: String? = nil) {
        log(.default, message(), privateDetail, category)
    }

    static func error(_ message: @autoclosure () -> String, category: Category = .general, privateDetail: String? = nil) {
        log(.error, message(), privateDetail, category)
    }

    private static func log(_ type: OSLogType, _ message: String, _ detail: String?, _ category: Category) {
        guard let logger = loggers[category] else { return }
        if let detail {
            logger.log(level: type, "\(message, privacy: .public) \(detail, privacy: .private)")
        } else {
            logger.log(level: type, "\(message, privacy: .public)")
        }
    }
}
