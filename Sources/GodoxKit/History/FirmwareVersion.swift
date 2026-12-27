import Foundation

/// A Godox version string such as `V1.17`, ordered sensibly.
///
/// Comparison is component-wise and numeric, so `V1.17` correctly sorts above
/// `V1.9` — a plain string compare gets that backwards, which matters because
/// Godox has shipped both.
public struct FirmwareVersion: Comparable, CustomStringConvertible, Sendable, Codable {
    public let raw: String
    public let components: [Int]

    public init(_ raw: String) {
        self.raw = raw
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
            .drop { $0 == "V" || $0 == "v" }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        self.components = numbers.count == parts.count && numbers.allSatisfy({ $0 >= 0 }) ? numbers : []
    }

    public var description: String { raw }

    /// False when the string carried no digits at all — treat as unknown
    /// rather than as version zero.
    public var isParsable: Bool { !components.isEmpty }

    public static func < (a: FirmwareVersion, b: FirmwareVersion) -> Bool {
        let count = max(a.components.count, b.components.count)
        for i in 0..<count {
            let l = i < a.components.count ? a.components[i] : 0
            let r = i < b.components.count ? b.components[i] : 0
            if l != r { return l < r }
        }
        return false
    }

    public static func == (a: FirmwareVersion, b: FirmwareVersion) -> Bool {
        !(a < b) && !(b < a)
    }
}
