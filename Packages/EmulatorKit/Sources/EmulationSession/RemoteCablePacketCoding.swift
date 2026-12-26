import EmulationCore
import Foundation

/// The bytes a packet travels as. Both devices need the same version, which `RemotePacket.version`
/// numbers.
extension RemotePacket {
    public static let version = 1

    public var encoded: Data {
        var writer = PacketWriter()
        writer.write(UInt64(phase))
        let flags = [wantsInfrared, isHolding, isSettled]
        writer.write(flags.enumerated().reduce(0) { $0 | ($1.element ? 1 << UInt64($1.offset) : 0) })
        switch content {
        case .cable(let packet): packet.write(to: &writer)
        case .light(let packet): packet.write(to: &writer)
        }
        return writer.data
    }

    public init(decoding data: Data) throws {
        var reader = PacketReader(bytes: data)
        phase = try reader.readInt()
        let flags = try reader.read()
        guard flags < 8 else { throw RemoteCableError.unreadablePacket }
        (wantsInfrared, isHolding, isSettled) = (flags & 1 != 0, flags & 2 != 0, flags & 4 != 0)
        content = phase % 2 == 0
            ? .cable(try RemoteCablePacket(from: &reader)) : .light(try RemoteLightPacket(from: &reader))
        guard reader.isAtEnd else { throw RemoteCableError.unreadablePacket }
    }
}

extension RemoteCablePacket {
    /// More than a device can hold back before it has to wait, with either system's fastest clock.
    fileprivate static let mostWords = 1 << 16

    fileprivate func write(to writer: inout PacketWriter) {
        for number in [revision, heard, firstTransfer, firstAnswer, agreed.own, agreed.others, waits] {
            writer.write(UInt64(number))
        }
        writer.write(time)
        writer.write(agreedTime)
        writer.write(UInt64(UInt32(bitPattern: mode)))
        writer.write(UInt64(answers.count))
        for answer in answers { writer.write(UInt64(answer)) }
        writer.write(UInt64(transfers.count))
        // Times and counts mostly rise a little from one transfer to the next.
        var before = (time: UInt64(0), received: 0)
        for entry in transfers {
            writer.write(UInt64(entry.transfer.value))
            writer.write(UInt64(UInt32(bitPattern: entry.transfer.mode)))
            writer.write(difference: Int64(bitPattern: entry.transfer.time &- before.time))
            writer.write(difference: Int64(entry.received - before.received))
            before = (entry.transfer.time, entry.received)
        }
    }

    fileprivate init(from reader: inout PacketReader) throws {
        revision = try reader.readInt()
        heard = try reader.readInt()
        firstTransfer = try reader.readInt()
        firstAnswer = try reader.readInt()
        agreed = RemoteCable.Position(own: try reader.readInt(), others: try reader.readInt())
        waits = try reader.readInt()
        time = try reader.read()
        agreedTime = try reader.read()
        mode = Int32(bitPattern: try reader.readWord())
        answers = try (0..<reader.readCount(atMost: Self.mostWords)).map { _ in try reader.readWord() }
        var before = (time: UInt64(0), received: 0)
        transfers = try (0..<reader.readCount(atMost: Self.mostWords)).map { _ in
            let value = try reader.readWord()
            let mode = Int32(bitPattern: try reader.readWord())
            let time = before.time &+ UInt64(bitPattern: try reader.readDifference())
            let (received, overflows) = before.received.addingReportingOverflow(Int(try reader.readDifference()))
            guard !overflows else { throw RemoteCableError.unreadablePacket }
            before = (time, received)
            return Transfer(transfer: LinkTransfer(value: value, mode: mode, time: time), received: received)
        }
    }
}

extension RemoteLightPacket {
    fileprivate func write(to writer: inout PacketWriter) {
        for number in [revision, heard, first] { writer.write(UInt64(number)) }
        writer.write(time)
        writer.write(agreedTime)
        writer.write(difference: lead)
        writer.write(UInt64(changes.count))
        var before: UInt64 = 0
        for time in changes {
            writer.write(time &- before)
            before = time
        }
    }

    fileprivate init(from reader: inout PacketReader) throws {
        revision = try reader.readInt()
        heard = try reader.readInt()
        first = try reader.readInt()
        time = try reader.read()
        agreedTime = try reader.read()
        lead = try reader.readDifference()
        var before: UInt64 = 0
        changes = try (0..<reader.readCount(atMost: RemoteCablePacket.mostWords)).map { _ in
            before &+= try reader.read()
            return before
        }
    }
}

/// Seven bits to a byte, the lowest first, with the top bit set on all but the last.
private struct PacketWriter {
    var data = Data()

    mutating func write(_ number: UInt64) {
        var rest = number
        while rest >= 0x80 {
            data.append(UInt8(truncatingIfNeeded: rest) | 0x80)
            rest >>= 7
        }
        data.append(UInt8(rest))
    }

    mutating func write(difference: Int64) {
        write(UInt64(bitPattern: difference << 1 ^ difference >> 63))
    }
}

private struct PacketReader {
    var bytes: Data
    var isAtEnd: Bool { bytes.isEmpty }

    mutating func read() throws -> UInt64 {
        var number: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 7) {
            guard let byte = bytes.popFirst(), shift < 63 || byte <= 1 else { break }
            number |= UInt64(byte & 0x7f) << shift
            if byte < 0x80 { return number }
        }
        throw RemoteCableError.unreadablePacket
    }

    mutating func readDifference() throws -> Int64 {
        let number = try read()
        return Int64(bitPattern: number >> 1) ^ -Int64(bitPattern: number & 1)
    }

    /// A count, small enough to add to others.
    mutating func readInt() throws -> Int {
        let number = try read()
        guard number < 1 << 60 else { throw RemoteCableError.unreadablePacket }
        return Int(number)
    }

    mutating func readCount(atMost most: Int) throws -> Int {
        let count = try readInt()
        guard count <= most else { throw RemoteCableError.unreadablePacket }
        return count
    }

    mutating func readWord() throws -> UInt32 {
        guard let word = UInt32(exactly: try read()) else { throw RemoteCableError.unreadablePacket }
        return word
    }
}
