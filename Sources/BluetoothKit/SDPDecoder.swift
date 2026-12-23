import Foundation

/// Service Discovery Protocol auf L2CAP PSM 1.
enum SDPDecoder {
    // Über mehrere Antworten verteilte Listen werden bis zu dieser Größe gesammelt
    private static let maximumPartial = 262_144

    static func decode(_ bytes: [UInt8], link: ACLLink, sent: Bool) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let code = reader.rawU8(), let transaction = reader.rawU16be(), let length = reader.rawU16be() else {
            return DecodedPacket(proto: "SDP", title: "SDP - Malformed", fields: reader.finish(), isError: true)
        }
        let name = pduName(code)
        reader.add("PDU ID", name + " (" + FieldText.hex8(code) + ")")
        reader.add("Transaction ID", FieldText.hex16(transaction))
        reader.add("Parameter Length", String(length))
        var detail = ""

        switch code {
        case 0x01:
            if let error = reader.u16be("Error Code", { FieldText.named($0, errorName($0)) }) {
                detail = errorName(error)
            }
        case 0x02:
            detail = pattern(&reader)
            reader.u16be("Maximum Service Record Count")
            continuation(&reader)
        case 0x03:
            reader.u16be("Total Service Record Count")
            let count = reader.u16be("Current Service Record Count") ?? 0
            var handles: [String] = []
            for _ in 0 ..< Int(count) {
                guard reader.remaining > 0, let handle = reader.u32be("Service Record Handle", FieldText.hex32) else { break }
                handles.append(FieldText.hex32(handle))
            }
            detail = handles.isEmpty ? "No Records" : handles.joined(separator: ", ")
            continuation(&reader)
        case 0x04:
            if let handle = reader.u32be("Service Record Handle", FieldText.hex32) { detail = FieldText.hex32(handle) }
            reader.u16be("Maximum Attribute Byte Count")
            attributeIDs(&reader)
            continuation(&reader)
        case 0x06:
            detail = pattern(&reader)
            reader.u16be("Maximum Attribute Byte Count")
            attributeIDs(&reader)
            continuation(&reader)
        case 0x05, 0x07:
            detail = attributeLists(&reader, isSearch: code == 0x07, link: link, sent: sent)
        default:
            break
        }

        let title = detail.isEmpty ? "SDP " + name : "SDP " + name + " - " + detail
        let fields = reader.finish()
        return DecodedPacket(proto: "SDP", title: title, fields: fields, isError: code == 0x01 || reader.isTruncated)
    }

    private static func pduName(_ code: UInt8) -> String {
        switch code {
        case 0x01: return "Error Response"
        case 0x02: return "Service Search Request"
        case 0x03: return "Service Search Response"
        case 0x04: return "Service Attribute Request"
        case 0x05: return "Service Attribute Response"
        case 0x06: return "Service Search Attribute Request"
        case 0x07: return "Service Search Attribute Response"
        default: return "Unknown PDU"
        }
    }

    private static func errorName(_ code: UInt16) -> String {
        switch code {
        case 1: return "Invalid/Unsupported SDP Version"
        case 2: return "Invalid Service Record Handle"
        case 3: return "Invalid Request Syntax"
        case 4: return "Invalid PDU Size"
        case 5: return "Invalid Continuation State"
        case 6: return "Insufficient Resources to Satisfy Request"
        default: return "Reserved"
        }
    }

    private static func nextElement(_ reader: inout FieldReader) -> DataElement? {
        guard let parsed = DataElement.parsePrefix(reader.rest) else { return nil }
        _ = reader.rawBytes(parsed.length)
        return parsed.element
    }

    private static func pattern(_ reader: inout FieldReader) -> String {
        guard let element = nextElement(&reader) else { return "" }
        reader.add("Service Search Pattern", element.summary)
        let names: [String] = (element.elements ?? []).map { $0.summary }
        return names.joined(separator: ", ")
    }

    private static func attributeIDs(_ reader: inout FieldReader) {
        guard let element = nextElement(&reader) else { return }
        var names: [String] = []
        for item in element.elements ?? [] {
            guard case .unsigned(let value, let size) = item else { continue }
            if size == 2 {
                let id = UInt16(truncatingIfNeeded: value)
                names.append(FieldText.named(id, AssignedNumbers.sdpAttribute(id)))
            } else {
                let first = FieldText.hex(value >> 16, bytes: 2)
                let last = FieldText.hex(value & 0xFFFF, bytes: 2)
                names.append(first + " to " + last)
            }
        }
        reader.add("Attribute ID List", names.joined(separator: ", "))
    }

    @discardableResult
    private static func continuation(_ reader: inout FieldReader) -> Int {
        guard let length = reader.rawU8() else { return 0 }
        if length > 0 { reader.bytes("Continuation State", Int(length)) }
        return Int(length)
    }

    private static func attributeLists(_ reader: inout FieldReader, isSearch: Bool,
                                       link: ACLLink, sent: Bool) -> String {
        guard let count = reader.u16be("Attribute List Byte Count"),
              let part = reader.rawBytes(Int(count)) else { return "" }
        let isPartial = continuation(&reader) > 0
        let previous: [UInt8] = link.sdpPartial[sent] ?? []
        let whole = previous + part
        if isPartial {
            link.sdpPartial[sent] = whole.count <= maximumPartial ? whole : nil
            reader.add("Partial Data", FieldText.raw(part))
            return "Partial, \(part.count) bytes"
        }
        link.sdpPartial[sent] = nil
        guard let element = DataElement.parse(whole), let list = element.elements else {
            reader.add("Attribute Data", FieldText.raw(whole))
            return ""
        }
        if !previous.isEmpty { reader.add("Reassembled Length", "\(whole.count) bytes") }

        var services: [String] = []
        let records: [DataElement] = isSearch ? list : [element]
        for (index, record) in records.enumerated() {
            guard let fields = record.attributeFields() else {
                reader.add("Service Record \(index + 1)", record.summary)
                continue
            }
            let name = serviceName(record)
            services.append(name)
            reader.add("Service Record \(index + 1)", name, fields)
        }
        if services.isEmpty { return "No Records" }
        return services.joined(separator: ", ")
    }

    /// ServiceName (0x0100), sonst die erste Klasse aus der ServiceClassIDList (0x0001)
    private static func serviceName(_ record: DataElement) -> String {
        let list: [DataElement] = record.elements ?? []
        var serviceClass = ""
        var index = 0
        while index + 1 < list.count {
            if case .unsigned(let id, _) = list[index] {
                let value = list[index + 1]
                if id == 0x0100, case .text(let bytes) = value { return FieldText.string(bytes) }
                if id == 0x0001, let first = value.elements?.first { serviceClass = first.summary }
            }
            index += 2
        }
        return serviceClass.isEmpty ? FieldText.plural(list.count / 2, "attribute") : serviceClass
    }
}
