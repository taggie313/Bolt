import SwiftUI
import GodoxKit

struct TierBadge: View {
    let tier: Support
    var body: some View {
        switch tier {
        case .verified: Pill(text: copyText("Verified", "已验证"))
        case .experimental: Pill(text: copyText("Experimental", "实验性"), tint: Theme.accent)
        case .unsupported: Pill(text: copyText("Unsupported", "不支持"), tint: Theme.inkMuted)
        }
    }
}

struct ReportView: View {
    @EnvironmentObject var model: AppModel
    let report: TrialReport
    @State private var success: Bool?
    @State private var reason: FailureReason?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(copyText("Report experimental result", "报告实验结果")).font(.title2.bold())
            Text("\(AppModel.label(for: report.model)) · \(report.version)").bold()
            if let serial = report.localSerial {
                Text(copyText("USB serial · \(serial) (local only)", "USB 序列号 · \(serial)（仅本机）"))
            } else {
                Text(copyText("No serial saved. Check that this is the original flash.", "未保存序列号。请确认这是原来的闪光灯。"))
            }
            Text(copyText("Check Device Info after restart. Only report success if the flash works and shows the target version.",
                          "重启后检查设备信息。仅在闪光灯正常工作并显示目标版本时报告成功。"))
            Picker(copyText("Outcome", "结果"), selection: $success) {
                Text(copyText("Choose…", "请选择…")).tag(nil as Bool?)
                Text(copyText("Success", "成功")).tag(true as Bool?)
                Text(copyText("Failure", "失败")).tag(false as Bool?)
            }.disabled(report.outcome != nil || model.sendingReport)
            if success == false {
                Picker(copyText("What went wrong?", "失败原因"), selection: $reason) {
                    Text(copyText("Choose…", "请选择…")).tag(nil as FailureReason?)
                    ForEach(FailureReason.allCases, id: \.self) { value in
                        Text(value.label).tag(value as FailureReason?)
                    }
                }.disabled(report.outcome != nil || model.sendingReport)
            }
            Text(copyText("Bolt sends the model, target version, result, failure category and a random report ID to bolt.elusive.net. No serial number or email. Another experimental install requires a submitted report.",
                          "仅向 bolt.elusive.net 发送型号、目标版本、结果、失败类别及随机报告编号。不含序列号或邮箱。提交后才可进行下一次实验性安装。"))
                .foregroundStyle(Theme.inkMuted)
            if let message = model.reportError {
                Text(message).foregroundStyle(Theme.accent)
            }
            HStack {
                Button(copyText("Later", "稍后")) { model.showReport = false }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.sendingReport ? copyText("Sending…", "发送中…") : copyText("Send report", "提交报告")) {
                    if let success { model.sendReport(success: success, reason: reason) }
                }.disabled(success == nil || (success == false && reason == nil) || model.sendingReport)
            }
        }
        .onAppear {
            success = report.outcome.map { $0 == "success" }
            reason = report.reason ?? (success == false ? .other : nil)
        }
        .padding(24).frame(width: 450).background(Theme.background).preferredColorScheme(.dark)
    }
}
