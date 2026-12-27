import Foundation

/// Minimal localisation table.
///
/// The stock Godox updater always opens in Chinese and makes you switch by
/// hand. This resolves the UI language from the machine's own preferred
/// languages instead, falling back to English for anything unlisted.
public enum L {
    public enum Language: String, CaseIterable, Sendable {
        case english = "en"
        case chinese = "zh-Hans"

        public var displayName: String {
            switch self {
            case .english: return "English"
            case .chinese: return "中文"
            }
        }
    }

    /// Overridden by the user in Settings; otherwise follows the system.
    nonisolated(unsafe) public static var override: Language?

    public static var current: Language {
        if let override { return override }
        return systemDefault
    }

    public static let systemDefault: Language = {
        for tag in Locale.preferredLanguages {
            guard let code = Locale(identifier: tag).language.languageCode?.identifier else { continue }
            if code == "zh" { return .chinese }
            return .english
        }
        return .english
    }()

    public static func t(_ key: String) -> String {
        table[key]?[current] ?? table[key]?[.english] ?? key
    }

    private static let table: [String: [Language: String]] = [
        "app.name":            [.english: "Bolt",                  .chinese: "Bolt"],
        "app.tagline":         [.english: "Godox firmware updates, natively",
                                .chinese: "原生 Godox 固件升级"],
        "device.waiting":      [.english: "No flash connected",    .chinese: "未连接设备"],
        "device.connected":    [.english: "Connected",             .chinese: "已连接"],
        "device.generation":   [.english: "Generation",            .chinese: "代次"],
        "device.serial":       [.english: "Serial",                .chinese: "序列号"],
        "device.installed":    [.english: "Installed",             .chinese: "当前版本"],
        "firmware.latest":     [.english: "Latest",                .chinese: "最新版本"],
        "firmware.available":  [.english: "Update available",      .chinese: "有可用更新"],
        "firmware.uptodate":   [.english: "Up to date",            .chinese: "已是最新"],
        "firmware.choose":     [.english: "Choose Firmware…",      .chinese: "选择固件…"],
        "firmware.released":   [.english: "Released",              .chinese: "发布日期"],
        "firmware.notes":      [.english: "What's new",            .chinese: "更新内容"],
        "action.update":       [.english: "Update Flash",          .chinese: "升级"],
        "action.rescan":       [.english: "Rescan",                .chinese: "重新扫描"],
        "action.cancel":       [.english: "Cancel",                .chinese: "取消"],
        "status.identifying":  [.english: "Identifying…",          .chinese: "正在识别…"],
        "status.validating":   [.english: "Validating firmware…",  .chinese: "正在校验固件…"],
        "status.writing":      [.english: "Writing",               .chinese: "正在写入"],
        "status.done":         [.english: "Transfer complete. Check the version on the flash.", .chinese: "传输完成，请在闪光灯上确认版本。"],
        "hint.title":          [.english: "How to enter update mode",
                                .chinese: "如何进入升级模式"],
        "hint.body":           [.english: "Power the flash off, hold SET, then connect it over USB. Or from the menu, open Device Info and choose firmware upgrade.",
                                .chinese: "关机状态下按住 SET 键，再插入 USB 连接电脑。或开机后进入菜单，找到设备信息，点击固件升级。"],
        "hint.battery":        [.english: "Make sure the battery is well charged before updating.",
                                .chinese: "请不要在电量不足时进行固件升级操作。"],
        "device.lastwritten":  [.english: "Last written by Bolt", .chinese: "Bolt 上次写入"],
        "blocks":              [.english: "blocks",                .chinese: "数据块"],
    ]
}
