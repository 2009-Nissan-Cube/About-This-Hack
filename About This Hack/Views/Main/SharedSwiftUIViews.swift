import AppKit
import SwiftUI

func L(_ key: String, comment: String = "") -> String {
    NSLocalizedString(key, comment: comment)
}

/// Tooltip text without blank lines.
func trimmedTooltip(_ tooltip: String) -> String {
    tooltip.components(separatedBy: .newlines)
        .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        .joined(separator: "\n")
}

func namedImage(_ imageName: String, fallback: String? = nil) -> NSImage {
    if let image = NSImage(named: imageName) {
        return image
    }

    if let fallback, let image = NSImage(named: fallback) {
        return image
    }

    return NSImage(size: NSSize(width: 1, height: 1))
}

/// "Copy" menu item that writes `value` to the pasteboard.
func copyMenuItem(_ value: String) -> some View {
    Button(L("overview.copy", comment: "Copy menu item")) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}

/// One line of a spec table.
struct SpecRow: Identifiable {
    let id: String
    let title: String
    let value: String
    var tooltip = ""
}

/// Widest label in a table, reported up so macOS 12 can align the value column.
struct SpecLabelWidthKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Key/value rows that share one label column, sized to the longest translated label.
/// macOS 13+ uses a Grid. macOS 12 measures the labels and pads them to the widest one.
struct SpecTable<Value: View>: View {
    let rows: [SpecRow]
    @ViewBuilder let value: (SpecRow) -> Value
    @State private var labelWidth: CGFloat = 0

    var body: some View {
        if #available(macOS 13.0, *) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
                ForEach(rows) { row in
                    GridRow {
                        SpecLabel(title: row.title)
                        value(row)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(rows) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        SpecLabel(title: row.title, width: labelWidth > 0 ? labelWidth : nil)
                        value(row)
                    }
                }
            }
            .onPreferenceChange(SpecLabelWidthKey.self) { labelWidth = $0 }
        }
    }
}

/// Row title. It sizes to its own text, so it never truncates. Its width feeds `SpecTable` on macOS 12.
struct SpecLabel: View {
    let title: String
    var width: CGFloat?

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .frame(width: width, alignment: .leading)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: SpecLabelWidthKey.self, value: proxy.size.width)
            })
            .accessibilityHidden(true)
    }
}

/// Value cell: selectable, with the row title as its accessibility label. Callers add context-menu items.
struct SpecValue: View {
    let row: SpecRow

    private var text: String {
        row.value.isEmpty ? "—" : row.value
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.92)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .help(trimmedTooltip(row.tooltip))
            .accessibilityLabel(row.title)
            .accessibilityValue(text)
    }
}

/// Rounded, subtly tinted container for grouping related content in a tab.
struct SurfaceCard<Content: View>: View {
    let padding: CGFloat
    private let content: () -> Content

    init(padding: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            )
    }
}

struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.secondary)
    }
}

struct MainFooter: View {
    var body: some View {
        Text(L("main.footer", comment: "Main window footer"))
            .font(.system(size: 10))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
    }
}
