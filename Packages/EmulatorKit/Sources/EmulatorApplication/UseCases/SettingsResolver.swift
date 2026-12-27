import EmulatorDomain
import Foundation

public struct ResolvedSetting: Equatable, Sendable {
    public let key: String
    public let valueJSON: String
    public let source: SettingsScope
    /// The gameplay preset chosen at `source` that gives the value, when the scope stores no value
    /// of its own for the key.
    public let preset: GameplayPreset?

    public init(key: String, valueJSON: String, source: SettingsScope, preset: GameplayPreset? = nil) {
        self.key = key
        self.valueJSON = valueJSON
        self.source = source
        self.preset = preset
    }

    public func decode<T: Decodable>(
        _ type: T.Type,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> T {
        try decoder.decode(type, from: Data(valueJSON.utf8))
    }
}

public struct SettingsResolver: Sendable {
    public let store: any SettingsStore

    public init(store: any SettingsStore) {
        self.store = store
    }

    public func resolve(
        key: String,
        system: GameSystem,
        gameID: UUID? = nil,
        buildID: UUID? = nil
    ) throws -> ResolvedSetting? {
        let scopes = Self.scopes(key: key, system: system, gameID: gameID, buildID: buildID)
        for scope in scopes {
            if let value = try value(key: key, scope: scope) {
                return ResolvedSetting(key: key, valueJSON: value, source: scope)
            }
        }
        return nil
    }

    public func decode<T: Decodable>(
        _ type: T.Type,
        key: String,
        system: GameSystem,
        gameID: UUID? = nil,
        buildID: UUID? = nil,
        decoder: JSONDecoder = JSONDecoder()
    ) throws -> T? {
        guard let resolved = try resolve(
            key: key,
            system: system,
            gameID: gameID,
            buildID: buildID
        ) else {
            return nil
        }
        return try resolved.decode(type, decoder: decoder)
    }

    /// What an editor for `scope` shows: the override stored at that scope, and the value it
    /// inherits from the scopes below it, which is what Reset to Inherited would leave in effect.
    /// `scope` must be one of the scopes `system`, `gameID` and `buildID` describe.
    public func edit(
        key: String,
        at scope: SettingsScope,
        system: GameSystem,
        gameID: UUID? = nil,
        buildID: UUID? = nil
    ) throws -> ScopedSetting {
        let scopes = Self.scopes(key: key, system: system, gameID: gameID, buildID: buildID)
        guard let index = scopes.firstIndex(of: scope) else {
            throw SettingsResolverError.scopeOutsideContext(scope)
        }
        var inherited: ResolvedSetting?
        for parent in scopes[(index + 1)...] {
            if let value = try value(key: key, scope: parent) {
                inherited = ResolvedSetting(key: key, valueJSON: value, source: parent)
                break
            }
        }
        return ScopedSetting(
            key: key,
            scope: scope,
            overrideJSON: try value(key: key, scope: scope),
            inherited: inherited
        )
    }

    public func appValue<T: Decodable>(_ type: T.Type, key: SettingKey) throws -> T? {
        guard let json = try store.valueJSON(key: key.rawValue, scope: .app) else { return nil }
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// The settings a system, Game or Build can set for itself, the ones players change most first.
    /// The settings the gameplay presets control count as the preset.
    public static func ownKeys(for system: GameSystem) -> [SettingKey] {
        let keys: [SettingKey] = [
            .gameplayPreset, .dmgPalette, .controllerLayout, .fastForwardSpeed, .hardwareModel, .orientation,
            .screenScaling, .superGameBoyBorders, .fastForwardAudio, .slowMotionAudio, .rewindLength,
            .timedStates, .autoResumePolicy, .skipBootAnimation, .gameBoyCamera,
        ]
        guard system == .gameBoyAdvance else { return keys }
        let gameBoyOnly: Set<SettingKey> = [
            .dmgPalette, .hardwareModel, .superGameBoyBorders, .skipBootAnimation, .gameBoyCamera,
        ]
        return keys.filter { !gameBoyOnly.contains($0) }
    }

    /// Which of `ownKeys(for:)` `scope` sets for itself, in the same order.
    public func keysSet(at scope: SettingsScope, system: GameSystem) -> [SettingKey] {
        Self.ownKeys(for: system).filter { key in
            key == .gameplayPreset
                ? GameplayPresetSettings(store: store).setsItsOwn(at: scope)
                : (try? value(key: key.rawValue, scope: scope)) != nil
        }
    }

    /// What `scope` stores for `key`. Screen Colors set to a custom palette that has since been
    /// deleted count as unset, so the scope inherits again.
    private func value(key: String, scope: SettingsScope) throws -> String? {
        guard let json = try store.valueJSON(key: key, scope: scope) else { return nil }
        if key == SettingKey.dmgPalette.rawValue,
           case .custom(let id)? = try? JSONDecoder().decode(ScreenPaletteChoice.self, from: Data(json.utf8)),
           !CustomPalettes(store: store).all.contains(where: { $0.id == id }) {
            return nil
        }
        return json
    }

    /// The scopes `key` is read from, most specific first.
    private static func scopes(key: String, system: GameSystem, gameID: UUID?, buildID: UUID?) -> [SettingsScope] {
        let settingKey = SettingKey(rawValue: key)
        if settingKey?.isAppOnly == true { return [.app] }
        if settingKey?.isBuildOnly == true { return buildID.map { [.build($0)] } ?? [] }
        return precedence(system: system, gameID: gameID, buildID: buildID)
    }

    public static func precedence(
        system: GameSystem,
        gameID: UUID?,
        buildID: UUID?
    ) -> [SettingsScope] {
        var scopes: [SettingsScope] = []
        if let buildID { scopes.append(.build(buildID)) }
        if let gameID { scopes.append(.game(gameID)) }
        scopes.append(.system(system))
        scopes.append(.app)
        return scopes
    }
}

public enum SettingsResolverError: Error, Equatable {
    case scopeOutsideContext(SettingsScope)
}

public struct ScopedSetting: Equatable, Sendable {
    public let key: String
    public let scope: SettingsScope
    /// The value stored at `scope`, or nil when the scope inherits.
    public let overrideJSON: String?
    /// The nearest value below `scope`, or nil when only the built-in default applies.
    public let inherited: ResolvedSetting?

    public init(key: String, scope: SettingsScope, overrideJSON: String?, inherited: ResolvedSetting?) {
        self.key = key
        self.scope = scope
        self.overrideJSON = overrideJSON
        self.inherited = inherited
    }
}
