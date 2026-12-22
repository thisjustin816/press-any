import GameplayInput
import UIKit
import XCTest
@testable import PressAny

@MainActor
final class TouchControllerDrawingTests: XCTestCase {
    func testEveryLayoutDrawsEachOfItsControls() throws {
        for console in [TouchConsole.gameBoy, .gameBoyAdvance] {
            for style in TouchControlStyle.allCases {
                for size in [CGSize(width: 440, height: 956), CGSize(width: 956, height: 440)] {
                    for theme in [ControllerTheme.classic, .dark] {
                        let name = "controller-\(console)-\(style)-\(size.width > size.height ? "landscape" : "portrait")-\(theme)"
                        let view = TouchControllerView(frame: CGRect(origin: .zero, size: size))
                        view.console = console
                        view.style = style
                        view.theme = theme
                        view.layoutIfNeeded()
                        let drawn = try image(of: view)
                        view.showsControls = false
                        let empty = try image(of: view)
                        var controls: [TouchControl] = [.dpad, .a, .b, .start, .select]
                        if console == .gameBoyAdvance { controls += [.l, .r] }
                        for control in controls {
                            let rect = try XCTUnwrap(view.layout.drawnRect(control), name)
                            let area = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                            XCTAssertNotEqual(try pixels(drawn, in: area), try pixels(empty, in: area), "\(name) \(control)")
                        }
                        let attachment = XCTAttachment(image: UIImage(cgImage: drawn))
                        attachment.name = name
                        attachment.lifetime = .keepAlways
                        add(attachment)
                    }
                }
            }
        }
    }

    private static let scale: CGFloat = 2

    private func image(of view: UIView) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        return try XCTUnwrap(UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in view.draw(view.bounds) }.cgImage)
    }

    private func pixels(_ image: CGImage, in area: CGRect) throws -> Data {
        let scaled = area.applying(CGAffineTransform(scaleX: Self.scale, y: Self.scale)).integral
        return try XCTUnwrap(UIImage(cgImage: XCTUnwrap(image.cropping(to: scaled))).pngData())
    }
}
