import Foundation

/// Features on the Plus screen. The roadmap follows docs/product.md,
/// excluding crash reporting, usage counts and link play, which is free.
enum PlusRoadmap {
    struct Item: Identifiable, Equatable {
        let title: String
        let detail: String
        var id: String { title }
    }

    static let includedToday = [
        .customGameplay,
        .appIcons,
        .autoStateHistory,
        .timedStates,
        .rewind,
        .slowMotion,
        .model,
        .printBackgrounds,
        .printHistory,
        Item(title: "Longer Recordings", detail: "Record gameplay for as long as you play. Without Plus, a recording stops and is kept at one minute."),
        .borders,
        .layoutEditor,
        .saveMigration,
    ]

    static let upcoming = [
        Item(title: "iCloud Sync", detail: "Saves, states, settings and library details on all your devices. ROMs stay on each device."),
        Item(title: "Community Catalog", detail: "Game details, expected hashes and patch links from a shared catalog and other sources. Never ROMs."),
        Item(title: "Tags", detail: "Label Games your own way and filter the library by them."),
        Item(title: "More Imports", detail: "7z archives, and a game with its saves, patches, artwork and manuals in one step."),
        Item(title: "Artwork and Documents", detail: "Multiple artwork images, regional covers, and manuals and guides that open over a paused game."),
        Item(title: "Frame Advance", detail: "Move a game on one frame at a time, with a frame counter."),
        Item(title: "Quick Actions", detail: "Save, load, rewind and more from the game menu, controller buttons and touch controls."),
        Item(title: "Shader Library", detail: "More screen effects, downloaded from license-checked sources and chosen with the community."),
        Item(title: "Gameplay Notes", detail: "Timestamped notes kept with each Build."),
        Item(title: "External Displays", detail: "Play on an AirPlay or wired display, with the phone as the controller."),
        Item(title: "Developer Mode", detail: "Memory search and editing, watches and other tools for making and testing games."),
    ]
}

/// Named so a locked option can open the Plus screen on its own feature.
extension PlusRoadmap.Item {
    static let customGameplay = Self(title: "Custom Gameplay", detail: "Change the display filter, frame blending, color correction and button bounce one by one. The Gameplay presets and Screen Colors palettes are free.")
    static let appIcons = Self(title: "App Icons", detail: "The home-screen icon in Berry, Grape, Teal, Kiwi or Dandelion.")
    static let autoStateHistory = Self(title: "Auto State History", detail: "Keep 3, 5 or 10 Auto States for each save. Without Plus, the latest is kept.")
    static let timedStates = Self(title: "Timed States", detail: "An Auto State every 1, 2, 5 or 10 minutes of play. Pausing restarts the interval.")
    static let rewind = Self(title: "Rewind", detail: "Hold to go back through the last few seconds of play, or up to 5 minutes.")
    static let slowMotion = Self(title: "Slow Motion", detail: "Play at a quarter, half or three quarters of full speed.")
    static let model = Self(title: "Model", detail: "Run Game Boy and Game Boy Color games on a Game Boy, Game Boy Pocket, Super Game Boy, Game Boy Color, Game Boy Advance or Game Boy Player, with Super Game Boy colors.")
    static let printBackgrounds = Self(title: "Print Backgrounds", detail: "Wood, Printer, Game Artwork and Custom backgrounds for Game Boy Printer prints. Transparent, Light and Dark are free.")
    static let printHistory = Self(title: "Print History", detail: "Keep 25, 50 or 100 prints and screenshots for each Game. Without Plus, the latest 10 are kept.")
    static let borders = Self(title: "Super Game Boy Borders", detail: "The border a Super Game Boy game draws around the picture.")
    static let layoutEditor = Self(title: "Layout Editor", detail: "Move the buttons and the game screen, and resize the screen.")
    static let saveMigration = Self(title: "GB Studio Save Migration", detail: "Carry a GB Studio game’s progress into a new version of it. Your original save is never changed.")
}
