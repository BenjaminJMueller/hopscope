import Foundation

/// SDP Data Element (Core Specification, Vol 3, Part B, 3), Big Endian.
public indirect enum DataElement: Equatable, Sendable {
    case null
    case unsigned(UInt64, size: Int)
    case signed(Int64, size: Int)
    /// 128-Bit-Zahlen
    case wide([UInt8])
    case uuid(BluetoothUUID)
    case text([UInt8])
    case bool(Bool)
    case sequence([DataElement])
    case alternative([DataElement])
    case url(String)

    private static let maximumDepth = 16

    /// Liest ein Element vom Anfang. nil bei ungültigem oder abgeschnittenem Inhalt.
    public static func parse(_ bytes: [UInt8]) -> DataElement? {
        parsePrefix(bytes)?.element
    }

    /// Wie `parse`, nennt zusätzlich die Zahl der verbrauchten Bytes.
    public static func parsePrefix(_ bytes: [UInt8]) -> (element: DataElement, length: Int)? {
        var reader = ByteReader(bytes)
        guard let element = parse(&reader, depth: 0) else { return nil }
        return (element, reader.offset)
    }

    private static func parse(_ reader: inout ByteReader, depth: Int) -> DataElement? {
        guard depth < maximumDepth, let header = reader.u8() else { return nil }
        let type = header >> 3
        let sizeIndex = header & 7
        if type == 0 { return sizeIndex == 0 ? .null : nil }

        let size: Int
        switch sizeIndex {
        case 0, 1, 2, 3, 4:
            size = 1 << Int(sizeIndex)
        case 5:
            guard let value = reader.u8() else { return nil }
            size = Int(value)
        case 6:
            guard let value = reader.u16be() else { return nil }
            size = Int(value)
        default:
            guard let value = reader.u32be() else { return nil }
            size = Int(value)
        }
        guard let data = reader.take(size) else { return nil }

        switch type {
        case 1: return number(data, isSigned: false)
        case 2: return number(data, isSigned: true)
        case 3: return BluetoothUUID(bigEndian: data).map { DataElement.uuid($0) }
        case 4: return sizeIndex >= 5 ? .text(data) : nil
        case 5: return size == 1 ? .bool(data[0] != 0) : nil
        case 6: return list(data, depth: depth).map { DataElement.sequence($0) }
        case 7: return list(data, depth: depth).map { DataElement.alternative($0) }
        case 8: return sizeIndex >= 5 ? .url(FieldText.string(data)) : nil
        default: return nil
        }
    }

    private static func list(_ data: [UInt8], depth: Int) -> [DataElement]? {
        var reader = ByteReader(data)
        var elements: [DataElement] = []
        while reader.remaining > 0 {
            guard let element = parse(&reader, depth: depth + 1) else { return nil }
            elements.append(element)
        }
        return elements
    }

    private static func number(_ data: [UInt8], isSigned: Bool) -> DataElement? {
        if data.count == 16 { return .wide(data) }
        guard data.count <= 8 else { return nil }
        var value: UInt64 = 0
        for byte in data { value = (value << 8) | UInt64(byte) }
        guard isSigned else { return .unsigned(value, size: data.count) }
        // Vorzeichen durch Verschieben an das obere Ende übernehmen
        let shift = 64 - data.count * 8
        let extended = Int64(bitPattern: value << UInt64(shift)) >> Int64(shift)
        return .signed(extended, size: data.count)
    }

    public var elements: [DataElement]? {
        switch self {
        case .sequence(let list), .alternative(let list): return list
        default: return nil
        }
    }

    /// Einzeiler; Listen in geschweiften Klammern
    public var summary: String {
        switch self {
        case .null: return "Null"
        case .unsigned(let value, let size): return FieldText.hex(value, bytes: size)
        case .signed(let value, _): return String(value)
        case .wide(let bytes): return "0x" + FieldText.raw(bytes, separator: "")
        case .uuid(let uuid): return uuid.description
        case .text(let bytes): return "\"" + FieldText.string(bytes) + "\""
        case .bool(let value): return value ? "true" : "false"
        case .url(let text): return text
        case .sequence(let list), .alternative(let list):
            return "{ " + list.map { $0.summary }.joined(separator: ", ") + " }"
        }
    }

    public func field(_ name: String) -> DecodedField {
        guard let list = elements else { return DecodedField(name: name, value: summary) }
        var isFlat = true
        for element in list where element.elements != nil { isFlat = false }
        if isFlat { return DecodedField(name: name, value: summary) }
        var children: [DecodedField] = []
        for (index, element) in list.enumerated() { children.append(element.field("[\(index)]")) }
        return DecodedField(name: name, value: FieldText.plural(list.count, "element"), children: children)
    }

    /// Attributliste eines Dienstes: abwechselnd Attribute ID und Wert
    public func attributeFields() -> [DecodedField]? {
        guard let list = elements, list.count % 2 == 0 else { return nil }
        var fields: [DecodedField] = []
        for index in stride(from: 0, to: list.count, by: 2) {
            guard case .unsigned(let id, let size) = list[index], size == 2 else { return nil }
            let short = UInt16(truncatingIfNeeded: id)
            let name = FieldText.named(short, AssignedNumbers.sdpAttribute(short))
            fields.append(list[index + 1].field(name))
        }
        return fields
    }
}
