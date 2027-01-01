import Foundation
import CryptoKit

/// A Godox `.bin` firmware container.
///
/// The image is plain STM32 flash content; everything identifying it lives in a
/// trailer appended to the end of the file:
///
///     [ payload ][ name UTF-8 ][ uint16 LE name length ][ 8-byte magic ]
///
/// e.g. `iT32_V1.17_神牛.bin`, from which the device ID and version are the
/// first two underscore-separated fields. The stock updater validates the magic
/// and refuses to flash an image whose device ID does not match the unit.
public struct FirmwareFile: Sendable {
    public static let magic: [UInt8] = [0xAA, 0x55, 0x66, 0x99, 0x77, 0x88, 0x22, 0x33]
    /// Bytes of trailer that are not the name: uint16 length + 8-byte magic.
    public static let trailerOverhead = 10

    /// The flashable image, with the trailer stripped.
    public let payload: Data
    private let containerSHA256: String
    /// The device field of the embedded name, e.g. `iT32`.
    ///
    /// - Important: one firmware can serve several models, in which case Godox
    ///   **concatenates** their identifiers with no separator — the iT30Pro S
    ///   image is named `iT30ProSiT30SV480S_V1.07.bin`, covering iT30ProS,
    ///   iT30S and V480S. So treat this as an opaque label and use
    ///   `matches(deviceID:)` to test applicability, never string equality.
    public let deviceID: String
    /// e.g. `V1.17`
    public let version: String
    /// The full embedded name, e.g. `iT32_V1.17_神牛.bin`
    public let name: String

    public var byteCount: Int { payload.count }

    /// Godox appends an MD5 of the image to the image itself, so the flashable
    /// payload is `[image][16-byte MD5]`. Inspection can report other layouts.
    /// Writing requires the expected size and a valid digest.
    public enum Integrity: Sendable, Equatable {
        /// Trailing 16 bytes are a correct MD5 of everything before them.
        case verified
        /// No trailing MD5 — either a different container layout, or corruption.
        case noEmbeddedDigest
        /// A digest is present and does NOT match. Do not flash this.
        case mismatch(expected: String, actual: String)
    }

    /// The firmware image proper, with the trailing digest removed.
    public var image: Data {
        integrity == .verified ? payload.dropLast(16) : payload
    }

    public var integrity: Integrity {
        guard payload.count > 16 else { return .noEmbeddedDigest }
        let body = payload.prefix(payload.count - 16)
        let tail = Data(payload.suffix(16))
        let actual = Data(Insecure.MD5.hash(data: body))
        if actual == tail { return .verified }

        // A body that is a whole number of KB is the shape the iT32 uses, so a
        // mismatch there is genuine corruption rather than a different layout.
        if body.count % 1024 == 0 {
            return .mismatch(expected: tail.map { String(format: "%02x", $0) }.joined(),
                             actual: actual.map { String(format: "%02x", $0) }.joined())
        }
        return .noEmbeddedDigest
    }
    /// Number of 1 KB blocks, rounded up — the unit the protocol works in.
    public var blockCount: Int { (payload.count + 1023) / 1024 }

    public enum ParseError: Error, LocalizedError {
        case tooSmall
        case badMagic
        case badNameLength
        case badName
        case malformedName(String)

        public var errorDescription: String? {
            switch self {
            case .tooSmall:
                return "That file is too small to be Godox firmware."
            case .badMagic:
                return "That file is not Godox firmware — the trailing signature is missing."
            case .badNameLength:
                return "The firmware trailer is corrupt (bad name length)."
            case .badName:
                return "The firmware trailer is corrupt (name is not valid UTF-8)."
            case .malformedName(let n):
                return "Unexpected firmware name format: \"\(n)\"."
            }
        }
    }

    public init(data: Data) throws {
        guard data.count > FirmwareFile.trailerOverhead else { throw ParseError.tooSmall }

        let bytes = [UInt8](data)
        guard Array(bytes.suffix(8)) == FirmwareFile.magic else { throw ParseError.badMagic }

        let lenLo = Int(bytes[bytes.count - 10])
        let lenHi = Int(bytes[bytes.count - 9])
        let nameLength = lenLo | (lenHi << 8)

        let nameEnd = bytes.count - FirmwareFile.trailerOverhead
        let nameStart = nameEnd - nameLength
        guard nameLength > 0, nameStart >= 0 else { throw ParseError.badNameLength }

        guard let name = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8) else {
            throw ParseError.badName
        }

