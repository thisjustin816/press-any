import EmulationCore
import Foundation

/// The bytes a packet travels as. Both devices need the same version, which `RemoteCablePacket.version`
/// numbers.
extension RemoteCablePacket {
    public static let version = 1
    /// More than a device can hold back before it has to wait, with either system's fastest clock.
    private static let mostWords = 1 << 16

    public var encoded: Data {
        var writer = Writer()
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
        return writer.data
    }

    public init(decoding data: Data) throws {
        var reader = Reader(bytes: data)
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
        guard reader.isAtEnd else { throw RemoteCableError.unreadablePacket }
    }

    /// Seven bits to a byte, the lowest first, with the top bit set on all but the last.
    private struct Writer {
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

    private struct Reader {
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
}
