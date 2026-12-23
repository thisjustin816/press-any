/// What a game reads after knocking, in the format docs/app-detection.md sets out for game makers.
public struct KnockAnswer: Equatable, Sendable {
    /// Goes up when bytes are added at the end. Bytes already there never move or change meaning.
    static let format: UInt8 = 1

    let bytes: [UInt8]

    /// `name` is ASCII and `version` is the app's, such as "2.0.1"; a part it leaves out is 0.
    public init(name: String, version: String) {
        let parts = version.split(separator: ".").prefix(3).map { part in
            // 255 is what a console without the answer gives.
            UInt8(clamping: min(Int(part) ?? 0, 254))
        }
        bytes = Array(name.utf8) + [Self.format] + parts + Array(repeating: 0, count: 3 - parts.count)
    }
}
