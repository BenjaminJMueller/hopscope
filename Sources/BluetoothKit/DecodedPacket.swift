import Foundation

public struct DecodedField: Equatable, Sendable {
    public var name: String
    public var value: String
    public var children: [DecodedField]

    public init(name: String, value: String = "", children: [DecodedField] = []) {
        self.name = name
        self.value = value
        self.children = children
    }
}

public struct DecodedPacket: Equatable, Sendable {
    /// „HCI“, „L2CAP“, „ATT“, „SMP“, „SDP“, „RFCOMM“, „AVDTP“, „AVCTP“, „AVRCP“, „HID“, „BNEP“, „SCO“, „ISO“, „LMP“, „Log“
    public var proto: String
    /// Eine Zeile wie in PacketLogger
    public var title: String
    public var handle: UInt16?
    public var address: DeviceAddress?
    public var fields: [DecodedField]
    public var isError: Bool
    /// Nur bei AVDTP-Medienpaketen: Audiodaten ohne RTP-Kopf in Bytes, für Bitraten
    public var mediaPayloadSize: Int?

    public init(proto: String, title: String, handle: UInt16? = nil, address: DeviceAddress? = nil,
                fields: [DecodedField] = [], isError: Bool = false, mediaPayloadSize: Int? = nil) {
        self.proto = proto
        self.title = title
        self.handle = handle
        self.address = address
        self.fields = fields
        self.isError = isError
        self.mediaPayloadSize = mediaPayloadSize
    }
}

/// UUID mit 16, 32 oder 128 Bit in Anzeigereihenfolge (höchstes Byte zuerst).
public struct BluetoothUUID: Hashable, Sendable, CustomStringConvertible {
    public let bytes: [UInt8]

    private static let baseTail: [UInt8] = [
        0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB,
    ]

    /// Lange Formen auf der Bluetooth Base UUID werden auf 16 oder 32 Bit gekürzt.
    public init?(bigEndian input: [UInt8]) {
        guard input.count == 2 || input.count == 4 || input.count == 16 else { return nil }
        var value = input
        if value.count == 16 && Array(value[4...]) == BluetoothUUID.baseTail { value = Array(value[0 ..< 4]) }
        if value.count == 4 && value[0] == 0 && value[1] == 0 { value = Array(value[2...]) }
        bytes = value
    }

    public init?(littleEndian input: [UInt8]) {
        self.init(bigEndian: Array(input.reversed()))
    }

    public init(_ short: UInt16) {
        bytes = [UInt8(short >> 8), UInt8(short & 0xFF)]
    }

    public var short: UInt16? {
        guard bytes.count == 2 else { return nil }
        return UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    }

    public var name: String? {
        if let short = short { return AssignedNumbers.uuid16(short) }
        return BluetoothUUID.knownNames[plain]
    }

    private var plain: String {
        guard bytes.count == 16 else { return "0x" + FieldText.raw(bytes, separator: "") }
        let parts: [[UInt8]] = [
            Array(bytes[0 ..< 4]), Array(bytes[4 ..< 6]), Array(bytes[6 ..< 8]),
            Array(bytes[8 ..< 10]), Array(bytes[10 ..< 16]),
        ]
        return parts.map { FieldText.raw($0, separator: "") }.joined(separator: "-")
    }

    /// „Battery (0x180F)“ oder die ausgeschriebene UUID
    public var description: String {
        guard let name = name else { return plain }
        return name + " (" + plain + ")"
    }

    // Von Apple dokumentierte Dienste
    private static let knownNames: [String: String] = [
        "7905F431-B5CE-4E99-A40F-4B1E122D00D0": "Apple Notification Center Service",
        "89D3502B-0F36-433A-8EF4-C502AD55F8DC": "Apple Media Service",
    ]
}

