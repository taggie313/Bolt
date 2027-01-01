import SwiftUI
import GodoxKit

struct ContentView: View {
    @State private var guide: GuideSelection?
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Label("Bolt", systemImage: "bolt.fill")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Text(copyText("Godox firmware updater", "神牛固件更新工具"))
                    .font(.headline).foregroundStyle(Theme.inkMuted)
                Spacer()
                if !model.busy {
                    Button(copyText("Rescan USB", "重新扫描 USB")) { model.rescan() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            if !model.updating, !model.showingResult, let report = model.reports.pending {
                Button { model.showReport = true } label: {
                    Label(copyText("Report result", "提交结果") + " · " + report.model + " " + report.version,
                          systemImage: "paperplane")
                }.buttonStyle(SecondaryButtonStyle())
            }
            if model.updating || model.showingResult {
                TransferPanel()
            } else if model.identity != nil {
                DeviceSummary()
                FirmwarePanel()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        connectionHelp
                        if !model.previousDevices.isEmpty { FlashHistory(openGuide: { guide = $0 }) }
                    }
                }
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
        .sheet(item: $guide) {
            UpdateGuide(selection: $0, detectedModel: model.identity?.deviceID, stage: model.stage)
        }
        .sheet(item: $model.editingVersion) { VersionEditor(record: $0) }
        .sheet(isPresented: $model.showReport) {
            if let report = model.reports.pending { ReportView(report: report) }
        }
        .sheet(isPresented: $model.showingPlan) { PlanSheet() }
    }

