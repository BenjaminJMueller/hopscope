import Foundation

/// Übersetzt aufgezeichnete Pakete in lesbare Felder. Hält den Zustand der Verbindungen,
/// deshalb müssen die Pakete in der Reihenfolge der Aufzeichnung kommen.
public final class HCIDecoder {
    private var links: [UInt16: ACLLink] = [:]

    // Mehr gleichzeitige Verbindungen gibt es nur in beschädigten Aufzeichnungen
    private static let maximumLinks = 128

    public init() {}

    /// Vergisst alle Verbindungen, etwa vor einer neuen Aufzeichnung.
    public func reset() { links.removeAll() }

    public func address(forHandle handle: UInt16) -> DeviceAddress? { links[handle]?.address }

    /// Der zuletzt über AVDTP eingestellte Codec, zum Beispiel „AAC, 48 kHz, 2 Channels, 256 kbit/s“
    public func audioCodec(forHandle handle: UInt16) -> String? { links[handle]?.codec?.summary }

    public func decode(_ packet: LoggedPacket) -> DecodedPacket {
        var result: DecodedPacket
        switch packet.kind {
        case .command: result = decodeCommand(packet.payload)
        case .event: result = decodeEvent(packet.payload)
        case .aclSent: result = decodeACL(packet.payload, sent: true)
        case .aclReceived: result = decodeACL(packet.payload, sent: false)
        case .scoSent, .scoReceived: result = decodeSCO(packet.payload)
        case .isoSent, .isoReceived: result = decodeISO(packet.payload)
        case .note(let name): result = decodeNote(packet.payload, name: name)
        case .other(let type): result = decodeOther(packet.payload, type: type, title: packet.kind.title)
        }
        if result.address == nil, let handle = result.handle { result.address = links[handle]?.address }
        return result
    }

    // MARK: Verbindungen

    private func link(_ handle: UInt16) -> ACLLink {
        if let link = links[handle] { return link }
        let link = ACLLink(address: nil)
        store(link, handle)
        return link
    }

    private func store(_ link: ACLLink, _ handle: UInt16) {
        if links.count >= HCIDecoder.maximumLinks && links[handle] == nil {
            links = links.filter { $0.value.address != nil }
            if links.count >= HCIDecoder.maximumLinks { links.removeAll() }
        }
        links[handle] = link
    }

    private func connect(_ handle: UInt16, _ address: DeviceAddress?) {
        store(ACLLink(address: address), handle & 0x0FFF)
    }

    // MARK: Commands

    private func decodeCommand(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = ByteReader(bytes)
        guard let opcode = reader.u16le(), let length = reader.u8() else {
            return malformed("HCI Command", bytes)
        }
        var header: [DecodedField] = [opcodeField(opcode)]
        header.append(DecodedField(name: "Parameter Length", value: String(length)))
        let parameters = Array(reader.rest.prefix(Int(length)))
        let isShort = parameters.count < Int(length)
        let tag = HCITables.opcodeTag(opcode) + " " + HCITables.commandName(opcode)

        guard let info = HCITables.commands[opcode], !info.parameters.isEmpty else {
            if !parameters.isEmpty { header.append(DecodedField(name: "Parameters", value: FieldText.raw(parameters))) }
            return DecodedPacket(proto: "HCI", title: tag, fields: header, isError: isShort)
        }
        var values = HCIParameterReader(parameters)
        header += values.run(info.parameters)
        noteCommand(opcode, parameters)
        let title = join(tag, summary(values, showStatus: false))
        return DecodedPacket(proto: "HCI", title: title, handle: values.handle, address: values.address,
                             fields: header, isError: values.isTruncated)
    }

    private func opcodeField(_ opcode: UInt16) -> DecodedField {
        let group = FieldText.hex(UInt64(opcode >> 10), bytes: 1)
        let command = FieldText.hex(UInt64(opcode & 0x03FF), bytes: 2)
        let text = FieldText.hex16(opcode) + " (OGF: " + group + ", OCF: " + command + ")"
        return DecodedField(name: "Opcode", value: text)
    }

    /// LE Create CIS: Der Datenstrom gehört zum Gerät der ACL-Verbindung.
    private func noteCommand(_ opcode: UInt16, _ parameters: [UInt8]) {
        guard opcode == 0x2064 else { return }
        var reader = ByteReader(parameters)
        guard let count = reader.u8() else { return }
        for _ in 0 ..< Int(count) {
            guard let stream = reader.u16le(), let acl = reader.u16le() else { return }
            attach(stream: stream, to: acl)
        }
    }

