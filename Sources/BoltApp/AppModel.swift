import Foundation
import SwiftUI
import UniformTypeIdentifiers
import GodoxKit

@MainActor
final class AppModel: ObservableObject {

    enum Stage: Equatable {
        case waiting                       // nothing plugged in
        case identifying
        case ready                         // device known, idle
        case updating(block: Int, of: Int)
        case finished
        case interrupted(String)
        case failed(String)
    }

    let protection = TransferWindowGuard()
    @Published private(set) var stage: Stage = .waiting {
        didSet { protection.setActive(updating) }
    }
    @Published private(set) var identity: DeviceIdentity?
    @Published private(set) var generationName: String = ""
    @Published private(set) var catalogEntry: CatalogEntry?
    @Published private(set) var catalogError: String?
    @Published private(set) var flow = InstallFlow()
    @Published private(set) var downloading = false
    @Published private(set) var loadingCatalog = false
    @Published private(set) var saved: [FirmwareFile] = []
    @Published var editingVersion: DeviceRecord?
    @Published private(set) var inspection: FirmwareFile?
    @Published private(set) var archiveRevision = 0
    @Published var showingPlan = false
    private var downloadTask: Task<Void, Never>?
    private var archiveTask: Task<Void, Never>?
    @Published private(set) var deviceRecord: DeviceRecord?

    private var connection = UUID()
    var tier: Support { Support.tier(deviceName) }
    var supportsWrites: Bool { tier != .unsupported }
    @Published private(set) var reports = TrialReports()
    @Published var sendingReport = false
    @Published var showReport = false { didSet { if showReport { reportError = nil } } }
    @Published var reportError: String?

    func sendReport(success: Bool, reason: FailureReason?) {
        guard !sendingReport, !updating, let pending = reports.pending else { return }
        sendingReport = true
        reportError = nil
        Task {
            defer { sendingReport = false }
            do {
                try reports.select(success, reason: reason)
                if pending.outcome == nil, let id = pending.localDeviceID, success || reason == .restart,
                   let updated = DeviceHistory.confirm(id: id, version: success ? pending.version : nil,
                                                       restartFailed: !success, matchingReport: pending.id) {
                    if deviceRecord?.id == id { deviceRecord = updated }
                    previousDevices = DeviceHistory.load().filter { $0.hasSerial }
                }
            } catch {
                reportError = copyText("Couldn’t save your result. Check local storage and try again.", "无法保存结果。请检查本地存储后重试。")
                return
            }
            do { try await reports.submit() }
            catch {
                reportError = copyText("Delivery unconfirmed. Your result is saved. Retry when online.", "尚未确认送达。结果已保存，请联网重试。")
                return
            }
            do {
                try reports.clear(id: pending.id)
                showReport = false
            } catch {
                reportError = copyText("Report received. Couldn’t clear the local copy. Check storage and retry.", "报告已收到。无法清除本机副本，请检查存储后重试。")
            }
        }
    }
    var updating: Bool {
        if case .updating = stage { return true }
        return false
    }
    var showingResult: Bool {
        switch stage {
        case .finished, .interrupted: return true
        default: return false
        }
    }

    var busy: Bool { stage == .identifying || updating || showingResult || downloading || flow.review != nil }

    private var device: HIDDevice?
    @Published private(set) var previousDevices: [DeviceRecord] = []
    @Published private(set) var checkedAt: Date?
    @Published private var catalog: Catalog?

    var previousFlashes: [PreviousFlash] {
        PreviousFlash.rows(previousDevices, catalog: loadingCatalog || catalogError != nil ? nil : catalog)
    }
    private var pollTimer: Timer?
    private var lastSignature: String?

    var deviceName: String { identity?.deviceID ?? "" }

    var deviceLabel: String { Self.label(for: deviceName) }

