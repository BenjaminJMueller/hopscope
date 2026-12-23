import Foundation

/// Liest Zahlen aus einem Bytefeld, ohne über das Ende hinauszulaufen.
/// Bluetooth überträgt fast alles in Little Endian, SDP und AVDTP in Big Endian.
public struct ByteReader {
    public let bytes: [UInt8]
    public private(set) var offset: Int

    public init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.offset = min(max(0, offset), bytes.count)
    }

    public var remaining: Int { bytes.count - offset }
    public var rest: [UInt8] { Array(bytes[offset...]) }

    public mutating func u8() -> UInt8? {
        guard remaining >= 1 else { return nil }
        defer { offset += 1 }
        return bytes[offset]
    }

    public mutating func i8() -> Int8? { u8().map { Int8(bitPattern: $0) } }

    public mutating func u16le() -> UInt16? { integer(2, bigEndian: false).map { UInt16($0) } }
    public mutating func u16be() -> UInt16? { integer(2, bigEndian: true).map { UInt16($0) } }
    public mutating func u24le() -> UInt32? { integer(3, bigEndian: false).map { UInt32($0) } }
    public mutating func u32le() -> UInt32? { integer(4, bigEndian: false).map { UInt32($0) } }
    public mutating func u32be() -> UInt32? { integer(4, bigEndian: true).map { UInt32($0) } }
    public mutating func u64le() -> UInt64? { integer(8, bigEndian: false) }
    public mutating func u64be() -> UInt64? { integer(8, bigEndian: true) }

    public mutating func take(_ count: Int) -> [UInt8]? {
        guard count >= 0, remaining >= count else { return nil }
        defer { offset += count }
        return Array(bytes[offset ..< offset + count])
    }

    private mutating func integer(_ size: Int, bigEndian: Bool) -> UInt64? {
        guard let part = take(size) else { return nil }
        let ordered = bigEndian ? part : part.reversed()
        return ordered.reduce(0) { $0 << 8 | UInt64($1) }
    }
}

public enum Hex {
    /// „0A 1B 2C“
    public static func string(_ bytes: [UInt8], separator: String = " ") -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: separator)
    }

    /// Nimmt „0a1b“, „0A 1B“, „0x0A,0x1B“ und „0A:1B“ an. nil bei ungültigen Zeichen.
    public static func bytes(_ text: String) -> [UInt8]? {
        let cleaned = text.replacingOccurrences(of: "0x", with: "", options: .caseInsensitive)
            .filter { !$0.isWhitespace && $0 != ":" && $0 != "," && $0 != "-" }
        guard cleaned.count % 2 == 0 else { return nil }
        var result: [UInt8] = []
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard cleaned[index ..< next].allSatisfy(\.isHexDigit),
                  let value = UInt8(cleaned[index ..< next], radix: 16) else { return nil }
            result.append(value)
            index = next
        }
        return result
    }

    /// Zeilen wie in PacketLogger: Adresse, 16 Bytes, ASCII.
    public static func dump(_ bytes: [UInt8]) -> String {
        stride(from: 0, to: bytes.count, by: 16).map { start in
            let row = Array(bytes[start ..< min(start + 16, bytes.count)])
            let hex = string(row).padding(toLength: 47, withPad: " ", startingAt: 0)
            let ascii = String(row.map { (0x20 ... 0x7E).contains($0) ? Character(UnicodeScalar($0)) : "." })
            return String(format: "%04X  ", start) + hex + "  " + ascii
        }.joined(separator: "\n")
    }
}
