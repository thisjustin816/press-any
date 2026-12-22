import Foundation

/// The step that kept a Save Profile's save before changing it. A profile keeps at most one copy of
/// each kind, used again by the next step of that kind, except that each Build that wrote a save
/// keeps its own copy before switching Builds. Raw values are stored.
public enum SafetyCopyKind: String, Codable, CaseIterable, Sendable {
    case beforeLoadingState = "before_loading_state"
    case beforeSwitchingBuilds = "before_switching_builds"
    case beforeImport = "before_import"
    case beforeQuickPlay = "before_quick_play"
    case beforePlaying = "before_playing"
    case beforeRestore = "before_restore"
    case beforePuttingBack = "before_putting_back"
    case beforeRewinding = "before_rewinding"

    /// What the copy's name adds to its source's name.
    public var nameSuffix: String {
        switch self {
        case .beforeLoadingState: " before loading state"
        case .beforeSwitchingBuilds: " before switching Builds"
        case .beforeImport: " before import"
        case .beforeQuickPlay: " before Quick Play"
        case .beforePlaying: " before playing"
        case .beforeRestore: " before restore"
        case .beforePuttingBack: " before putting back"
        case .beforeRewinding: " before rewinding"
        }
    }

    /// The copy's name when kept from `source`.
    public func copyName(of source: SaveProfile) -> String {
        source.displayName + nameSuffix
    }
}
