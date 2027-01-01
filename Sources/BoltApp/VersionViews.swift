import SwiftUI
import GodoxKit

struct VersionControl: View {
    @EnvironmentObject var model: AppModel
    let record: DeviceRecord

    var body: some View {
        HStack {
            if let version = record.confirmedVersion {
                Label(copyText("Confirmed by you · \(version)", "已由您确认 · \(version)"), systemImage: "checkmark.circle")
                    .foregroundStyle(Theme.good)
            } else if record.restartFailed == true {
                Text(copyText("Restart failed · Version unknown", "重启失败 · 版本未知")).foregroundStyle(Theme.bad)
            } else if record.transferUnfinished == true {
                Text(copyText("Transfer interrupted · Version unknown", "传输中断 · 版本未知")).foregroundStyle(Theme.bad)
            } else if let last = record.lastFlashedVersion {
                Text(copyText("\(last) transferred · Unconfirmed", "已传输 \(last) · 未确认"))
            } else {
                Text(copyText("Installed version unknown", "已安装版本未知"))
            }
            Button(record.confirmedVersion == nil ? copyText("Confirm version…", "确认版本…") : copyText("Edit…", "编辑…")) {
                model.editingVersion = record
            }.disabled(model.downloading)
        }
    }
}

struct VersionEditor: View {
    @EnvironmentObject var model: AppModel
    let record: DeviceRecord
    @State private var input = ""
    @State private var error = false

    private func save(_ version: String?, failed: Bool = false) {
        if model.confirm(record.id, version: version, failed: failed) {
            model.editingVersion = nil
        } else { error = true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppModel.label(for: record.deviceID)).font(.title2.bold())
            if !record.serialNumber.isEmpty { Text("USB · \(record.serialNumber)") }
            Text(copyText("Restart the flash and check Device Info. Bolt can’t read the installed version over USB. This only changes your local history.",
                          "重启闪光灯并查看设备信息。Bolt 无法通过 USB 读取版本。此操作仅修改本机记录。"))
            if record.transferUnfinished != true, let target = record.lastFlashedVersion {
                Button(copyText("Device Info shows \(target)", "设备信息显示 \(target)")) { save(target) }
            }
            HStack {
                TextField(copyText("Version shown, e.g. 1.07", "显示版本，例如 1.07"), text: $input)
                Button(copyText("Save version", "保存版本")) { save(input) }
                    .disabled(DeviceRecord.normalize(input) == nil)
            }
            if record.lastFlashedVersion != nil {
                Button(copyText("Flash won’t restart", "闪光灯无法重启")) { save(nil, failed: true) }
            }
            if error { Text(copyText("Couldn’t save history.", "无法保存记录。")).foregroundStyle(Theme.bad) }
            HStack {
                if record.confirmedVersion != nil {
                    Button(copyText("Clear confirmation", "清除确认")) { save(nil) }
                }
                Spacer()
                Button(copyText("Later", "稍后")) { model.editingVersion = nil }.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width: 440).background(Theme.background).preferredColorScheme(.dark)
    }
}

struct ChangeRow: Identifiable {
    let version: FirmwareVersion
    let notes: String
    var id: String { version.raw }

    static func rows(_ archive: [ChangeRow], latest: ChangeRow?, since: FirmwareVersion?, through target: FirmwareVersion?) -> [ChangeRow] {
        var rows: [ChangeRow] = []
        for row in (archive + [latest].compactMap { $0 }).sorted(by: { $0.version > $1.version }) {
            guard row.version.isParsable, !row.notes.isEmpty,
                  since.map({ row.version > $0 }) ?? true,
                  target.map({ row.version <= $0 }) ?? true,
                  rows.last?.version != row.version else { continue }
            rows.append(row)
        }
        return rows
    }
}

struct Changes: View {
    @EnvironmentObject var model: AppModel
    let record: DeviceRecord
    let entry: CatalogEntry?
    let target: String?
    @State private var expanded = false
    @State private var full = false
    @State private var archive: [ChangeRow] = []

    private func coverage(_ rows: [ChangeRow], start: FirmwareVersion?, end: FirmwareVersion?) -> String {
        if rows.isEmpty { return copyText("No release notes available for this range.", "此范围内没有更新说明。") }
        if let end, rows.first?.version != end {
            return copyText("Notes for \(end) are missing. Showing earlier releases only.", "缺少 \(end) 的说明，仅显示早期版本。")
        }
        if let start, let end, rows.count == 1, start.components.count == 2, end.components.count == 2,
           start.components[0] != end.components[0] || end.components[1] - start.components[1] > 1 {
            return copyText("Only the target release has notes. Intermediate changes are unknown.", "仅有目标版本的说明，中间版本的更改未知。")
        }
        return copyText("Godox catalog and saved instructions. Some releases may be missing.", "来自神牛目录和本机说明书。部分版本可能缺失。")
    }

    var body: some View {
        let start = record.knownVersion
        let end = target.map(FirmwareVersion.init)
        let compare = start.map { baseline in end.map { $0 > baseline } ?? false } ?? false
        let latest = entry.map { ChangeRow(version: FirmwareVersion($0.version), notes: $0.updateNotes) }
        let rows = ChangeRow.rows(archive, latest: latest, since: compare && !full ? start : nil, through: full ? nil : end)
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if compare {
                    Toggle(copyText("Show full history", "显示完整历史"), isOn: $full).toggleStyle(.checkbox)
                }
                ForEach(rows) { row in
                    Text(row.version.raw).bold()
                    Text(row.notes).textSelection(.enabled)
                }
                Text(coverage(rows, start: compare && !full ? start : nil, end: full ? nil : end))
                    .font(.callout).foregroundStyle(Theme.inkMuted)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
        } label: {
            Text(compare && !full ? copyText("What’s changed", "更新内容") + " · " + (start?.raw ?? "") + " → " + (target ?? "")
                 : copyText("Release notes", "更新说明"))
        }
        .task(id: record.deviceID + String(model.archiveRevision) + (expanded ? "+" : "-")) {
            guard expanded else { return }
            let name = record.deviceID
            let result = await Task.detached(priority: .utility) { () -> [ChangeRow] in
                guard let pdf = FirmwareArchive().changelogPDF(forDeviceID: name) else { return [] }
                return Changelog.entries(pdf: pdf).map { ChangeRow(version: $0.version, notes: $0.notes) }
            }.value
            if !Task.isCancelled { archive = result }
        }
    }
}

struct Eligibility: View {
    let name: String
    let version: String
    var body: some View {
        if name == "iT32", version != "V1.17", Support.eligible(name, version: version) {
            Text(copyText("Eligible for file checks. Only V1.17 has been tested on iT32 hardware.", "可进行文件检查。iT32 仅在实机上测试过 V1.17。")).foregroundStyle(Theme.accent)
        } else if Support.eligible(name, version: version) {
            Text(copyText("Eligible for review · File checks required", "可供检查 · 需验证文件")).font(.callout)
        } else {
            Text(copyText("\(version) is listed by Godox. Bolt can’t install it.", "神牛已列出 \(version)，Bolt 不支持安装。"))
                .foregroundStyle(Theme.accent)
        }
    }
}
