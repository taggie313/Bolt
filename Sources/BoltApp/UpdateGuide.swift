import SwiftUI
import GodoxKit

enum GuideControl { case power, powerOff, checkUSB, menu, swipe, port, setAndPort, upgrade }

struct GuideStep {
    let control: GuideControl
    let text: String

    init(_ control: GuideControl, _ english: String, _ chinese: String) {
        self.control = control
        text = copyText(english, chinese)
    }
}

/// These groupings are only for diagrams. USB identification and eligibility use exact IDs.
enum FlashFamily: String, CaseIterable, Identifiable {
    case it32 = "iT32", it32r = "iT32R", pro = "iT30Pro", v480 = "V480", mid = "V1 mid"
    var id: Self { self }

    init?(model: String) {
        guard Support.tier(model) != .unsupported else { return nil }
        switch model {
        case "iT32": self = .it32
        case "iT32R": self = .it32r
        default:
            switch model.dropLast() {
            case "iT30Pro": self = .pro
            case "V480": self = .v480
            case "V1mid": self = .mid
            default: return nil
            }
        }
    }

    var tall: Bool { self == .v480 || self == .mid }

    var manual: URL {
        let file: String
        switch self {
        case .it32: file = "iT32"
        case .it32r: file = "iT32R_EN"
        case .pro: file = "iT30Pro-S"
        case .mid: file = "V1-mid_EN"
        case .v480: file = "V480_CN_EN"
        }
        return URL(string: "https://www.godox.com/Downloads/Godox_\(file).pdf")!
    }

    var steps: [GuideStep] {
        let power: GuideStep
        switch self {
        case .pro:
            power = GuideStep(.power, "Hold power. If prompted, swipe right or turn the dial within 6 seconds.",
                              "长按电源键。如有提示，请在 6 秒内向右滑动或转动拨盘。")
        case .it32r:
            power = GuideStep(.power, "Hold power. If prompted, swipe up or turn the dial within 6 seconds.",
                              "长按电源键。如有提示，请在 6 秒内向上滑动或转动拨盘。")
        case .v480:
            power = GuideStep(.power, "Hold power. Swipe or turn the dial as shown on the flash.",
                              "长按电源键。根据屏幕提示滑动或转动拨盘。")
        case .mid, .it32:
            power = GuideStep(.power, "Hold power. If prompted, swipe or turn the dial as shown within 6 seconds.",
                              "长按电源键。如有提示，请在 6 秒内根据屏幕指示滑动或转动拨盘。")
        }
        let version = GuideStep(.menu, "Press MENU. Scroll to Device Info and note the firmware version.",
                                "按 MENU 键。滚动至设备信息，记下固件版本。")
        let swipe = GuideStep(.swipe, "Swipe right on the main screen. Tap Menu → Device Info and note the firmware version.",
                              "在主屏幕向右滑动。轻触菜单 → 设备信息，记下固件版本。")
        let off = GuideStep(.powerOff, "Hold power to turn the flash off before connecting USB.", "连接 USB 前长按电源键关机。")
        switch self {
        case .it32, .pro:
            return [power, version,
                    GuideStep(.port, "Leave Device Info open. Connect the left USB‑C port to your Mac with a data cable.",
                              "保持设备信息页面打开。用数据线将左侧 USB‑C 接口连接到 Mac。"),
                    GuideStep(.upgrade, "Tap Firmware Upgrade on the flash. Wait for Bolt to identify it.",
                              "轻触闪光灯屏幕上的固件升级。等待 Bolt 识别设备。")]
        case .it32r:
            return [power, version, off,
                    GuideStep(.setAndPort, "Hold SET while connecting the left USB‑C port to your Mac with a data cable.",
                              "按住 SET 键，同时用数据线将左侧 USB‑C 接口连接到 Mac。")]
        case .mid, .v480:
            let port = GuideStep(.port, "Connect your Mac to USB‑C below the round sync jack on the left. Avoid the charging port inside the battery door.",
                                 "用数据线将 Mac 连接到左侧圆形同步插孔下方的 USB‑C 接口。请勿使用电池仓内的充电口。")
            if self == .mid { return [power, swipe, off, port] }
            return [power, swipe,
                    GuideStep(.port, "Try leaving Device Info open. Connect your Mac to USB‑C below the left sync jack. Avoid the battery charging port.",
                              "可尝试保持设备信息页面打开。用数据线将 Mac 连接到左侧同步插孔下方的 USB‑C 接口。请勿使用电池充电口。"),
                    GuideStep(.checkUSB, "If Firmware Upgrade appears, tap it. If undetected, check the data cable. Stop if Bolt still can’t identify the flash.",
                              "如出现固件升级，请轻触。若未识别，请检查数据线。如仍无法识别，请停止操作。")]
        }
    }
}

struct GuideSelection: Identifiable {
    let family: FlashFamily
    let savedModel: String?
    var id: String { savedModel ?? family.rawValue }

