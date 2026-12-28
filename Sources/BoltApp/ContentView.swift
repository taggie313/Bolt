import SwiftUI
import GodoxKit

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Label("Bolt", systemImage: "bolt.fill")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Spacer()
                if !model.busy {
                    Button(copyText("Rescan USB", "重新扫描 USB")) { model.rescan() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            if model.updating || model.showingResult {
                TransferPanel()
            } else if let id = model.identity {
                DeviceSummary(id: id)
                FirmwarePanel()
            } else {
                Panel {
                    VStack(alignment: .leading, spacing: 14) {
                        if case .failed(let message) = model.stage {
                            Label(message, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Theme.bad)
                        } else {
                            Text(L.t(model.stage == .identifying ? "status.identifying" : "device.waiting"))
                                .font(.title2.bold())
                        }
                        Text(L.t("hint.title")).bold()
                        Text(L.t("hint.body")).foregroundStyle(Theme.inkMuted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer()
            }
        }
        .padding(24)
        .frame(minWidth: 580, idealWidth: 620, minHeight: 540, idealHeight: 610)
        .background(Theme.background)
        .foregroundStyle(Theme.ink)
        .preferredColorScheme(.dark)
        .sheet(item: Binding(get: { model.flow.review }, set: { if $0 == nil { model.cancelReview() } })) {
            InstallReview(selection: $0)
        }
        .sheet(isPresented: $model.showingPlan) { PlanSheet() }
    }
}

private struct DeviceSummary: View {
    @EnvironmentObject var model: AppModel
    let id: DeviceIdentity
    var body: some View {
        Panel {
            HStack(spacing: 14) {
                Image(systemName: "bolt.fill").font(.title).foregroundStyle(Theme.accent)
                    .frame(width: 48, height: 48).background(Theme.accent.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(id.deviceID).font(.title.bold())
                    if let last = model.lastWrittenSummary {
                        Text(copyText("Last written by Bolt · \(last)", "Bolt 上次写入 · \(last)"))
                            .foregroundStyle(Theme.inkMuted)
                    }
                    Text(copyText("Check Device Info on the flash for its installed version.",
                                  "请在闪光灯的设备信息中查看当前版本。"))
                        .foregroundStyle(Theme.inkMuted)
                }
                Spacer()
                Pill(text: L.t("device.connected"))
            }
        }
    }
}

private struct FirmwarePanel: View {
    @EnvironmentObject var model: AppModel
    private var version: String { model.catalogEntry?.version ?? "" }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if !model.supportsWrites {
                            Text(copyText("Inspection only · This beta writes only to a standard iT32.",
                                          "仅可查看 · 此版本仅支持写入标准版 iT32。")).bold()
                        }
                        if case .failed(let message) = model.stage {
                            Label(copyText("No firmware written. \(message)", "未写入固件。\(message)"),
                                  systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Theme.bad)
                        }
                        catalog
                        if let fw = model.inspection {
                            Text(fw.name)
                            Button(copyText("Inspect transfer plan", "查看传输计划")) { model.showingPlan = true }
                        }
                        details
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 3)
                }
                Divider()
                actions
            }
        }
    }

    @ViewBuilder private var catalog: some View {
        if let entry = model.catalogEntry {
            Text(copyText("Latest from Godox", "神牛最新版本")).foregroundStyle(Theme.inkMuted)
            HStack(alignment: .firstTextBaseline) {
                Text(entry.version).font(.system(size: 30, weight: .bold, design: .rounded))
                Text(entry.formattedReleaseDate).foregroundStyle(Theme.inkMuted)
            }
            if model.updateAvailable == false {
                Text(copyText("No newer release since Bolt’s last transfer.", "暂无比 Bolt 上次写入更新的版本。"))
            }
            if !entry.updateNotes.isEmpty {
                DisclosureGroup(copyText("What’s new in \(version)", "\(version) 更新内容")) {
                    Text(entry.updateNotes).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.inkMuted).padding(.top, 6)
                }
            }
        } else if model.loadingCatalog {
            ProgressView(copyText("Checking Godox for firmware…", "正在查询神牛固件…"))
        } else {
            Text(model.catalogError == nil
                 ? copyText("No catalog entry for this model.", "目录中没有此型号。")
                 : copyText("Couldn’t reach the Godox catalog.", "无法访问神牛固件目录。"))
                .font(.headline)
            if let error = model.catalogError { Text(error).foregroundStyle(Theme.inkMuted) }
            Text(copyText("You can still use a saved or local file.", "仍可使用存档或本地文件。"))
        }
    }

    @ViewBuilder private var details: some View {
        if !model.history.isEmpty {
            DisclosureGroup(copyText("Archived release notes", "存档更新说明")) {
                ForEach(model.history, id: \.id) { entry in
                    Text("\(entry.versionRaw) · \(entry.notes)")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
                }
            }
        }
        if let info = model.identity?.info {
            DisclosureGroup(copyText("Device details", "设备详情")) {
                Text("\(model.generationName) · \(info.product) · \(L.t("device.serial")) \(info.serialNumber) · USB \(info.match.description)")
                    .font(.body.monospaced()).textSelection(.enabled)
            }.foregroundStyle(Theme.inkMuted)
        }
    }

    private var noNewRelease: Bool {
        model.updateAvailable == false && model.supportsWrites && model.flow.selection == nil
    }

    private var savedLatest: FirmwareFile? {
        guard noNewRelease, model.deviceRecord?.lastFlashedVersion == version else { return nil }
        return model.saved.first { $0.version == version }
    }

    @ViewBuilder private var actions: some View {
        if model.downloading {
            ProgressView(copyText("Downloading and checking \(version)…", "正在下载并检查 \(version)…"))
                .frame(maxWidth: .infinity)
        } else {
            if let file = model.flow.selection?.firmware {
                Text(copyText("\(file.version) is ready for review. Nothing has been written.",
                              "\(file.version) 已准备好供检查。尚未写入。"))
            } else if savedLatest != nil {
                Text(copyText("To reinstall, review the saved file first.", "如需重新安装，请先检查本机存档。"))
                    .foregroundStyle(Theme.inkMuted)
            } else if noNewRelease {
                Text(copyText("Use Other versions to reinstall or choose a file.", "如需重新安装或选择文件，请使用其他版本。"))
                    .foregroundStyle(Theme.inkMuted)
            } else if model.supportsWrites && model.catalogEntry != nil {
                Text(copyText("Downloading won’t change your flash. You’ll review the file before installing.",
                              "下载不会更改闪光灯。安装前可检查文件。"))
                    .foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 14) {
                if let file = model.flow.selection?.firmware {
                    Button(copyText("Review \(file.version)", "检查 \(file.version)")) { model.reviewAgain() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if let file = savedLatest {
                    Button(copyText("Review saved \(version)", "检查本机存档 \(version)")) { model.chooseSaved(file) }
                        .buttonStyle(PrimaryButtonStyle())
                } else if model.catalogEntry != nil && !noNewRelease {
                    Button(copyText("Download \(version)", "下载 \(version)")) { model.downloadLatest() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if model.catalogEntry == nil && !model.loadingCatalog {
                    Button(copyText("Retry catalog", "重试目录")) { model.retryCatalog() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Menu(copyText("Other versions", "其他版本")) {
                    if model.flow.selection != nil || noNewRelease, model.catalogEntry != nil {
                        Button(copyText("Download \(version) from Godox", "从神牛下载 \(version)")) { model.downloadLatest() }
                    }
                    ForEach(Array(model.saved.enumerated()), id: \.offset) { _, file in
                        Button(copyText("\(file.version) · Saved on this Mac", "\(file.version) · 本机存档")) {
                            model.chooseSaved(file)
                        }
                    }
                    Divider()
                    Button(copyText("Choose local .bin file…", "选择本地 .bin 文件…")) { model.chooseFirmware() }
                }.fixedSize().controlSize(.large).tint(noNewRelease ? Theme.accent : nil)
            }
        }
    }
}

struct InstallReview: View {
    @EnvironmentObject var model: AppModel
    let selection: InstallFlow.Selection
    private var version: String { selection.firmware.version }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(copyText("Review installation", "确认安装"), systemImage: "bolt.fill")
                .foregroundStyle(Theme.accent).font(.headline)
            Text("\(model.deviceName)  ·  \(version)").font(.title.bold())
            Text("\(selection.source.label) · \(selection.firmware.name)").textSelection(.enabled)
            Label(copyText("Model, size and checksum match.", "型号、大小及校验和匹配。"),
                  systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
            if let latest = model.catalogEntry?.version, FirmwareVersion(version) < FirmwareVersion(latest) {
                Text(copyText("Older than the latest release (\(latest)).", "早于最新版本（\(latest)）。"))
                    .foregroundStyle(Theme.accent).bold()
            }
            if let last = model.deviceRecord?.knownVersion, FirmwareVersion(version) <= last {
                Text(copyText("Bolt last wrote \(last). Check the version on your flash before continuing.",
                              "Bolt 上次写入 \(last)。继续前请检查闪光灯上的版本。")).bold()
            }
            Text(copyText("Confirm this is a standard iT32 and the file came from Godox. Check the battery before installing.",
                          "请确认设备为标准版 iT32，文件来自神牛，并检查电量。"))
            Text(copyText("Keep the Mac awake and USB connected. An interrupted installation may leave the flash unusable.",
                          "请保持 Mac 唤醒和 USB 连接。中断安装可能导致闪光灯无法使用。"))
                .foregroundStyle(Theme.accent)
            Divider()
            HStack(spacing: 16) {
                Button(L.t("action.cancel")) { model.cancelReview() }
                    .keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                Button(copyText("Install \(version) on \(model.deviceName)", "将 \(version) 安装到 \(model.deviceName)")) {
                    model.startUpdate(approval: selection.id)
                }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(26).frame(width: 495)
        .background(Theme.background).preferredColorScheme(.dark)
    }
}

struct TransferPanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let version = model.flow.selection?.firmware.version ?? ""
        Panel {
            VStack(alignment: .leading, spacing: 20) {
                Text("\(model.deviceName)  ·  \(version)").font(.headline).foregroundStyle(Theme.inkMuted)
                switch model.stage {
                case .updating(let block, let total):
                    if block == 0 {
                        ProgressView(total == 0 ? L.t("status.validating") : copyText("Preparing the flash…", "正在准备闪光灯…"))
                    } else {
                        Text(copyText("Installing \(version) · \(100 * block / total)%", "正在安装 \(version) · \(100 * block / total)%"))
                            .font(.title.bold()).monospacedDigit()
                        ProgressView(value: Double(block), total: Double(total)).tint(Theme.accent)
                            .accessibilityLabel(L.t("status.writing"))
                    }
                    Text(copyText("Keep the flash connected and the Mac awake until the transfer finishes.",
                                  "传输完成前请保持闪光灯连接和 Mac 唤醒。")).foregroundStyle(Theme.accent)
                case .finished:
                    Label(copyText("Transfer complete", "传输完成"), systemImage: "checkmark.circle.fill")
                        .font(.title.bold()).foregroundStyle(Theme.good)
                    Text(copyText("Follow Godox’s restart instructions, then check Device Info on the flash for \(version).",
                                  "请按神牛说明重启设备，然后在设备信息中确认版本为 \(version)。"))
                case .interrupted(let reason):
                    Label(copyText("Transfer interrupted", "传输中断"), systemImage: "exclamationmark.triangle.fill")
                        .font(.title.bold()).foregroundStyle(Theme.bad)
                    Text(copyText("Device status unknown. Follow Godox’s recovery instructions for this model before retrying.",
                                  "设备状态未知。重试前请参阅神牛提供的此型号恢复说明。"))
                    Text(reason).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                default: EmptyView()
                }
                if model.showingResult {
                    Button(copyText("Done", "完成")) { model.dismissResult() }.buttonStyle(PrimaryButtonStyle())
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer()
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
