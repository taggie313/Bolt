import SwiftUI
import GodoxKit

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                header
                DevicePanel()
                if model.identity != nil { FirmwarePanel() }
                Spacer(minLength: 0)
                footer
            }
            .padding(24)
        }
        .frame(minWidth: 620, minHeight: 540)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showingPlan) { PlanSheet() }
        .alert("Write firmware to \(model.deviceName)?", isPresented: $model.confirmingUpdate) {
            Button(L.t("action.cancel"), role: .cancel) { }
            Button(L.t("action.update")) { model.startUpdate() }
        } message: {
            Text("""
            \(model.selectedFirmware?.name ?? "") will be written to the connected \
            flash. Do not unplug it or put the Mac to sleep. If the update is \
            interrupted, the flash may stop working. Use only official firmware.
            """)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            HStack(spacing: 9) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text(L.t("app.name"))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text(L.t("app.tagline"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkFaint)
                    .padding(.leading, 2)
            }
            Spacer()
            Button(L.t("action.rescan")) { model.rescan() }.disabled(model.updating || model.downloading)
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    @ViewBuilder
    private var footer: some View {
        if case .failed(let message) = model.stage {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.bad)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.bad.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Theme.bad.opacity(0.28), lineWidth: 1))
        }
    }
}

// MARK: - Device

struct DevicePanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Panel {
            if let id = model.identity {
                connected(id)
            } else {
                waiting
            }
        }
    }

    private func connected(_ id: DeviceIdentity) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.13)).frame(width: 52, height: 52)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(id.deviceID)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    Text(id.info.product)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.inkFaint)
                }
                Spacer()
                Pill(text: L.t("device.connected"))
            }

            Divider().overlay(Theme.hairline)

            HStack(alignment: .top, spacing: 34) {
                field(L.t("device.generation"), model.generationName)
                field(L.t("device.serial"), id.info.serialNumber)
                field("USB", String(format: "%04x:%04x", id.info.vendorID, id.info.productID))
                if let written = model.lastWrittenSummary {
                    field(L.t("device.lastwritten"), written)
                }
                Spacer()
            }
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Theme.label(label)
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.ink)
        }
    }

    private var waiting: some View {
        HStack(alignment: .top, spacing: 18) {
            ZStack {
                Circle().strokeBorder(Theme.hairline, lineWidth: 1).frame(width: 52, height: 52)
                Image(systemName: "bolt.slash")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.inkFaint)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(model.stage == .identifying ? L.t("status.identifying") : L.t("device.waiting"))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                VStack(alignment: .leading, spacing: 5) {
                    Theme.label(L.t("hint.title"))
                    Text(L.t("hint.body"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
        }
    }
}

// MARK: - Firmware

struct FirmwarePanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Theme.label(model.selectedFirmware == nil ? L.t("firmware.latest") : "Selected firmware")
                    if model.selectedFirmware == nil {
                        switch model.updateAvailable {
                        case .some(true):  Pill(text: L.t("firmware.available"), tint: Theme.accent)
                        case .some(false): Pill(text: L.t("firmware.uptodate"))
                        case nil:          EmptyView()
                        }
                    }
                    Spacer()
                    if model.selectedFirmware == nil, let entry = model.catalogEntry {
                        Text("\(L.t("firmware.released")) \(entry.formattedReleaseDate)")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.inkFaint)
                    }
                }

                if let version = model.selectedFirmware?.version ?? model.catalogEntry?.version {
                    HStack(alignment: .center, spacing: 12) {
                        Text(version)
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.accent)
                        if let fw = model.selectedFirmware {
                            Text(fw.name)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.inkFaint)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                    }
                    if let entry = model.catalogEntry, version == entry.version, !entry.updateNotes.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Theme.label(L.t("firmware.notes"))
                            Text(entry.updateNotes)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else if let err = model.catalogError {
                    Text(err).font(.system(size: 12)).foregroundStyle(Theme.inkFaint)
                } else {
                    Text("…").foregroundStyle(Theme.inkFaint)
                }

                if let fw = model.selectedFirmware {
                    HStack(spacing: 22) {
                        stat("\(fw.blockCount)", L.t("blocks"))
                        stat(String(format: "%.0f KB", Double(fw.byteCount) / 1024), "payload")
                        Spacer()
                    }
                }

                Text(L.t("hint.battery"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkFaint)

                actions
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.ink)
            Theme.label(label)
        }
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button(L.t("firmware.choose")) { model.chooseFirmware() }
                    .buttonStyle(SecondaryButtonStyle())
                if model.catalogDownloadURL != nil {
                    Button(model.downloading ? "Downloading…" : "Get Latest from Godox") {
                        model.downloadLatest()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(model.downloading)
                }
                Spacer()
            }

            .disabled(model.updating || model.downloading)

            if model.supportsWrites {
                if case .updating(let block, let total) = model.stage {
                    VStack(alignment: .leading, spacing: 7) {
                        ProgressView(value: Double(block), total: Double(total))
                            .tint(Theme.accent)
                        HStack {
                            Text("\(L.t("status.writing")) \(block)/\(total) \(L.t("blocks"))")
                            Spacer()
                            Text("\(total > 0 ? block * 100 / total : 0)%")
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.inkMuted)
                        Text("Do not unplug the flash.")
                            .font(.system(size: 11)).foregroundStyle(Theme.accent)
                    }
                } else if model.stage == .finished {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good)
                        Text(L.t("status.done")).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 10)
                } else {
                    Button(L.t("action.update")) { model.confirmingUpdate = true }
                        .buttonStyle(PrimaryButtonStyle(enabled: model.canWrite))
                        .disabled(!model.canWrite)
                }
            } else {
                Button("Preview Update Plan") { model.showingPlan = true }
                    .buttonStyle(PrimaryButtonStyle(enabled: model.selectedFirmware != nil))
                    .disabled(model.selectedFirmware == nil)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(Theme.inkFaint).font(.system(size: 11))
                    Text("This beta supports firmware writes only on the standard iT32.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Plan inspector

struct PlanSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let frames = model.plannedFrames()
        let commands = frames.filter(\.hasCommandHeader).count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Update Plan")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button("Done") { model.showingPlan = false }
                    .buttonStyle(SecondaryButtonStyle())
            }
            HStack(spacing: 26) {
                planStat("\(frames.count)", "frames")
                planStat("\(commands)", "commands")
                planStat("\(frames.count - commands)", "bulk data")
                planStat("\(frames.count * 64 / 1024) KB", "on the wire")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(frames.prefix(24).enumerated()), id: \.offset) { i, f in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(f.hasCommandHeader
                                 ? "[\(i)] command 0x\(String(format: "%02x", f.rawCommand))"
                                 : "[\(i)] bulk data")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(f.hasCommandHeader ? Theme.accent : Theme.inkFaint)
                            Text(f.hexDump)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Theme.inkMuted)
                        }
                    }
                }
                .padding(12)
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.35)))
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    private func planStat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(v).font(.system(size: 15, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.ink)
            Theme.label(l)
        }
    }
}
