import Foundation

/// Attribute Protocol. Merkt sich gelesene Deklarationen, damit Handles ihren Namen bekommen.
enum ATTDecoder {
    private static let names: [UInt8: String] = [
        0x01: "Error Response", 0x02: "Exchange MTU Request", 0x03: "Exchange MTU Response",
        0x04: "Find Information Request", 0x05: "Find Information Response",
        0x06: "Find By Type Value Request", 0x07: "Find By Type Value Response",
        0x08: "Read By Type Request", 0x09: "Read By Type Response",
        0x0A: "Read Request", 0x0B: "Read Response",
        0x0C: "Read Blob Request", 0x0D: "Read Blob Response",
        0x0E: "Read Multiple Request", 0x0F: "Read Multiple Response",
        0x10: "Read By Group Type Request", 0x11: "Read By Group Type Response",
        0x12: "Write Request", 0x13: "Write Response",
        0x16: "Prepare Write Request", 0x17: "Prepare Write Response",
        0x18: "Execute Write Request", 0x19: "Execute Write Response",
        0x1B: "Handle Value Notification", 0x1D: "Handle Value Indication", 0x1E: "Handle Value Confirmation",
        0x20: "Read Multiple Variable Request", 0x21: "Read Multiple Variable Response",
        0x23: "Multiple Handle Value Notification",
        0x52: "Write Command", 0xD2: "Signed Write Command",
    ]

    private static let clientOpcodes: Set<UInt8> = [
        0x02, 0x04, 0x06, 0x08, 0x0A, 0x0C, 0x0E, 0x10, 0x12, 0x16, 0x18, 0x1E, 0x20, 0x52, 0xD2,
    ]

