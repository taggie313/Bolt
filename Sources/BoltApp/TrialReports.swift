import Foundation
import GodoxKit

struct TrialReport: Codable {
    let id: UUID
    let model: String
    let version: String
    var outcome: String?
}

struct TrialReports {
    private let url: URL
    private(set) var pending: TrialReport?
    enum Problem: Error { case blocked, rejected }

    init(directory: URL = DeviceHistory.storeURL.deletingLastPathComponent()) {
        url = directory.appendingPathComponent("pending-trial.json")
        pending = try? JSONDecoder().decode(TrialReport.self, from: Data(contentsOf: url))
    }

    mutating func begin(model: String, firmware: FirmwareFile, consent: Bool) throws {
        guard consent, pending == nil, Support.tier(model) == .experimental else { throw Problem.blocked }
        try firmware.validateForWrite(to: model, allowExperimental: true)
        let report = TrialReport(id: UUID(), model: model, version: firmware.version)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(report).write(to: url, options: .withoutOverwriting)
        pending = report
    }

    mutating func select(_ success: Bool) throws {
        guard var report = pending else { throw Problem.blocked }
        let outcome = success ? "success" : "failure"
        guard report.outcome == nil || report.outcome == outcome else { throw Problem.blocked }
        report.outcome = outcome
        try JSONEncoder().encode(report).write(to: url, options: .atomic)
        pending = report
    }

    func submit() async throws {
        guard let report = pending, report.outcome != nil else { throw Problem.blocked }
        var request = URLRequest(url: URL(string: "https://bolt.elusive.net/report")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(report)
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
