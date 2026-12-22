import Foundation
import SameBoyBridge

/// Finds the border a game sends a Super Game Boy, by running it on one of its own off the
/// emulation thread. A game that sends its border only once a player presses a button, or later
/// than the time allowed, has none here.
final class SuperGameBoyBorderCapture: @unchecked Sendable {
    /// Ten seconds of play, as long as SameBoy itself looks for a border.
    private static let frames: UInt32 = 600

    private let lock = NSLock()
    private let finished = DispatchGroup()
    private var border: Data?

    init(image: Data, bootROM: Data) {
        DispatchQueue.global(qos: .userInitiated).async(group: finished) { [self] in
            var found = Data(count: Int(SB_BORDER_BYTES))
            let sent = found.withUnsafeMutableBytes { found in
                image.withUnsafeBytes { image in
                    bootROM.withUnsafeBytes { boot in
                        SBCaptureBorder(
                            image.bindMemory(to: UInt8.self).baseAddress, image.count,
                            boot.bindMemory(to: UInt8.self).baseAddress, boot.count, Self.frames,
                            found.bindMemory(to: UInt8.self).baseAddress
                        )
                    }
                }
            }
            if sent { lock.withLock { border = found } }
        }
    }

    /// The border, as SBSetCapturedBorder takes it, or nil until one is found.
    var foundBorder: Data? { lock.withLock { border } }

    func wait() { finished.wait() }
}
