import Foundation
import GodoxKit

enum FailureReason: String, Codable, CaseIterable {
    case recognition, rejected, interrupted, unchanged, restart, malfunction, other

    var label: String {
        switch self {
        case .recognition: return copyText("Flash not recognized", "无法识别闪光灯")
        case .rejected: return copyText("Firmware rejected", "固件被拒绝")
        case .interrupted: return copyText("Transfer interrupted", "传输中断")
        case .unchanged: return copyText("Wrong version after restart", "重启后版本不符")
        case .restart: return copyText("Flash won’t restart", "无法重启")
        case .malfunction: return copyText("Flash works incorrectly", "闪光灯工作异常")
        case .other: return copyText("Other or unsure", "其他或不确定")
        }
    }
}

struct TrialReport: Codable {
    let id: UUID
    let model: String
    let version: String
    var outcome: String?
    var reason: FailureReason?
    var localDeviceID: String?

    var localSerial: String? {
        let prefix = model + "#"
        guard let localDeviceID, localDeviceID.hasPrefix(prefix), localDeviceID.count > prefix.count else { return nil }
        return String(localDeviceID.dropFirst(prefix.count))
    }

    // Explicit allowlist. Never upload the local record key (it contains the USB serial).
    var payload: Data {
        get throws {
            var body = ["id": id.uuidString, "model": model, "version": version]
            body["outcome"] = outcome
            body["reason"] = reason?.rawValue
            return try JSONEncoder().encode(body)
        }
    }
}

struct TrialReports {
    private let url: URL
    private(set) var pending: TrialReport?
    enum Problem: Error { case blocked, rejected }

    init(directory: URL = DeviceHistory.storeURL.deletingLastPathComponent()) {
        url = directory.appendingPathComponent("pending-trial.json")
        pending = try? JSONDecoder().decode(TrialReport.self, from: Data(contentsOf: url))
    }

    mutating func begin(model: String, firmware: FirmwareFile, consent: Bool, localDeviceID: String? = nil) throws {
        guard consent, pending == nil, Support.tier(model) == .experimental else { throw Problem.blocked }
        try firmware.validateForWrite(to: model, allowExperimental: true)
        let report = TrialReport(id: UUID(), model: model, version: firmware.version, localDeviceID: localDeviceID)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(report).write(to: url, options: .withoutOverwriting)
        pending = report
    }

    mutating func select(_ success: Bool, reason: FailureReason? = nil) throws {
        guard var report = pending else { throw Problem.blocked }
        let outcome = success ? "success" : "failure"
        guard report.outcome == nil || report.outcome == outcome else { throw Problem.blocked }
        if report.outcome == nil { report.reason = success ? nil : reason }
        report.outcome = outcome
        try JSONEncoder().encode(report).write(to: url, options: .atomic)
        pending = report
    }

    func submit() async throws {
        guard let report = pending, report.outcome != nil else { throw Problem.blocked }
        var request = URLRequest(url: URL(string: "https://bolt.elusive.net/report")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try report.payload
        let (body, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              String(decoding: body, as: UTF8.self) == report.id.uuidString else { throw Problem.rejected }
    }

    mutating func clear(id: UUID) throws {
        guard pending?.id == id else { throw Problem.blocked }
        try FileManager.default.removeItem(at: url)
        pending = nil
    }
}
