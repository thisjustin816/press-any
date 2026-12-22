import Foundation

/// Cartridges that read the console's tilt, such as MBC7 games like Kirby Tilt 'n' Tumble and
/// Yoshi Topsy-Turvy.
public protocol TiltCapability: AnyObject {
    /// Whether the loaded cartridge has a tilt sensor.
    var hasTiltSensor: Bool { get }
    /// Tilt in g, within about ±4, as an MBC7 cartridge's sensor reads it: `x` grows as the
    /// screen's left edge goes down, and `y` as its top edge does. Call between frames, on the same
    /// serialized worker as other core operations.
    func setTilt(x: Double, y: Double)
}