    private var connectionHelp: some View {
        Panel {
            VStack(alignment: .leading, spacing: 10) {
                if case .failed(let message) = model.stage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.bad)
                } else {
                    Text(L.t(model.stage == .identifying ? "status.identifying" : "device.waiting"))
                        .font(.title2.bold())
                }
                Text(copyText("Choose your flash for illustrated instructions. Use a charged battery and a USB data cable.",
                              "选择闪光灯型号查看图解。请使用电量充足的电池和 USB 数据线。"))
                    .foregroundStyle(Theme.inkMuted)
                Menu {
                    ForEach(FlashFamily.allCases) { family in
                        Button(family.rawValue) { guide = GuideSelection(family: family) }
                    }
                } label: {
                    Label(L.t("hint.title"), systemImage: "questionmark.circle")
                }
                .fixedSize()
                .controlSize(.large)
                .tint(Theme.accent)
                Label(copyText("Bolt will identify the flash. Only Install writes firmware.",
                               "Bolt 将识别闪光灯。仅点击安装才会写入固件。"), systemImage: "checkmark.shield")
                    .foregroundStyle(Theme.inkMuted)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DeviceSummary: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Panel {
            HStack(spacing: 14) {
                Image(systemName: "bolt.fill").font(.title).foregroundStyle(Theme.accent)
                    .frame(width: 48, height: 48).background(Theme.accent.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.deviceLabel).font(.title2.bold())
                    Text(model.usbID).foregroundStyle(Theme.inkMuted)
                    if let last = model.lastWrittenSummary, model.deviceRecord?.confirmedVersion != nil {
                        Text(copyText("Last written by Bolt · \(last)", "Bolt 上次写入 · \(last)"))
                            .foregroundStyle(Theme.inkMuted)
                    }
                    if let record = model.deviceRecord { VersionControl(record: record) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(L.t("device.connected")).font(.callout)
                    TierBadge(tier: model.tier)
                }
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
                        if let trial = Support.trials[model.deviceName] {
                            Text(copyText("Experimental · Only \(trial.version) is eligible. A result report is required.",
                                          "实验性 · 仅支持 \(trial.version)。必须报告结果。")).foregroundStyle(Theme.accent)
                        }
                        if !model.supportsWrites {
                            Text(copyText("Inspection only · Writing is unavailable for this model.",
                                          "仅可查看 · 此型号不支持写入。")).bold()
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
            Eligibility(name: model.deviceName, version: version)
            if model.updateAvailable == false {
                Text(copyText("No newer release since your confirmed version.", "没有比已确认版本更新的固件。"))
            }
            if let record = model.deviceRecord {
                Changes(record: record, entry: entry, target: version).id(record.id + version)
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
        if model.catalogEntry == nil, let record = model.deviceRecord {
            Changes(record: record, entry: nil, target: nil).id(record.id)
        }
        if let info = model.identity?.info {
            DisclosureGroup(copyText("Device details", "设备详情")) {
                Text("\(model.generationName) · \(info.product) · \(L.t("device.serial")) \(info.serialNumber) · USB \(info.match.description)")
                    .font(.body.monospaced()).textSelection(.enabled)
            }.foregroundStyle(Theme.inkMuted)
        }
    }

    private var noNewRelease: Bool {
        model.updateAvailable == false && model.eligibleLatest && model.flow.selection == nil
    }

    private var savedLatest: FirmwareFile? {
        guard noNewRelease, model.deviceRecord?.confirmedVersion == version else { return nil }
        return model.saved.first { $0.version == version }

    }

    @ViewBuilder private var actions: some View {
        if model.downloading {
            ProgressView(copyText("Downloading and checking \(version)…", "正在下载并检查 \(version)…"))
                .frame(maxWidth: .infinity)
        } else if model.tier == .experimental && model.reports.pending != nil {
            Text(copyText("Submit the pending report above to unlock experimental installs.", "请先提交上方的待处理报告。")).foregroundStyle(Theme.accent)
        } else {
            if let file = model.flow.selection?.firmware {
                Text(copyText("\(file.version) is ready for review. Nothing has been written.",
                              "\(file.version) 已准备好供检查。尚未写入。"))
            } else if savedLatest != nil {
                Text(copyText("Review the saved file to reinstall this version.", "安装前请先检查本机存档。"))
                    .foregroundStyle(Theme.inkMuted)
            } else if noNewRelease {
                Text(copyText("Use Other versions to reinstall or choose a file.", "如需重新安装或选择文件，请使用其他版本。"))
                    .foregroundStyle(Theme.inkMuted)
            } else if model.eligibleLatest {
                Text(copyText("Downloading won’t change your flash. You’ll review the file before installing.",
                              "下载不会更改闪光灯。安装前可检查文件。"))
                    .foregroundStyle(Theme.inkMuted)
            }
            HStack(spacing: 14) {
                if let file = model.flow.selection?.firmware {
                    Button(copyText("Review \(file.version)", "检查 \(file.version)")) { model.reviewAgain() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if let file = savedLatest {
                    Button(copyText("Review saved \(file.version)", "检查本机存档 \(file.version)")) { model.chooseSaved(file) }
                        .buttonStyle(PrimaryButtonStyle())
                } else if model.eligibleLatest && !noNewRelease {
                    Button(copyText("Download \(version)", "下载 \(version)")) { model.downloadLatest() }
                        .buttonStyle(PrimaryButtonStyle())
                } else if model.catalogEntry == nil && !model.loadingCatalog {
                    Button(copyText("Retry catalog", "重试目录")) { model.retryCatalog() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Menu(copyText("Other versions", "其他版本")) {
                    if model.flow.selection != nil || noNewRelease, model.eligibleLatest {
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
    @State private var confirmed = false
    @State private var consent = false
    @State private var downgradeAccepted = false
    private var risk: VersionRisk { VersionRisk(current: model.deviceRecord?.knownVersion, target: version) }
    private var current: String {
        if model.deviceRecord?.restartFailed == true { return copyText("Restart failed · Unknown", "重启失败 · 未知") }
        if model.deviceRecord?.transferUnfinished == true { return copyText("Interrupted · Unknown", "传输中断 · 未知") }
        return model.deviceRecord?.confirmedVersion ?? copyText("Unknown · Check Device Info", "未知 · 请查看设备信息")
    }
    private var enabled: Bool {
        confirmed && risk.permits(acknowledged: downgradeAccepted) && (model.tier == .verified || (model.tier == .experimental && consent && model.reports.pending == nil))
    }
    private var version: String { selection.firmware.version }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(model.deviceLabel).font(.title3.bold())
                Spacer()
                TierBadge(tier: model.tier)
            }
            Text(model.usbID).foregroundStyle(Theme.inkMuted)
            HStack {
                Text(risk == .unknown ? copyText("Installed", "已安装") : copyText("Last confirmed by you", "您上次确认的版本")).foregroundStyle(Theme.inkMuted)
                Text(current)
                Image(systemName: "arrow.right")
                Text(version).bold().foregroundStyle(Theme.accent)
            }.font(.headline)
            if risk != .unknown {
                Text(copyText("Updated elsewhere? Check Device Info and correct the saved version before installing.",
                              "如在其他地方更新过，请先查看设备信息并更正版本。")).font(.callout)
            }
            if model.deviceName == "iT32" && version != "V1.17" {
                Text(copyText("Untested firmware. Only V1.17 was tested on iT32 hardware.", "此固件未经实机测试。iT32 仅测试过 V1.17。"))
                    .foregroundStyle(Theme.accent).bold()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent(copyText("Source", "来源"), value: selection.source.label)
                    if let record = model.deviceRecord {
                        Changes(record: record, entry: model.catalogEntry, target: version)
                    }
                    DisclosureGroup(copyText("File details", "文件详情")) {
                        Text(selection.firmware.name).font(.callout.monospaced()).textSelection(.enabled)
                    }
                    Label(copyText("Exact match for the reviewed Godox file.", "与已检查的神牛文件完全一致。"),
                          systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                    if let latest = model.catalogEntry?.version, FirmwareVersion(version) < FirmwareVersion(latest) {
                        Text(copyText("Older than the latest release (\(latest)).", "早于最新版本（\(latest)）。"))
                            .foregroundStyle(Theme.accent).bold()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(3)
            }
            Divider()
            Text(copyText("Install writes immediately. Keep USB connected and your Mac awake. An interruption can leave the flash unusable.",
                          "安装将立即写入。请保持 USB 连接和 Mac 唤醒。中断可能导致闪光灯无法使用。"))
                .foregroundStyle(Theme.accent)
            if risk == .unknown {
                Text(copyText("To check first, cancel, read Device Info and choose Confirm version in Bolt.",
                              "如需先核实，请取消并查看设备信息，然后在 Bolt 中选择确认版本。")).bold()
                Toggle(copyText("I don’t know the installed version. I accept that \(version) could be a downgrade.",
                                "当前版本未知。我接受安装 \(version) 可能导致降级。"), isOn: $downgradeAccepted)
                    .toggleStyle(.checkbox).foregroundStyle(Theme.accent)
            } else if risk == .downgrade {
                Toggle(copyText("I understand this downgrades my flash from \(current) to \(version).",
                                "我了解此操作会从 \(current) 降级至 \(version)。"), isOn: $downgradeAccepted)
                    .toggleStyle(.checkbox).foregroundStyle(Theme.bad)
            }
            if model.tier == .experimental {
                if model.reports.pending != nil {
                    Text(copyText("Cancel and report the previous result first.", "请取消并先报告上次结果。"))
                } else {
                    Text(copyText("Hardware untested. Recovery is not guaranteed.", "硬件尚未测试，无法保证恢复。")).bold().foregroundStyle(Theme.accent)
                    Toggle(copyText("I accept the risk and will report success or failure before another experimental install. Bolt sends the model, version, result, failure category and a random ID.",
                                    "我接受风险并同意在下一次实验性安装前报告成功或失败。仅发送型号、版本、结果、失败类别及随机编号。"), isOn: $consent)
                        .toggleStyle(.checkbox)
                }
            }
            Toggle(isOn: $confirmed) {
                Text(model.deviceName == "iT32"
                     ? copyText("I checked the flash is a standard iT32 and has enough charge.", "我已确认设备为标准版 iT32，且电量充足。")
                     : copyText("I checked the model, mount and battery charge on this flash.", "已确认型号（\(model.deviceLabel)）、卡口及电量。"))
            }.toggleStyle(.checkbox)
            Divider()
            HStack(spacing: 16) {
                Button(L.t("action.cancel")) { model.cancelReview() }
                    .keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                Button(copyText("Install \(version) on \(model.deviceLabel)", "将 \(version) 安装到 \(model.deviceLabel)")) {
                    guard enabled else { return }
                    model.startUpdate(approval: selection.id, experimentalConsent: consent, versionConsent: downgradeAccepted)
                }.buttonStyle(PrimaryButtonStyle(enabled: enabled)).disabled(!enabled)
            }
        }
        .padding(22).frame(width: 550, height: 570)
        .background(Theme.background).preferredColorScheme(.dark)
    }
}

struct TransferPanel: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let version = model.flow.selection?.firmware.version ?? ""
        Panel {
            VStack(alignment: .leading, spacing: 20) {
                Text("\(model.deviceLabel)  ·  \(version)").font(.title2.bold())
                Text(model.usbID).foregroundStyle(Theme.inkMuted)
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
                    Text(copyText("Disconnect USB and restart the flash. Check Device Info for \(version).",
                                  "请拔下 USB 并重启设备，然后在设备信息中确认版本为 \(version)。"))
                case .interrupted(let reason):
                    Label(copyText("Transfer interrupted", "传输中断"), systemImage: "exclamationmark.triangle.fill")
                        .font(.title.bold()).foregroundStyle(Theme.bad)
                    Text(copyText("Device status unknown. Follow Godox’s recovery instructions for this model before retrying.",
                                  "设备状态未知。重试前请参阅神牛提供的此型号恢复说明。"))
                    Text(reason).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                default: EmptyView()
                }
                if model.showingResult {
                    if model.stage == .finished, let record = model.deviceRecord {
                        VersionControl(record: record)
                    }
                    HStack {
                        if model.tier == .experimental && model.reports.pending != nil {
                            Button(copyText("Report result", "报告结果")) { model.showReport = true }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        Button(model.stage == .finished && model.deviceRecord?.confirmedVersion == nil
                               ? copyText("Check later", "稍后检查") : copyText("Done", "完成")) { model.dismissResult() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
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
