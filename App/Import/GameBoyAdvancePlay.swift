import Foundation

/// The hidden switch for playing Game Boy Advance games in Quick Play. Holding the About heading in
/// Settings shows it. It stays out of the library's settings, so backups don't carry it.
enum GameBoyAdvancePlay {
    static let storageKey = "playsGameBoyAdvanceGames"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: storageKey) }
}
