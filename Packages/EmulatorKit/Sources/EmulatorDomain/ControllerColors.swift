import Foundation

/// The colors a game gives the on-screen controller, as docs/app-detection.md describes.
public struct ControllerColors: Equatable, Sendable {
    public struct Color: Equatable, Sendable {
        public let red, green, blue: UInt8
    }

    /// Red, green and blue for each of the two colors.
    public static let byteCount = 6

    /// A and B.
    public let buttons: Color
    /// The D-pad, START and SELECT.
    public let pad: Color
    public let bytes: [UInt8]

    public init?(bytes: [UInt8]) {
        guard bytes.count == Self.byteCount else { return nil }
        self.bytes = bytes
        buttons = Color(red: bytes[0], green: bytes[1], blue: bytes[2])
        pad = Color(red: bytes[3], green: bytes[4], blue: bytes[5])
    }
}
