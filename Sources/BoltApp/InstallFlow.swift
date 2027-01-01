import Foundation
import GodoxKit

func copyText(_ english: String, _ chinese: String) -> String {
    L.current == .chinese ? chinese : english
}

enum VersionRisk: Equatable {
    case unknown, downgrade, none

    init(current: FirmwareVersion?, target: String) {
        guard let current, current.isParsable else { self = .unknown; return }
        self = FirmwareVersion(target) < current ? .downgrade : .none
    }

    func permits(acknowledged: Bool) -> Bool { self == .none || acknowledged }
}

struct InstallFlow {
    enum Source {
        case godox, saved, local

        var label: String {
            switch self {
            case .godox: return copyText("Downloaded from Godox", "从神牛下载")
            case .saved: return copyText("Saved on this Mac", "本机存档")
            case .local: return copyText("Local file", "本地文件")
            }
        }
    }

    struct Selection: Identifiable {
        let id = UUID()
        let firmware: FirmwareFile
        let source: Source
    }

    private(set) var selection: Selection?
    private(set) var review: Selection?

    mutating func prepare(_ firmware: FirmwareFile, source: Source, model: String) throws {
        reset()
        try firmware.validateForWrite(to: model, allowExperimental: true)
        selection = Selection(firmware: firmware, source: source)
        reopen()
    }

    mutating func reopen() {
        guard let selection else { return }
        review = Selection(firmware: selection.firmware, source: selection.source)
    }
    mutating func cancel() { review = nil }
    mutating func reset() { self = InstallFlow() }

    // Approval belongs only to the sheet currently displayed, once.
    mutating func approve(_ id: UUID) -> FirmwareFile? {
        guard let review, review.id == id else { return nil }
        cancel()
        return review.firmware
    }
}
