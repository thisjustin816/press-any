import EmulatorDomain
import GameplayInput
import QuickPlay
import UIKit
import XCTest
@testable import PressAny

/// Games that color the on-screen controller.
@MainActor
final class ControllerColorsTests: XCTestCase {
    /// What `TestROMs/roms/knock.gbc` gives.
    private static let knockColors = ControllerColors(bytes: [46, 160, 120, 70, 60, 130])!

    func testInkStaysReadableOnAnyColorAndTheBodyKeepsTheTheme() {
        for theme in [ControllerPalette.classic, .dark] {
            for bytes: [UInt8] in [[0, 0, 0, 255, 255, 255], [255, 255, 0, 0, 0, 255], [119, 119, 119, 200, 30, 90]] {
                let colors = ControllerColors(bytes: bytes)!
                let palette = theme.wearing(colors)
                XCTAssertGreaterThan(palette.pillText.contrast(with: UIColor(colors.pad)), 3.9, "\(bytes)")
                XCTAssertGreaterThan(palette.buttonText!.contrast(with: UIColor(colors.buttons)), 3.9, "\(bytes)")
                XCTAssertEqual(palette.bodyTop, theme.bodyTop)
                XCTAssertEqual(palette.lettering, theme.lettering)
            }
        }
    }

    func testEveryLayoutWearsTheColorsOnItsControls() throws {
        for style in TouchControlStyle.allCases {
            for size in [CGSize(width: 440, height: 956), CGSize(width: 956, height: 440)] {
                for theme in [ControllerTheme.classic, .dark] {
                    let name = "controller-colors-\(style)-\(size.width > size.height ? "landscape" : "portrait")-\(theme)"
                    let view = TouchControllerView(frame: CGRect(origin: .zero, size: size))
                    view.style = style
                    view.theme = theme
                    view.layoutIfNeeded()
                    let plain = try image(of: view)
                    view.wear(Self.knockColors)
                    XCTAssertEqual(view.gameColors, Self.knockColors)
                    let worn = try image(of: view)
                    for control in [TouchControl.dpad, .a, .b, .start, .select] {
                        let rect = try XCTUnwrap(view.layout.drawnRect(control), name)
                        let area = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
                        XCTAssertNotEqual(try pixels(plain, in: area), try pixels(worn, in: area), "\(name) \(control)")
                    }
                    let corner = CGRect(x: 0, y: size.height - 12, width: 12, height: 12)
                    XCTAssertEqual(try pixels(plain, in: corner), try pixels(worn, in: corner), "\(name) keeps its body")
                    let attachment = XCTAttachment(image: UIImage(cgImage: worn))
                    attachment.name = name
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }

    func testColorsAreRememberedForTheirROMOnly() throws {
        let (defaults, remove) = try makeDefaults()
        defer { remove() }
        let first = RememberedControllerColors(imageSHA256: "a", defaults: defaults)
        let second = RememberedControllerColors(imageSHA256: "b", defaults: defaults)
        XCTAssertNil(first.colors)
        first.remember(Self.knockColors)
        XCTAssertEqual(first.colors, Self.knockColors)
        XCTAssertNil(second.colors)
        let other = ControllerColors(bytes: [1, 2, 3, 4, 5, 6])!
        second.remember(other)
        XCTAssertEqual(first.colors, Self.knockColors)
        XCTAssertEqual(second.colors, other)
    }

    func testAGameColorsTheControllerAndGetsItsColorsBackWhenItResumes() throws {
        let (defaults, remove) = try makeDefaults()
        defer { remove() }
        let remembered = RememberedControllerColors(imageSHA256: "knock", defaults: defaults)
        let gameplay = try open("knock", remembering: remembered)
        XCTAssertNil(gameplay.controllerColors)
        XCTAssertTrue(wait { gameplay.controllerColors != nil })
        XCTAssertEqual(gameplay.controllerColors, Self.knockColors)
        XCTAssertTrue(wait { remembered.colors == Self.knockColors })

        // A game that never sends colors stands in for one resumed after it sent them.
        let resumed = try open("gbdk450-link", remembering: remembered)
        XCTAssertTrue(wait { resumed.controllerColors == Self.knockColors })
        let plain = try open("gbdk450-link", remembering: RememberedControllerColors(imageSHA256: "plain", defaults: defaults))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertNil(plain.controllerColors)
    }

    private var windows: [UIWindow] = []
    private var folders: [URL] = []

    override func tearDown() async throws {
        for window in windows {
            (window.rootViewController as? GameplayViewController)?.requestClose()
            window.isHidden = true
        }
        windows = []
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
    }

    /// Plays a test ROM in Quick Play, on screen.
    private func open(_ rom: String, remembering colors: RememberedControllerColors) throws -> GameplayViewController {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        folders.append(root)
        let container = try AppContainer(rootURL: root)
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: rom, withExtension: "gbc"))
        let runtime = QuickPlayRuntimeSession(
            session: try container.quickPlayWorkspace.start(romURL: url),
            coreRegistry: container.coreRegistry, assetStore: container.fileStore
        )
        try runtime.start()
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
        gameplay.rememberedColors = colors
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = gameplay
        window.makeKeyAndVisible()
        windows.append(window)
        return gameplay
    }

    private func makeDefaults() throws -> (UserDefaults, () -> Void) {
        let suite = "ControllerColorsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    private func wait(until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return condition()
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