    private func attach(stream: UInt16, to acl: UInt16) {
        guard let address = links[acl & 0x0FFF]?.address else { return }
        connect(stream, address)
    }

    // MARK: Events

    private func decodeEvent(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = ByteReader(bytes)
        guard let code = reader.u8(), let length = reader.u8() else { return malformed("HCI Event", bytes) }
        let parameters = Array(reader.rest.prefix(Int(length)))
        let isShort = parameters.count < Int(length)
        var header: [DecodedField] = []

        var result: DecodedPacket
        switch code {
        case 0x0E:
            header.append(eventField(code, "Command Complete"))
            result = decodeCommandComplete(parameters)
        case 0x0F:
            header.append(eventField(code, "Command Status"))
            result = decodeCommandStatus(parameters)
        case 0x3E:
            header.append(eventField(code, "LE Meta Event"))
            result = decodeLEMeta(parameters)
        default:
            let info = HCITables.events[UInt16(code)]
            let name = info?.name ?? "Unknown Event " + FieldText.hex8(code)
            header.append(eventField(code, name))
            result = decodeParameters(name, parameters, info?.parameters ?? [])
            // Vor dem Trennen auflösen, danach ist die Zuordnung weg
            if result.address == nil, let handle = result.handle { result.address = links[handle]?.address }
            updateLinks(event: code, parameters)
        }
        header.append(DecodedField(name: "Parameter Length", value: String(length)))
        result.fields = header + result.fields
        if isShort { result.isError = true }
        return result
    }

    private func eventField(_ code: UInt8, _ name: String) -> DecodedField {
        DecodedField(name: "Event Code", value: FieldText.hex8(code) + " (" + name + ")")
    }

    private func decodeParameters(_ name: String, _ bytes: [UInt8], _ layout: [HCIParameter]) -> DecodedPacket {
        guard !layout.isEmpty else {
            let fields: [DecodedField] = bytes.isEmpty ? [] : [DecodedField(name: "Parameters", value: FieldText.raw(bytes))]
            return DecodedPacket(proto: "HCI", title: name, fields: fields)
        }
        var values = HCIParameterReader(bytes)
        let fields = values.run(layout)
        let failed = (values.status ?? 0) != 0
        let title = join(name, summary(values, showStatus: true))
        return DecodedPacket(proto: "HCI", title: title, handle: values.handle, address: values.address,
                             fields: fields, isError: failed || values.isTruncated)
    }

    private func decodeCommandComplete(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = ByteReader(bytes)
        guard let credits = reader.u8(), let opcode = reader.u16le() else {
            return malformed("Command Complete", bytes)
        }
        let name = "Command Complete " + HCITables.opcodeTag(opcode) + " - " + HCITables.commandName(opcode)
        let isVendor = opcode >> 10 == 0x3F
        let layout: [HCIParameter] = HCITables.commands[opcode]?.results ?? (isVendor ? HCITables.vendorResults : [])
        // NOP meldet nur freie Plätze für Commands, Rückgabewerte gibt es nicht
        var result = decodeParameters(name, reader.rest, opcode == 0 ? [] : layout)
        let header: [DecodedField] = [
            DecodedField(name: "Num HCI Command Packets", value: String(credits)),
            opcodeField(opcode),
        ]
        result.fields = header + result.fields
        if opcode == 0x0C03 && !result.isError { links.removeAll() }
        return result
    }

    private func decodeCommandStatus(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        let status = reader.u8("Status", FieldText.error)
        reader.u8("Num HCI Command Packets")
        guard let opcode = reader.rawU16(), let code = status else { return malformed("Command Status", bytes) }
        let fields = reader.fields + [opcodeField(opcode)]
        let name = "Command Status " + HCITables.opcodeTag(opcode) + " - " + HCITables.commandName(opcode)
        let title = name + " - " + AssignedNumbers.hciError(code)
        return DecodedPacket(proto: "HCI", title: title, fields: fields, isError: code != 0)
    }

    private func decodeLEMeta(_ bytes: [UInt8]) -> DecodedPacket {
        guard let subevent = bytes.first else { return malformed("LE Meta Event", bytes) }
        let parameters = Array(bytes.dropFirst())
        let info = HCITables.leEvents[UInt16(subevent)]
        let name = info?.name ?? "LE Meta Event, Subevent " + FieldText.hex8(subevent)
        var result = decodeParameters(name, parameters, info?.parameters ?? [])
        result.fields.insert(DecodedField(name: "Subevent Code", value: FieldText.hex8(subevent)), at: 0)
        updateLinks(leEvent: subevent, parameters)
        return result
    }

