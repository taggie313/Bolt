import SwiftUI
import GodoxKit

/// A saved unit is never a USB target. Only discovery can create an identity.
struct PreviousFlash: Identifiable {
    let record: DeviceRecord
    let result: SweepResult?
    var id: String { record.id }

    static func rows(_ records: [DeviceRecord], catalog: Catalog?) -> [PreviousFlash] {
        let results = catalog.map { Sweep.run(catalog: $0, records: records) } ?? []
        let byID = Dictionary(results.map { ($0.record.id, $0) }, uniquingKeysWith: { first, _ in first })
        return records.filter { $0.hasSerial }.map { PreviousFlash(record: $0, result: byID[$0.id]) }.sorted {
            let a = $0.result?.status == .updateAvailable
            let b = $1.result?.status == .updateAvailable
            if a != b { return a }
            return $0.record.lastSeen > $1.record.lastSeen
        }
    }
}

struct FlashHistory: View {
    let openGuide: (GuideSelection) -> Void
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(copyText("Previously connected", "曾连接的设备")).font(.title3.bold())
                Spacer()
                Button {
                    model.retryCatalog()
                } label: {
                    Label(model.loadingCatalog ? copyText("Checking…", "正在检查…")
                          : copyText("Check for updates", "检查更新"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.loadingCatalog)
            }
            if model.catalogError != nil {
                Label(copyText("Couldn’t check Godox. Showing local history only.", "无法查询神牛目录。仅显示本机记录。"),
                      systemImage: "exclamationmark.triangle").foregroundStyle(Theme.accent)
            } else if !model.loadingCatalog, let when = model.checkedAt {
                Text(copyText("Godox catalog checked ", "神牛目录检查时间 ") + when.formatted(date: .abbreviated, time: .shortened))
                    .font(.callout).foregroundStyle(Theme.inkMuted)
            }
            VStack(spacing: 0) {
                ForEach(model.previousFlashes) { flash in
                    FlashRow(flash: flash, checking: model.loadingCatalog, openGuide: openGuide)
                        .padding(.horizontal, 18).padding(.vertical, 14)
                        .overlay(alignment: .bottom) { Divider() }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            Text(copyText("Comparisons use versions you confirmed. Check Device Info on the flash for its installed version.",
                          "与您确认的版本比较。请在闪光灯设备信息中确认实际版本。"))
                .foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FlashRow: View {
    let flash: PreviousFlash
    let checking: Bool
    let openGuide: (GuideSelection) -> Void

    private var status: String {
        switch flash.result?.status {
        case .updateAvailable: return copyText("Newer at Godox", "神牛有新版本")
        case .upToDate: return copyText("No newer release", "暂无更新版本")
        case .notInCatalog: return copyText("Not listed", "目录未收录")
        case .unknownBaseline: return copyText("Version unknown", "版本未知")
        case nil: return checking ? copyText("Checking…", "正在检查…") : copyText("Offline", "离线")
        }
    }

    var body: some View {
        let record = flash.record
        let newer = flash.result?.status == .updateAvailable
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(AppModel.label(for: record.deviceID)).font(.headline)
                TierBadge(tier: Support.tier(record.deviceID))
                Spacer()
                Pill(text: status, tint: newer ? Theme.accent : Theme.inkMuted)
            }
            HStack(spacing: 18) {
                if !record.serialNumber.isEmpty {
                    Text(copyText("USB serial ", "USB 序列号 ") + record.serialNumber)
                }
                Text(copyText("Last seen ", "上次连接 ") + record.lastSeen.formatted(date: .abbreviated, time: .omitted))
            }.font(.callout).foregroundStyle(Theme.inkMuted)
            HStack(spacing: 18) {
                Text(copyText("Last written by Bolt", "Bolt 上次写入")) + Text("  " + (record.lastFlashedVersion ?? "—")).bold()
                if let entry = flash.result?.entry, !entry.version.isEmpty {
                    Text(copyText("Latest from Godox", "神牛最新版本")) + Text("  " + entry.version).bold()
                        .foregroundColor(newer ? Theme.accent : Theme.ink)
                }
            }
            if let selection = GuideSelection(savedModel: record.deviceID) {
                Button(L.t("hint.title")) { openGuide(selection) }
                    .buttonStyle(.link).tint(Theme.accent)
            }
            VersionControl(record: record)
            if let entry = flash.result?.entry {
                Eligibility(name: record.deviceID, version: entry.version)
            }
            Changes(record: record, entry: flash.result?.entry, target: flash.result?.entry?.version)
        }
    }
}
