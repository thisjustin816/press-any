import Foundation

/// How strong the sun is, for a cartridge that senses it.
public struct Sunlight: Equatable, Sendable, CaseIterable {
    public static let allCases = (0...10).map { Sunlight(level: $0) }
    /// Enough sun to play every game that needs some, with room to go either way.
    public static let defaultValue = Sunlight(level: 5)

    /// 0 for darkness, 10 for full sun.
    public let level: Int

    public init(level: Int) {
        self.level = min(max(level, 0), 10)
    }

    public var displayName: String {
        switch level {
        case 0: "Dark"
        case 10: "Full Sun"
        default: "\(level * 10)%"
        }
    }
}

/// Cartridges that sense sunlight, such as Boktai: The Sun Is in Your Hand.
public protocol LightSensorCapability: AnyObject {
    /// Whether the loaded cartridge has a light sensor.
    var hasLightSensor: Bool { get }
    /// Holds until the next call. It's dark until the first. Call between frames, on the same
    /// serialized worker as other core operations.
    func setSunlight(_ sunlight: Sunlight)
}