    private func updateLinks(event: UInt8, _ bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        switch event {
        case 0x03, 0x2C:
            // Connection Complete, Synchronous Connection Complete
            guard reader.u8() == 0, let handle = reader.u16le(), let raw = reader.take(6) else { return }
            connect(handle, DeviceAddress(littleEndian: raw))
        case 0x05:
            guard reader.u8() == 0, let handle = reader.u16le() else { return }
            links[handle & 0x0FFF] = nil
        default:
            break
        }
    }

    private func updateLinks(leEvent: UInt8, _ bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        switch leEvent {
        case 0x01, 0x0A, 0x29:
            // Rolle und Adresstyp stehen zwischen Handle und Adresse
            guard reader.u8() == 0, let handle = reader.u16le(), reader.take(2) != nil,
                  let raw = reader.take(6) else { return }
            connect(handle, DeviceAddress(littleEndian: raw))
        case 0x1A:
            guard let acl = reader.u16le(), let stream = reader.u16le() else { return }
            attach(stream: stream, to: acl)
        default:
            break
        }
    }

    // MARK: Titelzeile

    private func summary(_ values: HCIParameterReader, showStatus: Bool) -> [String] {
        var parts: [String] = []
        if showStatus, let status = values.status { parts.append(AssignedNumbers.hciError(status)) }
        if let address = values.address { parts.append(address.description) }
        if let handle = values.handle { parts.append("Connection Handle: " + FieldText.hex16(handle)) }
        return parts + values.highlights
    }

    private func join(_ name: String, _ parts: [String]) -> String {
        ([name] + parts).joined(separator: " - ")
    }

    private func malformed(_ name: String, _ bytes: [UInt8]) -> DecodedPacket {
        let fields: [DecodedField] = [
            DecodedField(name: "Malformed", value: "Packet is truncated"),
            DecodedField(name: "Data", value: FieldText.raw(bytes)),
        ]
        return DecodedPacket(proto: "HCI", title: name + " - Malformed", fields: fields, isError: true)
    }

    // MARK: ACL

    private static let boundaryNames: [String] = [
        "First, non-flushable", "Continuing", "First, flushable", "Complete PDU",
    ]
    private static let broadcastNames: [String] = ["Point-to-point", "Active Peripheral Broadcast", "Reserved", "Reserved"]

    private func decodeACL(_ bytes: [UInt8], sent: Bool) -> DecodedPacket {
        var reader = ByteReader(bytes)
        guard let word = reader.u16le(), let length = reader.u16le() else { return malformed("ACL Data", bytes) }
        let handle = word & 0x0FFF
        let boundary = Int((word >> 12) & 3)
        let broadcast = Int((word >> 14) & 3)
        let data = Array(reader.rest.prefix(Int(length)))
        let header: [DecodedField] = [
            DecodedField(name: "Connection Handle", value: FieldText.hex16(handle)),
            DecodedField(name: "Packet Boundary Flag", value: HCIDecoder.boundaryNames[boundary]),
            DecodedField(name: "Broadcast Flag", value: HCIDecoder.broadcastNames[broadcast]),
            DecodedField(name: "Data Length", value: String(length)),
        ]
        let link = self.link(handle)
        var result = assemble(data, isContinuation: boundary == 1, link: link, sent: sent)
        result.handle = handle
        result.fields = header + result.fields
        if data.count < Int(length) { result.isError = true }
        return result
    }

    private func assemble(_ data: [UInt8], isContinuation: Bool, link: ACLLink, sent: Bool) -> DecodedPacket {
        var buffer = data
        if isContinuation {
            guard let previous = link.assembly[sent] else {
                return fragment("ACL Continuation Fragment without Start", data, isError: true)
            }
            buffer = previous.buffer + data
        }
        link.assembly[sent] = nil

        // Selbst der L2CAP-Kopf kann über zwei Pakete verteilt sein
        guard buffer.count >= 4 else {
            link.assembly[sent] = Reassembly(expected: 0, buffer: buffer)
            return fragment("ACL Fragment, \(buffer.count) bytes", data)
        }
        let total = 4 + Int(buffer[0]) + Int(buffer[1]) * 256
        if buffer.count < total {
            link.assembly[sent] = Reassembly(expected: total, buffer: buffer)
            let cid = UInt16(buffer[2]) | UInt16(buffer[3]) << 8
            let position = "\(buffer.count) of \(total) bytes"
            return fragment("ACL Fragment - Channel ID: " + FieldText.hex16(cid) + " - " + position, data)
        }
        var result = L2CAPDecoder.decode(Array(buffer[0 ..< total]), link: link, sent: sent)
        if isContinuation {
            result.fields.insert(DecodedField(name: "Reassembled Length", value: "\(total) bytes"), at: 0)
        }
        if buffer.count > total {
            result.fields.append(DecodedField(name: "Additional Data", value: FieldText.raw(Array(buffer[total...]))))
            result.isError = true
        }
        return result
    }

