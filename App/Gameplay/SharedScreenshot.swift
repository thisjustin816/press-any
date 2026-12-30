import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A screenshot as it is shared: large enough to look right in Photos or a message, with each of the
/// game's pixels a sharp square. Captures keeps the original.
enum SharedScreenshot {
    enum Failure: Error {
        case unreadable
        case encoderFailed
    }

    /// 960 x 864 for a Game Boy picture and 1440 x 960 for a Game Boy Advance one.
    static let scale = 6

    static func enlarge(_ png: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw Failure.encoderFailed }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(origin: .zero, size: size))
        let output = NSMutableData()
        guard let enlarged = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.encoderFailed }
        CGImageDestinationAddImage(destination, enlarged, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encoderFailed }
        return output as Data
    }
}
