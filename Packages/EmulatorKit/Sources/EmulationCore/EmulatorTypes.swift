import Foundation

public struct EmulatorInputState: Equatable, Sendable {
    public var up: Bool
    public var down: Bool
    public var left: Bool
    public var right: Bool
    public var a: Bool
    public var b: Bool
    public var start: Bool
    public var select: Bool
    /// The Game Boy Advance's shoulder buttons. Earlier systems have none and ignore them.
    public var l: Bool
    public var r: Bool

    public init(
        up: Bool = false,
        down: Bool = false,
        left: Bool = false,
        right: Bool = false,
        a: Bool = false,
        b: Bool = false,
        start: Bool = false,
        select: Bool = false,
        l: Bool = false,
        r: Bool = false
    ) {
        self.up = up
        self.down = down
        self.left = left
        self.right = right
        self.a = a
        self.b = b
        self.start = start
        self.select = select
        self.l = l
        self.r = r
    }
}

public enum EmulationSpeed: Equatable, Sendable {
    case normal
    case multiplier(Double)
    case unlimited
}

public struct EmulatorVideoFrame: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let bgra8888: Data
    public let emulatedNanoseconds: UInt64
    /// The same picture inside its Super Game Boy border, while one shows: what goes on screen.
    /// States, recordings and artwork use the picture alone.
    public let bordered: BorderedPicture?

    public struct BorderedPicture: Equatable, Sendable {
        public let width: Int
        public let height: Int
        public let bgra8888: Data

        public init(width: Int, height: Int, bgra8888: Data) {
            self.width = width
            self.height = height
            self.bgra8888 = bgra8888
        }
    }

    public init(
        width: Int, height: Int, bgra8888: Data, emulatedNanoseconds: UInt64, bordered: BorderedPicture? = nil
    ) {
        self.width = width
        self.height = height
        self.bgra8888 = bgra8888
        self.emulatedNanoseconds = emulatedNanoseconds
        self.bordered = bordered
    }

    /// The picture that goes on screen, its border included, as a frame of its own.
    public var asShown: EmulatorVideoFrame {
        guard let bordered else { return self }
        return EmulatorVideoFrame(
            width: bordered.width, height: bordered.height, bgra8888: bordered.bgra8888,
            emulatedNanoseconds: emulatedNanoseconds
        )
    }

    /// The game's own picture, without the border's copy of it.
    public var withoutBorder: EmulatorVideoFrame {
        guard bordered != nil else { return self }
        return EmulatorVideoFrame(
            width: width, height: height, bgra8888: bgra8888, emulatedNanoseconds: emulatedNanoseconds
        )
    }
}

public struct StereoSample: Equatable, Sendable {
    public let left: Int16
    public let right: Int16

    public init(left: Int16, right: Int16) {
        self.left = left
        self.right = right
    }
}
