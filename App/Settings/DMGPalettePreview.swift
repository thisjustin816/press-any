import EmulatorDomain
import SwiftUI
import UIKit

enum DMGPaletteGroup: String, CaseIterable {
    case console = "Console Palettes"
    case button = "Button Palettes"
    case game = "Game Palettes"

    func contains(_ palette: DMGPalette) -> Bool {
        let group: Self = switch palette {
        case .dmgGreen, .pocket, .light: .console
        case .cgbOlive, .cgbZelda, .cgbMarioLand, .cgbMarioLand2, .cgbDonkeyKongLand, .cgbCamera: .game
        default: .button
        }
        return group == self
    }
}

enum DMGPalettePreview {
    static func image(for colors: [[UInt32]]) -> Image {
        Image(uiImage: thumbnail(for: colors))
            .renderingMode(.original)
    }

    static func thumbnail(for colors: [[UInt32]]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 24), format: format)
        return renderer.image { context in
            for (row, shades) in colors.enumerated() {
                for (column, rgb) in shades.enumerated() {
                    context.cgContext.setFillColor(UIColor(rgb888: rgb).cgColor)
                    context.cgContext.fill(CGRect(x: column * 8, y: row * 8, width: 8, height: 8))
                }
            }
        }.withRenderingMode(.alwaysOriginal)
    }
}