    init(family: FlashFamily) {
        self.family = family
        savedModel = nil
    }

    init?(savedModel: String) {
        guard let family = FlashFamily(model: savedModel) else { return nil }
        self.family = family
        self.savedModel = savedModel
    }

    func matches(_ model: String) -> Bool {
        if let savedModel { return model == savedModel }
        return FlashFamily(model: model) == family
    }
}

struct UpdateGuide: View {
    let selection: GuideSelection
    private var family: FlashFamily { selection.family }
    let detectedModel: String?
    let stage: AppModel.Stage
    @Environment(\.dismiss) private var dismiss
    @State var current = 0

    var body: some View {
        let steps = family.steps
        VStack(alignment: .leading, spacing: 10) {
            Text((selection.savedModel.map { AppModel.label(for: $0) } ?? family.rawValue) + "  ·  " + L.t("hint.title")).font(.title2.bold())
            Text(copyText("Use a charged battery and connect only one flash. Only Install writes firmware.",
                          "请使用电量充足的电池，一次只连接一台闪光灯。仅点击安装才会写入固件。"))
                .foregroundStyle(Theme.inkMuted)
            Text(copyText("Based on Godox documentation. Stop if your controls differ.",
                          "图解依据神牛文档。如实际按键不同，请停止操作。"))
                .foregroundStyle(Theme.accent)
            HStack(spacing: 16) {
                FlashDiagram(family: family, control: steps[current].control)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(steps.indices, id: \.self) { index in
                        Button { current = index } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(index + 1)").bold().frame(width: 22, height: 22)
                                    .foregroundStyle(current == index ? Color.black : Theme.ink)
                                    .background(current == index ? Theme.accent : Theme.surfaceHi, in: Circle())
                                Text(steps[index].text)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(10)
                            .background(Theme.accent.opacity(current == index ? 0.12 : 0),
                                        in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(current == index ? .isSelected : [])
                    }
                }
            }
            if detectedModel == nil && stage != .identifying {
                switch family {
                case .v480:
                    Text(copyText("V480 entry is unverified. Godox identifies the port but doesn’t specify whether to connect with power on or off.",
                                  "V480 升级模式尚未验证。神牛仅说明了接口，未明确连接时应开机还是关机。"))
                        .foregroundStyle(Theme.accent)
                case .pro:
                    Text(copyText("Godox’s website and manual disagree on the power-off shortcut. Use the on-screen method above.",
                                  "神牛网站与说明书中的关机快捷键不一致。请使用上述屏幕操作。"))
                        .foregroundStyle(Theme.inkMuted)
                case .it32:
                    Text(copyText("If undetected, disconnect USB and turn off the iT32. Hold SET while reconnecting the cable, as shown in the manual.",
                                  "若未识别，请拔下 USB 线并关闭 iT32。按说明书所示，按住 SET 键并重新连接数据线。"))
                        .foregroundStyle(Theme.inkMuted)
                default: EmptyView()
                }
            }
            Divider()
            status.fixedSize(horizontal: false, vertical: true)
            HStack {
                Link(family == .pro ? copyText("Godox manual (Sony S)", "神牛说明书 (索尼 S)") : copyText("Godox manual", "神牛说明书"),
                     destination: family.manual).foregroundStyle(Theme.accent)
                Spacer()
                if detectedModel == nil && current < steps.count - 1 {
                    Button { current = min(current + 1, steps.count - 1) } label: {
                        Text(copyText("Next step", "下一步")).bold()
                            .padding(.horizontal, 15).frame(height: 30)
                            .foregroundStyle(Color.black).background(Theme.accent, in: Capsule())
                    }.buttonStyle(.plain)
                }
                Button(copyText("Close", "关闭")) { dismiss() }
                    .buttonStyle(.bordered).keyboardShortcut(.cancelAction)
            }.controlSize(.large)
        }
        .padding(20).frame(width: 600)
        .foregroundStyle(Theme.ink).background(Theme.background)
    }

    @ViewBuilder private var status: some View {
        if let detectedModel {
            if selection.matches(detectedModel) {
                Label(copyText("Detected ", "已识别 ") + AppModel.label(for: detectedModel) + copyText(". Close this guide to review firmware.", "。关闭指南查看固件。"),
                      systemImage: "checkmark.circle").foregroundStyle(Theme.good)
            } else {
                Label(copyText("Different model detected. Check the connected flash — ", "检测到其他型号。请检查连接的闪光灯 — ") + AppModel.label(for: detectedModel),
                      systemImage: "exclamationmark.triangle").foregroundStyle(Theme.bad)
            }
        } else if case .failed(let message) = stage {
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.bad)
        } else {
            Label(stage == .identifying ? L.t("status.identifying")
                  : copyText("Waiting for a flash in update mode…", "正在等待进入升级模式的闪光灯…"),
                  systemImage: "cable.connector").foregroundStyle(Theme.inkMuted)
        }
    }
}