/// Schreibweisen für Feldwerte.
enum FieldText {
    static func dec8(_ value: UInt8) -> String { String(value) }
    static func dec16(_ value: UInt16) -> String { String(value) }
    static func dec32(_ value: UInt32) -> String { String(value) }
    static func hex8(_ value: UInt8) -> String { hex(UInt64(value), bytes: 1) }
    static func hex16(_ value: UInt16) -> String { hex(UInt64(value), bytes: 2) }
    static func hex32(_ value: UInt32) -> String { hex(UInt64(value), bytes: 4) }

    static func hex(_ value: UInt64, bytes: Int) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        let missing = max(0, bytes * 2 - digits.count)
        return "0x" + String(repeating: "0", count: missing) + digits
    }

    /// Wie `Hex.string`, aber ohne Formatstring: Aufzeichnungen enthalten viele Megabyte Mediendaten.
    static func raw(_ bytes: [UInt8], separator: String = " ") -> String {
        let digits: [UInt8] = Array("0123456789ABCDEF".utf8)
        let gap: [UInt8] = Array(separator.utf8)
        var text: [UInt8] = []
        text.reserveCapacity(bytes.count * (2 + gap.count))
        for (index, byte) in bytes.enumerated() {
            if index > 0 { text.append(contentsOf: gap) }
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: text, as: UTF8.self)
    }

    /// „Name (0x01)“, bei unbekannten Werten „Reserved (0x09)“
    static func pick(_ value: UInt8, _ names: [String]) -> String {
        let index = Int(value)
        let name = index < names.count ? names[index] : "Reserved"
        return name + " (" + hex8(value) + ")"
    }

    static func named(_ value: UInt16, _ name: String?) -> String {
        (name ?? "Unknown") + " (" + hex16(value) + ")"
    }

    static func company(_ id: UInt16) -> String { named(id, AssignedNumbers.company(id)) }
    static func error(_ code: UInt8) -> String { AssignedNumbers.hciError(code) + " (" + hex8(code) + ")" }

    /// Zeit aus einem Zähler in Einheiten von `unit` Mikrosekunden
    static func duration(_ count: UInt64, unit: Int) -> String {
        let micros = Double(count) * Double(unit)
        if micros < 1_000 { return "\(count) (\(Int(micros)) us)" }
        if micros < 10_000_000 { return "\(count) (" + trimmed(micros / 1_000) + " ms)" }
        return "\(count) (" + trimmed(micros / 1_000_000) + " s)"
    }

    static func trimmed(_ value: Double) -> String {
        var text = String(format: "%.3f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// Text bis zum ersten Nullbyte
    static func string(_ bytes: [UInt8]) -> String {
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        return printable(String(decoding: bytes[0 ..< end], as: UTF8.self))
    }

    static func printable(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                result += " "
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static func isPrintable(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return false }
        for byte in bytes {
            let isText = byte >= 0x20 && byte < 0x7F
            let isBreak = byte == 0x0D || byte == 0x0A || byte == 0x09
            if !isText && !isBreak { return false }
        }
        return true
    }

    /// Rohbytes, gekürzt für die einzeilige Darstellung
    static func hexPreview(_ bytes: [UInt8], limit: Int = 24) -> String {
        if bytes.count <= limit { return FieldText.raw(bytes) }
        return FieldText.raw(Array(bytes[0 ..< limit])) + " ... (\(bytes.count) bytes)"
    }

    static func plural(_ count: Int, _ word: String) -> String {
        count == 1 ? "1 " + word : "\(count) " + word + "s"
    }
}

/// Liest Werte und legt dabei gleich die Anzeigefelder an. Nach dem ersten fehlenden Byte
/// liefern alle weiteren Aufrufe nil, damit verschobene Werte gar nicht erst erscheinen.
struct FieldReader {
    private var reader: ByteReader
    private(set) var fields: [DecodedField] = []
    private(set) var isTruncated: Bool = false

    init(_ bytes: [UInt8]) { reader = ByteReader(bytes) }

    var remaining: Int { isTruncated ? 0 : reader.remaining }
    var rest: [UInt8] { isTruncated ? [] : reader.rest }

    mutating func add(_ name: String, _ value: String = "", _ children: [DecodedField] = []) {
        fields.append(DecodedField(name: name, value: value, children: children))
    }

    @discardableResult
    mutating func u8(_ name: String, _ text: (UInt8) -> String = FieldText.dec8) -> UInt8? {
        guard let value = rawU8() else { return nil }
        add(name, text(value))
        return value
    }

    @discardableResult
    mutating func u16(_ name: String, _ text: (UInt16) -> String = FieldText.dec16) -> UInt16? {
        guard let value = rawU16() else { return nil }
        add(name, text(value))
        return value
    }

    @discardableResult
    mutating func u16be(_ name: String, _ text: (UInt16) -> String = FieldText.dec16) -> UInt16? {
        guard let value = rawU16be() else { return nil }
        add(name, text(value))
        return value
    }

    @discardableResult
    mutating func u32(_ name: String, _ text: (UInt32) -> String = FieldText.dec32) -> UInt32? {
        guard !isTruncated, let value = reader.u32le() else { isTruncated = true; return nil }
        add(name, text(value))
        return value
    }

    @discardableResult
    mutating func u32be(_ name: String, _ text: (UInt32) -> String = FieldText.dec32) -> UInt32? {
        guard !isTruncated, let value = reader.u32be() else { isTruncated = true; return nil }
        add(name, text(value))
        return value
    }

    @discardableResult
    mutating func bytes(_ name: String, _ count: Int) -> [UInt8]? {
        guard let value = rawBytes(count) else { return nil }
        add(name, FieldText.raw(value))
        return value
    }

    @discardableResult
    mutating func uuid(_ name: String, _ count: Int) -> BluetoothUUID? {
        guard let value = rawBytes(count), let uuid = BluetoothUUID(littleEndian: value) else { return nil }
        add(name, uuid.description)
        return uuid
    }

    @discardableResult
    mutating func address(_ name: String) -> DeviceAddress? {
        guard let value = rawBytes(6), let address = DeviceAddress(littleEndian: value) else { return nil }
        add(name, address.description)
        return address
    }

    /// Alles bis zum Ende; ohne Bytes entsteht kein Feld.
    @discardableResult
    mutating func remainder(_ name: String) -> [UInt8] {
        let value = rawRemainder()
        if !value.isEmpty { add(name, FieldText.raw(value)) }
        return value
    }

    // Ohne Anzeigefeld

    mutating func rawU8() -> UInt8? {
        guard !isTruncated, let value = reader.u8() else { isTruncated = true; return nil }
        return value
    }

    mutating func rawU16() -> UInt16? {
        guard !isTruncated, let value = reader.u16le() else { isTruncated = true; return nil }
        return value
    }

    mutating func rawU16be() -> UInt16? {
        guard !isTruncated, let value = reader.u16be() else { isTruncated = true; return nil }
        return value
    }

    mutating func rawBytes(_ count: Int) -> [UInt8]? {
        guard !isTruncated, let value = reader.take(count) else { isTruncated = true; return nil }
        return value
    }

    mutating func rawRemainder() -> [UInt8] {
        guard !isTruncated else { return [] }
        return reader.take(reader.remaining) ?? []
    }

    /// Fasst die Felder ab `start` unter einem gemeinsamen Eintrag zusammen.
    mutating func group(from start: Int, name: String, value: String = "") {
        guard start >= 0, start <= fields.count else { return }
        let children: [DecodedField] = Array(fields[start...])
        fields.removeSubrange(start...)
        add(name, value, children)
    }

    /// Schließt ab: unverbrauchte Bytes und abgeschnittene Pakete bleiben sichtbar.
    mutating func finish() -> [DecodedField] {
        remainder("Additional Data")
        if isTruncated { add("Malformed", "Packet is truncated") }
        return fields
    }
}
