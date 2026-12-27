import Foundation
#if canImport(PDFKit)
import PDFKit
#endif

/// One version's entry in a firmware changelog.
public struct ChangelogEntry: Sendable, Identifiable {
    public let version: FirmwareVersion
    public let versionRaw: String
    /// As printed in the PDF (YY/MM/DD), or nil if none was found.
    public let date: String?
    public let notes: String
    public let language: CatalogLanguage

    public var id: String { "\(language.rawValue):\(versionRaw)" }
}

/// Extracts the version-history table from a Godox "Firmware Instructions" PDF.
///
/// These PDFs carry ToUnicode CMaps, so the text layer extracts cleanly with no
/// OCR — `PDFKit` reads it natively. Each PDF holds the cumulative history up to
/// its own version, so the newest one archived for a device is the fullest.
///
/// The table repeats in Chinese and English; entries are tagged by language and
/// selected on request.
public enum Changelog {

    /// Native text extraction. Returns nil if PDFKit is unavailable or the file
    /// has no text layer.
    public static func extractText(pdf url: URL) -> String? {
        #if canImport(PDFKit)
        return PDFDocument(url: url)?.string
        #else
        return nil
        #endif
    }

    public static func entries(pdf url: URL,
                               language: CatalogLanguage = .system) -> [ChangelogEntry] {
        guard let text = extractText(pdf: url) else { return [] }
        return select(parse(text), language: language)
    }

    /// Picks one language, newest first, falling back to the other language if
    /// the requested one has no rows.
    public static func select(_ all: [ChangelogEntry],
                              language: CatalogLanguage) -> [ChangelogEntry] {
        let wanted = all.filter { $0.language == language }
        let chosen = wanted.isEmpty ? all : wanted
        var seen = Set<String>()
        return chosen
            .filter { seen.insert($0.versionRaw).inserted }
            .sorted { $0.version > $1.version }
    }

    // MARK: - Parsing

    private static let versionLine = try! NSRegularExpression(
        pattern: #"^\s*V(\d+(?:\.\d+)+)\b\s*(.*)$"#)
    private static let dateToken = try! NSRegularExpression(
        pattern: #"\b\d{1,2}/\d{1,2}/\d{1,2}\b"#)
    /// Only genuine section boundaries end an entry — NOT a mid-table "Note:"
    /// sub-line, which is part of the version's own annotation. Catches both
    /// language section headers and both-language footers so the trailing
    /// "download the manual" note never leaks into the last version.
    private static let terminator = try! NSRegularExpression(
        pattern: #"(Firmware Release Note|Godox\s+固件|www\.|For more details|newest instruction|详细规格)"#)

    static func parse(_ text: String) -> [ChangelogEntry] {
        var entries: [ChangelogEntry] = []

        var curVersion: String?
        var curLines: [String] = []

        func flush() {
            guard let v = curVersion else { return }
            var blob = curLines.joined(separator: " ")

            // Pull out the date, then strip every date token from the notes.
            var date: String?
            if let m = dateToken.firstMatch(in: blob, range: NSRange(blob.startIndex..., in: blob)),
               let r = Range(m.range, in: blob) {
                date = String(blob[r])
            }
            blob = dateToken.stringByReplacingMatches(
                in: blob, range: NSRange(blob.startIndex..., in: blob), withTemplate: "")
            let notes = blob.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)

            let lang: CatalogLanguage = notes.unicodeScalars.contains { $0.value >= 0x3400 }
                ? .chinese : .english
            entries.append(ChangelogEntry(version: FirmwareVersion("V\(v)"),
                                          versionRaw: "V\(v)", date: date,
                                          notes: notes, language: lang))
            curVersion = nil
            curLines = []
        }

        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let range = NSRange(line.startIndex..., in: line)

            if let m = versionLine.firstMatch(in: line, range: range) {
                flush()                                   // close the previous row
                curVersion = (line as NSString).substring(with: m.range(at: 1))
                let remainder = (line as NSString).substring(with: m.range(at: 2))
                if !remainder.trimmingCharacters(in: .whitespaces).isEmpty { curLines = [remainder] }
                continue
            }
            if terminator.firstMatch(in: line, range: range) != nil {
                flush()                                   // a terminator ends the current row
                continue
            }
            if curVersion != nil {
                let t = line.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { curLines.append(t) }
            }
        }
        flush()
        return entries
    }
}