    static func decode(_ bytes: [UInt8], link: ACLLink, sent: Bool) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let opcode = reader.rawU8() else {
            return DecodedPacket(proto: "ATT", title: "ATT - Malformed", fields: reader.finish(), isError: true)
        }
        let name = names[opcode] ?? "Unknown Opcode " + FieldText.hex8(opcode)
        reader.add("Opcode", name + " (" + FieldText.hex8(opcode) + ")")
        // Anfragen kommen vom Client, alles andere vom Server
        let serverIsLocal = clientOpcodes.contains(opcode) ? !sent : sent
        let body = Body(opcode: opcode, link: link, serverIsLocal: serverIsLocal)
        let detail = body.decode(&reader)
        let title = detail.text.isEmpty ? "ATT " + name : "ATT " + name + " - " + detail.text
        let fields = reader.finish()
        return DecodedPacket(proto: "ATT", title: title, fields: fields, isError: detail.isError || reader.isTruncated)
    }

    private struct Body {
        typealias Detail = (text: String, isError: Bool)

        let opcode: UInt8
        let link: ACLLink
        let serverIsLocal: Bool

        func decode(_ reader: inout FieldReader) -> Detail {
            switch opcode {
            case 0x01: return error(&reader)
            case 0x02, 0x03:
                let mtu = reader.u16(opcode == 0x02 ? "Client Rx MTU" : "Server Rx MTU") ?? 0
                return ("MTU: \(mtu)", false)
            case 0x04: return range(&reader, hasType: false)
            case 0x05: return informationResponse(&reader)
            case 0x06: return findByTypeValue(&reader)
            case 0x07: return handleRanges(&reader)
            case 0x08, 0x10: return range(&reader, hasType: true)
            case 0x09: return typeResponse(&reader)
            case 0x11: return groupResponse(&reader)
            case 0x0A: return readRequest(&reader)
            case 0x0C:
                let detail = readRequest(&reader)
                let offset = reader.u16("Value Offset") ?? 0
                return (detail.text + ", Offset: \(offset)", false)
            case 0x0B, 0x0D: return readResponse(&reader)
            case 0x0E, 0x20: return handleList(&reader)
            case 0x0F: return value(&reader, handle: nil)
            case 0x12, 0x52, 0x1B, 0x1D:
                guard let handle = readHandle(&reader) else { return ("", true) }
                return value(&reader, handle: handle)
            case 0x16, 0x17:
                guard let handle = readHandle(&reader) else { return ("", true) }
                reader.u16("Value Offset")
                return value(&reader, handle: handle)
            case 0x18:
                let flag = reader.u8("Flags") { $0 == 0 ? "Cancel all prepared writes" : "Write all pending values" }
                return (flag == 0 ? "Cancel" : "Write", false)
            case 0x21: return variableValues(&reader, hasHandles: false)
            case 0x23: return variableValues(&reader, hasHandles: true)
            case 0xD2: return signedWrite(&reader)
            default: return ("", false)
            }
        }

        private func remember(handle: UInt16?, type: BluetoothUUID?) {
            link.attributeRequests[serverIsLocal] = AttributeRequest(handle: handle, type: type)
        }

        private func handleText(_ handle: UInt16) -> String {
            link.attributeText(handle, serverIsLocal: serverIsLocal)
        }

        private func readHandle(_ reader: inout FieldReader, _ name: String = "Attribute Handle") -> UInt16? {
            reader.u16(name, handleText)
        }

        private func error(_ reader: inout FieldReader) -> Detail {
            guard let request = reader.u8("Request Opcode", { ATTDecoder.names[$0] ?? FieldText.hex8($0) }),
                  let handle = readHandle(&reader),
                  let code = reader.u8("Error Code", { AssignedNumbers.attError($0) + " (" + FieldText.hex8($0) + ")" }) else {
                return ("", true)
            }
            let name = ATTDecoder.names[request] ?? FieldText.hex8(request)
            let text = name + ", Handle: " + handleText(handle) + ", " + AssignedNumbers.attError(code)
            // „Attribute Not Found“ beendet jede Suche und ist kein Fehler
            return (text, code != 0x0A)
        }

        private func range(_ reader: inout FieldReader, hasType: Bool) -> Detail {
            guard let start = reader.u16("Starting Handle", FieldText.hex16),
                  let end = reader.u16("Ending Handle", FieldText.hex16) else { return ("", true) }
            var text = FieldText.hex16(start) + " to " + FieldText.hex16(end)
            var type: BluetoothUUID?
            if hasType {
                let size = reader.remaining >= 16 ? 16 : 2
                type = reader.uuid(opcode == 0x10 ? "Attribute Group Type" : "Attribute Type", size)
                if let type = type { text = type.description + ", " + text }
            }
            remember(handle: nil, type: type)
            return (text, false)
        }

        private func informationResponse(_ reader: inout FieldReader) -> Detail {
            guard let format = reader.u8("Format", { $0 == 1 ? "16-bit UUIDs" : "128-bit UUIDs" }) else { return ("", true) }
            let size = format == 1 ? 2 : 16
            var count = 0
            while reader.remaining >= 2 + size {
                guard let handle = reader.rawU16(), let raw = reader.rawBytes(size),
                      let uuid = BluetoothUUID(littleEndian: raw) else { break }
                // Der Typ einer Characteristic steht schon mit besserem Namen in der Tabelle
                if link.attributes[serverIsLocal]?[handle] == nil {
                    link.setAttribute(handle, uuid, serverIsLocal: serverIsLocal)
                }
                reader.add(FieldText.hex16(handle), uuid.description)
                count += 1
            }
            return (FieldText.plural(count, "Attribute"), false)
        }

        private func findByTypeValue(_ reader: inout FieldReader) -> Detail {
            guard let start = reader.u16("Starting Handle", FieldText.hex16),
                  let end = reader.u16("Ending Handle", FieldText.hex16),
                  let type = reader.uuid("Attribute Type", 2) else { return ("", true) }
            let raw = reader.rawRemainder()
            var text = FieldText.raw(raw)
            if let uuid = BluetoothUUID(littleEndian: raw) { text = uuid.description }
            reader.add("Attribute Value", text)
            remember(handle: nil, type: type)
            return (text + ", " + FieldText.hex16(start) + " to " + FieldText.hex16(end), false)
        }

        private func handleRanges(_ reader: inout FieldReader) -> Detail {
            var texts: [String] = []
            while reader.remaining >= 4 {
                guard let start = reader.rawU16(), let end = reader.rawU16() else { break }
                let text = FieldText.hex16(start) + " to " + FieldText.hex16(end)
                reader.add("Handles", text)
                texts.append(text)
            }
            return (texts.joined(separator: ", "), false)
        }

        /// Read By Type Response; bei Characteristic-Deklarationen wird der Wert-Handle benannt.
        private func typeResponse(_ reader: inout FieldReader) -> Detail {
            guard let length = reader.u8("Length"), length >= 2 else { return ("", true) }
            let type = link.attributeRequests[serverIsLocal]?.type
            var texts: [String] = []
            while reader.remaining >= Int(length) {
                guard let handle = reader.rawU16(), let data = reader.rawBytes(Int(length) - 2) else { break }
                var text = FieldText.raw(data)
                if type?.short == 0x2803, let declaration = characteristic(data) { text = declaration }
                reader.add(handleText(handle), text)
                texts.append(text)
            }
            return (texts.count == 1 ? texts[0] : FieldText.plural(texts.count, "Attribute"), false)
        }

        private func characteristic(_ data: [UInt8]) -> String? {
            var reader = ByteReader(data)
            guard let flags = reader.u8(), let handle = reader.u16le(),
                  let uuid = BluetoothUUID(littleEndian: reader.rest) else { return nil }
            link.setAttribute(handle, uuid, serverIsLocal: serverIsLocal)
            let names: [String] = [
                "Broadcast", "Read", "Write Without Response", "Write", "Notify", "Indicate",
                "Authenticated Signed Writes", "Extended Properties",
            ]
            var properties: [String] = []
            for (bit, name) in names.enumerated() where flags & (UInt8(1) << UInt8(bit)) != 0 { properties.append(name) }
            return uuid.description + ", Value Handle: " + FieldText.hex16(handle) + ", " + properties.joined(separator: " | ")
        }

        private func groupResponse(_ reader: inout FieldReader) -> Detail {
            guard let length = reader.u8("Length"), length >= 4 else { return ("", true) }
            var texts: [String] = []
            while reader.remaining >= Int(length) {
                guard let start = reader.rawU16(), let end = reader.rawU16(),
                      let data = reader.rawBytes(Int(length) - 4) else { break }
                let uuid = BluetoothUUID(littleEndian: data)
                let text = uuid?.description ?? FieldText.raw(data)
                if let uuid = uuid { link.setAttribute(start, uuid, serverIsLocal: serverIsLocal) }
                reader.add(FieldText.hex16(start) + " to " + FieldText.hex16(end), text)
                texts.append(text)
            }
            return (texts.joined(separator: ", "), false)
        }

        private func readRequest(_ reader: inout FieldReader) -> Detail {
            guard let handle = readHandle(&reader) else { return ("", true) }
            remember(handle: handle, type: nil)
            return ("Handle: " + handleText(handle), false)
        }

        private func readResponse(_ reader: inout FieldReader) -> Detail {
            let handle = link.attributeRequests[serverIsLocal]?.handle
            if let handle = handle { reader.add("Attribute Handle (from Request)", handleText(handle)) }
            return value(&reader, handle: handle)
        }

        private func value(_ reader: inout FieldReader, handle: UInt16?) -> Detail {
            let data = reader.rawRemainder()
            let text = valueText(data, handle: handle)
            reader.add("Value", text)
            guard let handle = handle else { return (FieldText.hexPreview(data), false) }
            let short = text.count <= 80 ? text : FieldText.hexPreview(data)
            return ("Handle: " + handleText(handle) + ", Value: " + short, false)
        }

        private func valueText(_ data: [UInt8], handle: UInt16?) -> String {
            let hex = FieldText.raw(data)
            var uuid: BluetoothUUID?
            if let handle = handle { uuid = link.attributes[serverIsLocal]?[handle] }
            if uuid?.short == 0x2A19, let level = data.first { return hex + " (\(level)%)" }
            guard data.count >= 3, FieldText.isPrintable(data) else { return hex }
            return hex + " \"" + FieldText.string(data) + "\""
        }

        private func handleList(_ reader: inout FieldReader) -> Detail {
            var texts: [String] = []
            while reader.remaining >= 2 {
                guard let handle = readHandle(&reader) else { break }
                texts.append(handleText(handle))
            }
            remember(handle: nil, type: nil)
            return (texts.joined(separator: ", "), false)
        }

        private func variableValues(_ reader: inout FieldReader, hasHandles: Bool) -> Detail {
            var count = 0
            while reader.remaining > 0 {
                var handle: UInt16?
                if hasHandles { handle = readHandle(&reader) }
                guard let length = reader.rawU16(), let data = reader.rawBytes(Int(length)) else { break }
                reader.add("Value", valueText(data, handle: handle))
                count += 1
            }
            return (FieldText.plural(count, "Value"), false)
        }

        private func signedWrite(_ reader: inout FieldReader) -> Detail {
            guard let handle = readHandle(&reader) else { return ("", true) }
            let rest = reader.rawRemainder()
            // Die letzten 12 Bytes sind die Signatur
            let split = max(0, rest.count - 12)
            reader.add("Value", FieldText.raw(Array(rest[0 ..< split])))
            reader.add("Authentication Signature", FieldText.raw(Array(rest[split...])))
            return ("Handle: " + handleText(handle), rest.count < 12)
        }
    }
}
