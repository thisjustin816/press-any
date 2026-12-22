import EmulatorDomain
import Foundation

/// The palettes the player made, stored as one App setting.
public struct CustomPalettes: Sendable {
    public let store: any SettingsStore

    public init(store: any SettingsStore) {
        self.store = store
    }

    /// In the order they were made. Unreadable means none.
    public var all: [CustomPalette] { (try? stored()) ?? [] }

    /// Adds `palette`, or replaces the one with its ID, under a trimmed name. An empty name becomes
    /// "Custom Palette", and a name another palette has gets the next free number after it.
    public func save(_ palette: CustomPalette) throws {
        var palettes = try stored()
        var palette = palette
        let others = Set(palettes.filter { $0.id != palette.id }.map(\.name))
        palette.name = Self.name(palette.name, notIn: others)
        if let index = palettes.firstIndex(where: { $0.id == palette.id }) {
            palettes[index] = palette
        } else {
            palettes.append(palette)
        }
        try set(palettes)
    }

    /// Screen Colors set to the palette inherit again, wherever they were set.
    public func delete(id: UUID) throws {
        try set(try stored().filter { $0.id != id })
    }

    /// Both stored lists as one, or nil when either is unreadable. A palette in both keeps `existing`'s.
    public static func combined(_ incoming: String, into existing: String) -> String? {
        let decoder = JSONDecoder()
        guard let incoming = try? decoder.decode([CustomPalette].self, from: Data(incoming.utf8)),
              let existing = try? decoder.decode([CustomPalette].self, from: Data(existing.utf8)) else { return nil }
        let known = Set(existing.map(\.id))
        let palettes = existing + incoming.filter { !known.contains($0.id) }
        return (try? JSONEncoder().encode(palettes)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private func stored() throws -> [CustomPalette] {
        guard let json = try store.valueJSON(key: SettingKey.customPalettes.rawValue, scope: .app) else { return [] }
        return try JSONDecoder().decode([CustomPalette].self, from: Data(json.utf8))
    }

    private func set(_ palettes: [CustomPalette]) throws {
        if palettes.isEmpty {
            try store.removeValue(key: SettingKey.customPalettes.rawValue, scope: .app)
        } else {
            try store.set(palettes, key: SettingKey.customPalettes.rawValue, scope: .app)
        }
    }

    private static func name(_ proposed: String, notIn names: Set<String>) -> String {
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CustomPalette.maximumNameLength)
        let base = trimmed.isEmpty ? "Custom Palette" : String(trimmed)
        guard names.contains(base) else { return base }
        var number = 2
        while names.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }
}
