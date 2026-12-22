import Foundation

/// Cartridges that read how fast the console is turned like a steering wheel, such as WarioWare:
/// Twisted!.
public protocol TurnCapability: AnyObject {
    /// Whether the loaded cartridge has a turn sensor.
    var hasTurnSensor: Bool { get }
    /// How fast the screen turns clockwise, as the player sees it. Call between frames, on the same
    /// serialized worker as other core operations.
    func setTurnRate(_ radiansPerSecond: Double)
}