        // Two shapes are known in the wild:
        //   iT32_V1.17_神牛.bin            -> 3 fields, version is field 1
        //   iT30ProSiT30SV480S_V1.07.bin   -> 2 fields, version still field 1
        //                                     but carries the ".bin" extension
        let fields = name.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count >= 2, !fields[0].isEmpty, !fields[1].isEmpty else {
            throw ParseError.malformedName(name)
        }
        var versionField = String(fields[1])
        if versionField.lowercased().hasSuffix(".bin") {
            versionField = String(versionField.dropLast(4))
        }
        guard !versionField.isEmpty else { throw ParseError.malformedName(name) }

        containerSHA256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        self.payload = data.prefix(nameStart)
        self.name = name
        self.deviceID = String(fields[0])
        self.version = versionField
    }

    public init(contentsOf url: URL) throws {
        try self.init(data: try Data(contentsOf: url))
    }

    /// Only expand model combinations documented by a known container.
    public func matches(deviceID reportedID: String) -> Bool {
        guard !reportedID.isEmpty else { return false }
        if deviceID == "iT30ProSiT30SV480S" {
            return ["iT30ProS", "iT30S", "V480S"].contains(reportedID)
        }
        return deviceID == reportedID
    }

    /// Both UI and CLI use this before allowing the first update report.
    public func validateForWrite(to model: String, allowExperimental: Bool = false) throws {
        if let expected = Support.trials[model] {
            guard allowExperimental else { throw UpdateError.experimentalAppRequired }
            guard name == "\(model)_\(expected.version).bin",
                  containerSHA256 == expected.hash, integrity == .verified else {
                throw UpdateError.experimentalMismatch(model, expected.version)
            }
            return
        }
        // Pin the entire official Sony download. The shared container name
        // alone must never authorize writes to an iT30S or V480S.
        if model == "iT30ProS" {
            guard name == "iT30ProSiT30SV480S_V1.07.bin",
                  byteCount == 672 * 1024 + 16, integrity == .verified,
                  containerSHA256 == "f54deb64665cadb4927bfdf74553402cd33b6f392c3e74a5129bc2377fd16f55"
            else { throw UpdateError.unverifiedSonyImage }
            return
        }
        guard model == "iT32" else {
            throw UpdateError.notImplemented(generation: model, reason: "Writing is unavailable for this model.")
        }
        guard matches(deviceID: model),
              name.range(of: #"^iT32_V[0-9]+(?:\.[0-9]+)+(?:_神牛)?\.bin\z"#, options: .regularExpression) != nil
        else { throw UpdateError.deviceMismatch(expected: name, got: model) }
        if FirmwareVersion(version) == FirmwareVersion("V1.17"),
           containerSHA256 != "3d358b8f83f4a63913e159293ece74476895073d04d7949a26621e233c1fe844" {
            throw UpdateError.unverifiedIT32Image
        }
        guard payload.count == 900 * 1024 + 16 else {
            throw UpdateError.invalidImage
        }
        switch integrity {
        case .verified: return
        case .mismatch(let expected, let actual):
            throw UpdateError.corruptFirmware(expected: expected, actual: actual)
        case .noEmbeddedDigest: throw UpdateError.invalidImage
        }
    }

    /// The 1 KB block at `index`, `0xFF`-padded to a full block.
    public func block(_ index: Int) -> [UInt8] {
        let start = index * 1024
        guard start < payload.count else { return [UInt8](repeating: 0xFF, count: 1024) }
        let end = min(start + 1024, payload.count)
        var b = [UInt8](payload[payload.startIndex.advanced(by: start)..<payload.startIndex.advanced(by: end)])
        if b.count < 1024 { b.append(contentsOf: [UInt8](repeating: 0xFF, count: 1024 - b.count)) }
        return b
    }
}
