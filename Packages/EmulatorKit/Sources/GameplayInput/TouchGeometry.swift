import Foundation

public struct TouchPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct TouchRect: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var center: TouchPoint {
        TouchPoint(x: x + width / 2, y: y + height / 2)
    }

    func grown(by margin: Double) -> TouchRect {
        TouchRect(x: x - margin, y: y - margin, width: width + 2 * margin, height: height + 2 * margin)
    }

    var maxX: Double { x + width }
    var maxY: Double { y + height }

    func moved(by offset: TouchPoint) -> TouchRect {
        TouchRect(x: x + offset.x, y: y + offset.y, width: width, height: height)
    }

    func union(_ other: TouchRect) -> TouchRect {
        let left = min(x, other.x), top = min(y, other.y)
        return TouchRect(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }

    /// Whether the two share any area. Rects that only touch along an edge don't.
    func overlaps(_ other: TouchRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }

    public func contains(_ point: TouchPoint) -> Bool {
        point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height
    }
}
