import Foundation
import SwiftUI
import GodoxKit

@MainActor
final class AppModel: ObservableObject {

    enum Stage: Equatable {
        case waiting                       // nothing plugged in
        case identifying
        case ready                         // device known, idle
        case updating(block: Int, of: Int)
        case finished
        case failed(String)
    }

    @Published private(set) var stage: Stage = .waiting
    @Published private(set) var identity: DeviceIdentity?
    @Published private(set) var generationName: String = ""
    @Published private(set) var catalogEntry: CatalogEntry?
    @Published private(set) var catalogError: String?
    @Published var selectedFirmware: FirmwareFile?
    @Published var selectedFirmwareURL: URL?
    @Published var showingPlan = false
    @Published private(set) var downloading = false
    @Published var confirmingUpdate = false
    @Published private(set) var deviceRecord: DeviceRecord?

    private var connection = UUID()
    var supportsWrites: Bool { deviceName == "iT32" }
    var updating: Bool {
        if case .updating = stage { return true }
        return false
    }
    var canWrite: Bool {
        supportsWrites && stage == .ready && selectedFirmware != nil && !downloading
    }

    private var device: HIDDevice?
    private var catalog: Catalog?
    private var pollTimer: Timer?
    private var lastSignature: String?

    var deviceName: String { identity?.deviceID ?? "" }

    /// The version we would install: an explicitly chosen file wins, else the catalog's latest.
    var targetVersion: String? {
        selectedFirmware?.version ?? catalogEntry?.version
    }

    /// Godox devices cannot report their installed firmware, so the only
    /// baseline is what Bolt itself last wrote. Nil means genuinely unknown —
    /// never a guess.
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
        poll()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        Task { await loadCatalog() }
    }

    func stop() {
        guard !updating else { return }
        connection = UUID()
        lastSignature = nil
        pollTimer?.invalidate()
        device?.close()
        device = nil
    }

    // MARK: - Device discovery

    private func poll() {
        // Don't disturb an in-flight update.
        if case .updating = stage { return }

        let found = (try? HIDDevice.discover(matching: Generations.allMatches)) ?? []
        let signature = found.map { "\($0.vendorID):\($0.productID):\($0.serialNumber):\($0.locationID)" }
            .joined(separator: ",")
        guard signature != lastSignature else { return }
        lastSignature = signature
        connection = UUID()
        identity = nil
        deviceRecord = nil
        selectedFirmware = nil
        selectedFirmwareURL = nil
        confirmingUpdate = false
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
        guard !updating else { return }
        lastSignature = nil
        poll()
    }

    // MARK: - Catalog

    private func loadCatalog() async {
        do {
            let c = try await Catalog.fetch()
            catalog = c
            catalogError = nil
            matchCatalog()
        } catch {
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

    func chooseFirmware() {
        guard !updating, !downloading else { return }
        let session = connection
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L.t("firmware.choose")
        guard panel.runModal() == .OK, let url = panel.url, session == connection else { return }
        do {
            let fw = try FirmwareFile(contentsOf: url)
            if supportsWrites { try fw.validateForWrite(to: deviceName) }
            selectedFirmware = fw
            selectedFirmwareURL = url
            stage = .ready
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    /// Downloads the catalog's latest firmware, expands it and selects it.
    func downloadLatest() {
        guard let url = catalogDownloadURL, !downloading, !updating,
              let entry = catalogEntry else { return }
        let session = connection
        downloading = true
        Task { @MainActor in
            defer { downloading = false }
            do {
                let (fw, fileURL, pdfURL) = try await FirmwareDownloader.fetch(url)
                guard session == connection else { return }
                guard fw.version == entry.version else { throw UpdateError.invalidImage }
                if supportsWrites { try fw.validateForWrite(to: deviceName) }
                // Keep every download — Godox discards old versions, we don't.
                let archive = FirmwareArchive()
                if let data = try? Data(contentsOf: fileURL) { _ = try? archive.store(data, as: fw) }
                if let pdfURL, let pdf = try? Data(contentsOf: pdfURL) {
                    _ = try? archive.storePDF(pdf, forDeviceID: fw.deviceID, version: fw.version)
                }
                selectedFirmware = fw
                selectedFirmwareURL = fileURL
                stage = .ready
            } catch {
                if session == connection { stage = .failed(error.localizedDescription) }
            }
        }
    }

    /// Runs a real firmware update on the connected device.
    func startUpdate() {
        guard canWrite, let device, let identity, let firmware = selectedFirmware,
              let generation = Generations.generation(for: identity.info.match)
        else { return }

        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Writing firmware")
        stage = .updating(block: 0, of: firmware.blockCount)
        Task { @MainActor in
            do {
                defer { ProcessInfo.processInfo.endActivity(activity) }
                try await Self.performUpdate(
                    device: device, identity: identity,
                    generation: generation, firmware: firmware
                ) { update in
                    Task { @MainActor in
                        guard self.updating else { return }
                        if case .writing(let b, let of) = update.phase {
                            self.stage = .updating(block: b, of: of)
                        }
                    }
                }
                if let identity = self.identity {
                    self.deviceRecord = DeviceHistory.recordFlash(identity, firmware: firmware)
                }
                stage = .finished
            } catch {
                stage = .failed(error.localizedDescription)
            }
        }
    }

    nonisolated private static func performUpdate(
        device: HIDDevice, identity: DeviceIdentity,
        generation: Generation, firmware: FirmwareFile,
        progress: @escaping (UpdateProgress) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try generation.update(device, identity: identity,
                                          firmware: firmware, progress: progress)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// Frames the update would emit — used by the plan inspector.
    func plannedFrames() -> [Frame] {
        guard let fw = selectedFirmware else { return [] }
        return G3().plan(for: fw)
    }
}