    static func label(for deviceName: String) -> String {
        let mounts: [Character: String] = [
            "S": copyText("Sony", "索尼"), "C": copyText("Canon", "佳能"),
            "N": copyText("Nikon", "尼康"), "F": copyText("Fujifilm", "富士"),
            "O": copyText("Olympus / Panasonic", "奥林巴斯 / 松下"), "L": copyText("Leica", "徕卡")
        ]
        let family = String(deviceName.dropLast())
        guard ["iT30Pro", "V480", "V1mid"].contains(family),
              let suffix = deviceName.last, let mount = mounts[suffix] else { return "Godox \(deviceName)" }
        return "Godox \(family) \(suffix) (\(mount))"
    }

    var usbID: String {
        guard let serial = identity?.info.serialNumber, !serial.isEmpty else {
            return copyText("USB serial unavailable", "无 USB 序列号")
        }
        return copyText("USB serial \(serial)", "USB 序列号 \(serial)")
    }

    @discardableResult
    func confirm(_ id: String, version: String?, failed: Bool = false) -> Bool {
        guard !updating, let record = DeviceHistory.confirm(id: id, version: version, restartFailed: failed) else { return false }
        if deviceRecord?.id == id { deviceRecord = record }
        previousDevices = DeviceHistory.load().filter { $0.hasSerial }
        return true
    }

    var eligibleLatest: Bool {
        guard let entry = catalogEntry else { return false }
        return Support.eligible(deviceName, version: entry.version)
    }

    var updateAvailable: Bool? {
        guard let entry = catalogEntry else { return nil }
        guard let known = deviceRecord?.knownVersion, known.isParsable else { return nil }
        let latest = FirmwareVersion(entry.version)
        guard latest.isParsable else { return nil }
        return known < latest
    }

    var lastWrittenSummary: String? {
        guard let record = deviceRecord, let version = record.lastFlashedVersion else { return nil }
        guard let when = record.lastFlashedAt else { return version }
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none
        return "\(version) · \(f.string(from: when))"
    }

    // MARK: - Lifecycle

    func start() {
        pollTimer?.invalidate()
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        retryCatalog()
    }

    func stop() {
        guard !updating else { return }
        if !showingResult { resetSelection() }
        lastSignature = nil
        pollTimer?.invalidate()
        device?.close()
        device = nil
    }

    // MARK: - Device discovery

    private func resetSelection() {
        connection = UUID()
        downloadTask?.cancel()
        downloading = false
        archiveTask?.cancel()
        saved = []
        inspection = nil
        showingPlan = false
        flow.reset()
    }

    func dismissResult() {
        guard showingResult else { return }
        stage = .waiting
        rescan()
    }

    private func poll() {
        // Don't disturb an in-flight update.
        guard !updating, !showingResult else { return }

        let found: [HIDDeviceInfo]
        do { found = try HIDDevice.discover(matching: Generations.allMatches) }
        catch {
            lastSignature = nil
            resetSelection()
            editingVersion = nil
            device?.close()
            device = nil
            identity = nil
            deviceRecord = nil
            catalogEntry = nil
            stage = .failed(error.localizedDescription)
            return
        }
        let signature = found.map { "\($0.vendorID):\($0.productID):\($0.serialNumber):\($0.locationID)" }
            .joined(separator: ",")
        guard signature != lastSignature else { return }
        editingVersion = nil
        lastSignature = signature
        previousDevices = DeviceHistory.load().filter { $0.hasSerial }
        resetSelection()
        identity = nil
        deviceRecord = nil
        catalogEntry = nil

        device?.close()
        device = nil

        guard found.count <= 1 else {
            stage = .failed(HIDError.ambiguous.localizedDescription)
            return
        }
        guard let info = found.first, let gen = Generations.generation(for: info.match) else {
            identity = nil
            catalogEntry = nil
            generationName = ""
            stage = .waiting
            return
        }

        generationName = gen.name
        stage = .identifying

        connect(info: info, generation: gen)
    }