    private func fragment(_ title: String, _ data: [UInt8], isError: Bool = false) -> DecodedPacket {
        let fields: [DecodedField] = [DecodedField(name: "Fragment Data", value: FieldText.raw(data))]
        return DecodedPacket(proto: "L2CAP", title: title, fields: fields, isError: isError)
    }

    // MARK: SCO, ISO und übrige Einträge

    private func decodeSCO(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = ByteReader(bytes)
        guard let word = reader.u16le(), let length = reader.u8() else { return malformed("SCO Data", bytes) }
        let handle = word & 0x0FFF
        let states: [String] = ["Correctly received", "Possibly invalid", "No data received", "Partially lost"]
        let state = Int((word >> 12) & 3)
        let data = reader.rest
        let fields: [DecodedField] = [
            DecodedField(name: "Connection Handle", value: FieldText.hex16(handle)),
            DecodedField(name: "Packet Status Flag", value: states[state]),
            DecodedField(name: "Data Length", value: String(length)),
            DecodedField(name: "Data", value: FieldText.raw(data)),
        ]
        let title = "SCO Data - Connection Handle: " + FieldText.hex16(handle) + " - \(length) bytes"
        let isShort = data.count < Int(length)
        return DecodedPacket(proto: "SCO", title: title, handle: handle, fields: fields, isError: state != 0 || isShort)
    }

    private func decodeISO(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let word = reader.rawU16(), let second = reader.rawU16() else { return malformed("ISO Data", bytes) }
        let handle = word & 0x0FFF
        let boundary = Int((word >> 12) & 3)
        let hasTime = word & 0x4000 != 0
        let names: [String] = ["First Fragment", "Continuation Fragment", "Complete SDU", "Last Fragment"]
        let length = second & 0x3FFF
        reader.add("Connection Handle", FieldText.hex16(handle))
        reader.add("Packet Boundary Flag", names[boundary])
        reader.add("Data Length", String(length))
        // Nur der Anfang eines SDU trägt Zeitstempel, laufende Nummer und Länge
        if boundary == 0 || boundary == 2 {
            if hasTime { reader.u32("Time Stamp") }
            reader.u16("Packet Sequence Number")
            reader.u16("ISO SDU Length") { String($0 & 0x0FFF) }
        }
        reader.remainder("Data")
        let fields = reader.finish()
        let title = "ISO Data - Connection Handle: " + FieldText.hex16(handle) + " - " + names[boundary] + " - \(length) bytes"
        return DecodedPacket(proto: "ISO", title: title, handle: handle, fields: fields, isError: reader.isTruncated)
    }

    private func decodeNote(_ bytes: [UInt8], name: String) -> DecodedPacket {
        var text = bytes
        while text.last == 0 { text.removeLast() }
        // Text kann UTF-8 enthalten, Steuerzeichen deuten dagegen auf Binärdaten
        let isText = !text.contains { $0 < 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 }
        let content = isText ? FieldText.printable(String(decoding: text, as: UTF8.self)) : FieldText.raw(bytes)
        let fields: [DecodedField] = [DecodedField(name: name, value: content)]
        return DecodedPacket(proto: "Log", title: content.isEmpty ? name : content, fields: fields, isError: name == "Error")
    }

    private func decodeOther(_ bytes: [UInt8], type: UInt8, title: String) -> DecodedPacket {
        let isLMP = type == 0x0A || type == 0x0B
        let fields: [DecodedField] = [DecodedField(name: "Data", value: FieldText.raw(bytes))]
        let text = title + " - " + FieldText.hexPreview(bytes)
        return DecodedPacket(proto: isLMP ? "LMP" : "Log", title: text, fields: fields)
    }
}
