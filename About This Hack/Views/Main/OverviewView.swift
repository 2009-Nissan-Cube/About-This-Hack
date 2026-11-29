import AppKit
import SwiftUI

struct OverviewView: View {
    @ObservedObject var viewModel: MainViewModel
    @AppStorage(MainPreferences.hideSerial) private var isSerialHidden = false

    private var snapshot: OverviewSnapshot {
        viewModel.overview
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 30) {
                logo

                VStack(alignment: .leading, spacing: 0) {
                    titleBlock

                    VStack(alignment: .leading, spacing: 5) {
                        Text(snapshot.macModelTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(snapshot.macModelTooltip)

                        SpecTable(rows: specRows) { row in
                            specValue(row)
                        }
                    }
                    .padding(.top, 14)

                    buttons
                        .padding(.top, 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 48)
            .padding(.trailing, 24)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            MainFooter()
                .padding(.bottom, 12)
        }
    }

    private var logo: some View {
        Image(nsImage: viewModel.logo)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: 160, height: 160)
            .shadow(color: Color.black.opacity(0.24), radius: 3, x: 0, y: 1)
            .accessibilityLabel(snapshot.osName.isEmpty ? snapshot.osPrefix : "\(snapshot.osPrefix) \(snapshot.osName)")
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text(snapshot.osPrefix).font(.system(size: 25, weight: .bold))
                + Text(snapshot.osName.isEmpty ? "" : " \(snapshot.osName)").font(.system(size: 25)))
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            Text(snapshot.osVersionString)
                .font(.system(size: 11, weight: .semibold))
                .help(snapshot.osBuildTooltip)
        }
    }

    private var specRows: [SpecRow] {
        [
            SpecRow(id: "processor", title: L("overview.label.processor", comment: "Processor label"),
                    value: snapshot.cpu, tooltip: snapshot.cpuTooltip),
            SpecRow(id: "memory", title: L("overview.label.memory", comment: "Memory label"),
                    value: snapshot.memory,
                    tooltip: isSerialHidden ? snapshot.memoryTooltipRedacted : snapshot.memoryTooltip),
            SpecRow(id: "startupDisk", title: L("overview.label.startup_disk", comment: "Startup Disk label"),
                    value: snapshot.startupDisk, tooltip: snapshot.startupDiskTooltip),
            SpecRow(id: "display", title: L("overview.label.display", comment: "Display label"),
                    value: snapshot.displaySummary, tooltip: snapshot.displayTooltip),
            SpecRow(id: "graphics", title: L("overview.label.graphics", comment: "Graphics label"),
                    value: snapshot.graphics, tooltip: snapshot.graphicsTooltip),
            SpecRow(id: "serial", title: L("overview.label.serial_number", comment: "Serial Number label"),
                    value: isSerialHidden ? "••••••••••••" : snapshot.serialNumber,
                    tooltip: isSerialHidden ? snapshot.serialTooltipRedacted : snapshot.serialTooltip),
            SpecRow(id: "bootloader", title: L("overview.label.bootloader", comment: "Bootloader label"),
                    value: snapshot.bootloader, tooltip: snapshot.bootloaderTooltip)
        ]
    }

    @ViewBuilder
    private func specValue(_ row: SpecRow) -> some View {
        if row.id == "serial" {
            HStack(spacing: 6) {
                SpecValue(row: row)
                    .contextMenu {
                        copyMenuItem(row.value)
                        Button(toggleTitle, action: toggleSerial)
                    }
                    .accessibilityAction(named: Text(toggleTitle), toggleSerial)

                Button(action: toggleSerial) {
                    Image(systemName: isSerialHidden ? "eye" : "eye.slash")
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help(toggleTitle)
                .accessibilityLabel(toggleTitle)
            }
        } else {
            SpecValue(row: row)
                .contextMenu { copyMenuItem(row.value) }
        }
    }

    private var buttons: some View {
        HStack(spacing: 14) {
            Button(L("overview.button.system_report", comment: "System Report button"), action: openSystemReport)
                .help(trimmedTooltip(L("tooltip.sysinfo", comment: "System Info button tooltip")))

            Button(L("overview.button.software_update", comment: "Software Update button"), action: openSoftwareUpdate)
                .help(trimmedTooltip(L("tooltip.softupd", comment: "Software Update button tooltip")))
        }
        .controlSize(.small)
    }

    private var toggleTitle: String {
        L(isSerialHidden ? "overview.show_serial" : "overview.hide_serial", comment: "Serial number visibility toggle")
    }

    private func toggleSerial() {
        isSerialHidden.toggle()
    }

    private func openSystemReport() {
        openApplication(bundleIdentifier: "com.apple.SystemProfiler", fallbackFilePaths: [InitGlobVar.systemReportSP])
    }

    private func openSoftwareUpdate() {
        let opened = openSystemSettingsPane(
            venturaURL: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension",
            legacyURLs: ["x-apple.systempreferences:com.apple.preferences.softwareupdate"],
            fallbackFilePaths: [InitGlobVar.softwareUpdateSP]
        )
        if !opened {
            openApplication(bundleIdentifier: "com.apple.AppStore", fallbackFilePaths: ["/System/Applications/App Store.app"])
        }
    }
}