    private func connect(info: HIDDeviceInfo, generation gen: Generation) {
        let session = connection
        Task { @MainActor in
            do {
                let (dev, id) = try await Self.openAndIdentify(info: info, generation: gen)
                guard session == connection else { dev.close(); return }
                self.device = dev
                self.identity = id
                self.deviceRecord = DeviceHistory.recordSeen(id)
                self.stage = .ready
                self.matchCatalog()
                self.refreshArchive()
            } catch {
                if session == connection { self.stage = .failed(error.localizedDescription) }
            }
        }
    }

    /// Opening and identifying blocks, so it runs off the main actor.
    nonisolated private static func openAndIdentify(
        info: HIDDeviceInfo, generation gen: Generation
    ) async throws -> (HIDDevice, DeviceIdentity) {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let dev = try HIDDevice.open(matching: [info.match])
                    do {
                        let id = try gen.identify(dev)
                        cont.resume(returning: (dev, id))
                    } catch { dev.close(); throw error }
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func rescan() {
        guard !busy else { return }
        lastSignature = nil
        poll()
    }

    // MARK: - Catalog

    func retryCatalog() {
        guard !loadingCatalog else { return }
        previousDevices = DeviceHistory.load().filter { $0.hasSerial }
        loadingCatalog = true
        catalogError = nil
        Task { await loadCatalog() }
    }

    private func loadCatalog() async {
        defer { loadingCatalog = false }
        do {
            let c = try await Catalog.fetch()
            checkedAt = Date()
            catalog = c
            catalogError = nil
            matchCatalog()
        } catch {
            catalog = nil
            catalogEntry = nil
            catalogError = error.localizedDescription
        }
    }

    private func matchCatalog() {
        guard let id = identity, let catalog else { return }
        catalogEntry = catalog.entry(forDeviceID: id.deviceID)
    }

    var catalogDownloadURL: URL? {
        guard let catalog, let entry = catalogEntry else { return nil }
        return catalog.downloadURL(for: entry)
    }

    // MARK: - Firmware selection

    private func refreshArchive() {
        guard supportsWrites else { return }
        let session = connection
        let model = deviceName
        archiveTask?.cancel()
        archiveTask = Task {
            let files = await Task.detached(priority: .utility) {
                let archive = FirmwareArchive()
                return archive.versions(forDeviceID: model).filter {
                    (try? $0.validateForWrite(to: model, allowExperimental: true)) != nil
                }
            }.value
            guard session == connection, !Task.isCancelled else { return }
            saved = files
        }
    }

    func chooseFirmware() {
        guard !busy, identity != nil else { return }
        let session = connection
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.allowsOtherFileTypes = false
        panel.message = copyText("Choose an official .bin file. Extract ZIP files first.",
                                 "请选择官方 .bin 文件。请先解压 ZIP 文件。")
        guard panel.runModal() == .OK, let url = panel.url, session == connection else { return }
        prepare(.local) { try FirmwareFile(contentsOf: url) }
    }

    func chooseSaved(_ file: FirmwareFile) {
        guard !busy, supportsWrites else { return }
        prepare(.saved) { file }
    }

    private func prepare(_ source: InstallFlow.Source, load: () throws -> FirmwareFile) {
        flow.reset()
        inspection = nil
        do {
            let file = try load()
            if supportsWrites {
                try flow.prepare(file, source: source, model: deviceName)
            } else {
                inspection = file
            }
            stage = .ready
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    func downloadLatest() {
        guard !busy, eligibleLatest, let url = catalogDownloadURL, let entry = catalogEntry else { return }
        let session = connection
        flow.reset()
        inspection = nil
        stage = .ready
        downloading = true
        downloadTask = Task {
            defer { if session == connection { downloading = false } }
            do {
                let (fw, fileURL, pdfURL) = try await FirmwareDownloader.fetch(url)
                defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent()) }
                guard session == connection else { return }
                guard fw.version == entry.version else {
                    stage = .failed(copyText("Godox listed \(entry.version), but the download contains \(fw.version). Refresh the catalog.",
                                             "神牛目录版本 \(entry.version) 与下载文件 \(fw.version) 不符。请刷新目录。"))
                    return
                }
                prepare(.godox) { fw }
                guard stage == .ready else { return }
                let archive = FirmwareArchive()
                if let data = try? Data(contentsOf: fileURL) { _ = try? archive.store(data, as: fw) }
                if let pdfURL, let pdf = try? Data(contentsOf: pdfURL) {
                    _ = try? archive.storePDF(pdf, forDeviceID: fw.deviceID, version: fw.version)
                }
                archiveRevision += 1
                refreshArchive()
            } catch {
                if session == connection { stage = .failed(error.localizedDescription) }
            }
        }
    }

    func reviewAgain() {
        guard !busy, stage == .ready else { return }
        flow.reopen()
    }

    func cancelReview() { flow.cancel() }

    func startUpdate(approval: UUID, experimentalConsent: Bool, versionConsent: Bool) {
        // Recheck USB topology at confirmation, including a second attached flash.
        poll()
        guard supportsWrites, stage == .ready, !downloading, let device, let identity,
              let generation = Generations.generation(for: identity.info.match) as? G3,
              let target = flow.review?.firmware.version,
              VersionRisk(current: deviceRecord?.knownVersion, target: target).permits(acknowledged: versionConsent),
              let firmware = flow.approve(approval) else { return }

        let trial = tier == .experimental
        do {
            try generation.validate(device, identity: identity, firmware: firmware, experimental: trial)
        } catch {
            flow.reset()
            stage = .failed(error.localizedDescription)
            return
        }
        if trial {
            do {
                try reports.begin(model: deviceName, firmware: firmware, consent: experimentalConsent, localDeviceID: deviceRecord?.hasSerial == true ? deviceRecord?.id : nil)
            } catch {
                flow.reset()
                stage = .failed(copyText("Cannot start an experimental install. Submit your pending report or check local storage.",
                                         "无法开始实验性安装。请先提交待处理报告或检查本地存储。"))
                return
            }
        }
        // Invalidate the old baseline before USB writes, even if the process exits mid-transfer.
        guard let record = deviceRecord,
              let started = DeviceHistory.confirm(id: record.id, version: nil, startingTransfer: true) else {
            if trial, let pending = reports.pending { try? reports.clear(id: pending.id) }
            flow.reset()
            stage = .failed(copyText("Couldn’t save device history. Check local storage.", "无法保存设备记录。请检查存储空间。"))
            return
        }
        deviceRecord = started
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Writing firmware")
        stage = .updating(block: 0, of: 0)
        Task { @MainActor in
            do {
                defer { ProcessInfo.processInfo.endActivity(activity) }
                try await Self.performUpdate(
                    device: device, identity: identity,
                    generation: generation, firmware: firmware, experimental: trial
                ) { update in
                    Task { @MainActor in
                        guard self.updating else { return }
                        switch update.phase {
                        case .erasing:
                            self.stage = .updating(block: 0, of: firmware.blockCount)
                        case .writing(let b, let of):
                            self.stage = .updating(block: b, of: of)
                        default: break
                        }
                    }
                }
                if let identity = self.identity {
                    self.deviceRecord = DeviceHistory.recordFlash(identity, firmware: firmware, reportID: trial ? reports.pending?.id : nil)
                }
                stage = .finished
            } catch {
                stage = .interrupted(error.localizedDescription)
            }
            device.close()
            self.device = nil
        }
    }

    nonisolated private static func performUpdate(
        device: HIDDevice, identity: DeviceIdentity,
        generation: G3, firmware: FirmwareFile, experimental: Bool,
        progress: @escaping (UpdateProgress) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try generation.update(device, identity: identity,
                                          firmware: firmware, experimental: experimental, progress: progress)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// Frames the update would emit — used by the plan inspector.
    func plannedFrames() -> [Frame] {
        guard let fw = inspection else { return [] }
        return G3().plan(for: fw)
    }
}
