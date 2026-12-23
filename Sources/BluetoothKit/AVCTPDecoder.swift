import Foundation

/// Audio/Video Control Transport Protocol mit AVRCP (Fernbedienung, Titelangaben, Lautstärke)
enum AVCTPDecoder {
    private static let commandTypes: [UInt8: String] = [
        0x0: "Control", 0x1: "Status", 0x2: "Specific Inquiry", 0x3: "Notify", 0x4: "General Inquiry",
        0x8: "Not Implemented", 0x9: "Accepted", 0xA: "Rejected", 0xB: "In Transition", 0xC: "Stable",
        0xD: "Changed", 0xF: "Interim",
    ]
    private static let operations: [UInt8: String] = [
        0x40: "Power", 0x41: "Volume Up", 0x42: "Volume Down", 0x43: "Mute", 0x44: "Play", 0x45: "Stop",
        0x46: "Pause", 0x47: "Record", 0x48: "Rewind", 0x49: "Fast Forward", 0x4A: "Eject",
        0x4B: "Forward", 0x4C: "Backward",
    ]
    private static let pduNames: [UInt8: String] = [
        0x10: "Get Capabilities", 0x11: "List Player Application Setting Attributes",
        0x12: "List Player Application Setting Values", 0x13: "Get Current Player Application Setting Value",
        0x14: "Set Player Application Setting Value", 0x15: "Get Player Application Setting Attribute Text",
        0x16: "Get Player Application Setting Value Text", 0x17: "Inform Displayable Character Set",
        0x18: "Inform Battery Status of CT", 0x20: "Get Element Attributes", 0x30: "Get Play Status",
        0x31: "Register Notification", 0x40: "Request Continuing Response", 0x41: "Abort Continuing Response",
        0x50: "Set Absolute Volume", 0x60: "Set Addressed Player", 0x70: "Set Browsed Player",
        0x71: "Get Folder Items", 0x72: "Change Path", 0x73: "Get Item Attributes", 0x74: "Play Item",
        0x75: "Get Total Number of Items", 0x80: "Search", 0x90: "Add to Now Playing", 0xA0: "General Reject",
    ]
    private static let eventNames: [String] = [
        "Reserved", "Playback Status Changed", "Track Changed", "Track Reached End", "Track Reached Start",
        "Playback Position Changed", "Battery Status Changed", "System Status Changed",
        "Player Application Setting Changed", "Now Playing Content Changed", "Available Players Changed",
        "Addressed Player Changed", "UIDs Changed", "Volume Changed",
    ]
    private static let attributeNames: [String] = [
        "Reserved", "Title", "Artist", "Album", "Track Number", "Total Tracks", "Genre", "Playing Time", "Cover Art",
    ]
    private static let playStates: [String] = ["Stopped", "Playing", "Paused", "Forward Seek", "Reverse Seek"]

    static func decode(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let isResponse = header(&reader) else {
            let fields = reader.finish()
            return DecodedPacket(proto: "AVCTP", title: "AVCTP Fragment", fields: fields, isError: reader.isTruncated)
        }
        guard let profile = reader.u16be("Profile Identifier", profileText) else {
            return DecodedPacket(proto: "AVCTP", title: "AVCTP - Malformed", fields: reader.finish(), isError: true)
        }
        guard profile == 0x110E || profile == 0x110C else {
            reader.remainder("Data")
            return DecodedPacket(proto: "AVCTP", title: "AVCTP - " + profileText(profile), fields: reader.finish())
        }
        let detail = control(&reader, isResponse: isResponse)
        let fields = reader.finish()
        return DecodedPacket(proto: "AVRCP", title: "AVRCP " + detail, fields: fields, isError: reader.isTruncated)
    }

    private static func profileText(_ value: UInt16) -> String {
        FieldText.named(value, AssignedNumbers.service16(value))
    }

    /// Gibt die Richtung zurück oder nil bei Teilstücken ohne auswertbaren Inhalt.
    private static func header(_ reader: inout FieldReader) -> Bool? {
        guard let first = reader.rawU8() else { return nil }
        let packetTypes: [String] = ["Single", "Start", "Continue", "End"]
        let packetType = Int((first >> 2) & 3)
        let isResponse = first & 0x02 != 0
        reader.add("Transaction Label", String(first >> 4))
        reader.add("Packet Type", packetTypes[packetType])
        reader.add("C/R", isResponse ? "Response" : "Command")
        if first & 0x01 != 0 { reader.add("IPID", "Invalid Profile Identifier") }
        if packetType == 0 { return isResponse }
        if packetType == 1 { reader.u8("Number of Packets") }
        reader.remainder("Fragment")
        return nil
    }

    private static func control(_ reader: inout FieldReader, isResponse: Bool) -> String {
        guard let type = reader.u8("Command Type", { commandTypes[$0 & 0x0F] ?? "Reserved" }),
              let subunit = reader.rawU8(), let opcode = reader.rawU8() else { return "Malformed" }
        reader.add("Subunit Type", FieldText.hex8(subunit >> 3))
        reader.add("Subunit ID", FieldText.hex8(subunit & 7))
        let kind = commandTypes[type & 0x0F] ?? "Reserved"
        switch opcode {
        case 0x00:
            reader.add("Opcode", "Vendor Dependent (0x00)")
            return vendor(&reader, isResponse: isResponse, kind: kind)
        case 0x7C:
            reader.add("Opcode", "Pass Through (0x7C)")
            guard let operation = reader.rawU8() else { return "Pass Through" }
            let name = operations[operation & 0x7F] ?? "Operation " + FieldText.hex8(operation & 0x7F)
            let state = operation & 0x80 != 0 ? "Released" : "Pressed"
            reader.add("Operation ID", name)
            reader.add("State", state)
            reader.u8("Operation Data Length")
            return "Pass Through " + kind + " - " + name + " " + state
        case 0x30:
            reader.add("Opcode", "Unit Info (0x30)")
            return "Unit Info " + kind
        case 0x31:
            reader.add("Opcode", "Subunit Info (0x31)")
            return "Subunit Info " + kind
        default:
            reader.add("Opcode", FieldText.hex8(opcode))
            return "Opcode " + FieldText.hex8(opcode) + " " + kind
        }
    }

    private static func vendor(_ reader: inout FieldReader, isResponse: Bool, kind: String) -> String {
        guard let company = reader.rawBytes(3) else { return "Vendor Dependent" }
        reader.add("Company ID", "0x" + FieldText.raw(company, separator: ""))
        guard company == [0x00, 0x19, 0x58] else { return "Vendor Dependent " + kind }
        guard let pdu = reader.u8("PDU ID", pduText) else { return "Vendor Dependent " + kind }
        reader.u8("Packet Type") { $0 == 0 ? "Single" : FieldText.hex8($0) }
        reader.u16be("Parameter Length")
        let detail = parameters(pdu, &reader, isResponse: isResponse, isRejected: kind == "Rejected")
        let title = pduText(pdu) + " " + kind
        return detail.isEmpty ? title : title + " - " + detail
    }

    private static func pduText(_ value: UInt8) -> String { pduNames[value] ?? "PDU " + FieldText.hex8(value) }

    private static func volumeText(_ value: UInt8) -> String {
        // 7 Bit, 0x7F entspricht 100 %
        let percent = Int((Double(value & 0x7F) / 127 * 100).rounded())
        return "\(percent)%"
    }

    private static func parameters(_ pdu: UInt8, _ reader: inout FieldReader, isResponse: Bool, isRejected: Bool) -> String {
        if isRejected {
            guard let code = reader.u8("Error Code", FieldText.hex8) else { return "" }
            return "Error " + FieldText.hex8(code)
        }
        switch pdu {
        case 0x31:
            guard let event = reader.u8("Event ID", { FieldText.pick($0, eventNames) }) else { return "" }
            let name = Int(event) < eventNames.count ? eventNames[Int(event)] : FieldText.hex8(event)
            guard isResponse else {
                reader.u32be("Playback Interval")
                return name
            }
            return name + notification(event, &reader)
        case 0x50:
            guard let volume = reader.u8("Absolute Volume", volumeText) else { return "" }
            return volumeText(volume)
        case 0x30 where isResponse:
            let length = reader.u32be("Song Length", milliseconds) ?? 0
            let position = reader.u32be("Song Position", milliseconds) ?? 0
            let state = reader.u8("Play Status") { FieldText.pick($0, playStates) } ?? 0xFF
            let name = Int(state) < playStates.count ? playStates[Int(state)] : "Error"
            return name + ", " + milliseconds(position) + " of " + milliseconds(length)
        case 0x20 where isResponse:
            return elementAttributes(&reader)
        default:
            reader.remainder("Parameters")
            return ""
        }
    }

    private static func milliseconds(_ value: UInt32) -> String {
        value == UInt32.max ? "Not Supported" : FieldText.trimmed(Double(value) / 1_000) + " s"
    }

    private static func notification(_ event: UInt8, _ reader: inout FieldReader) -> String {
        switch event {
        case 0x01:
            guard let state = reader.u8("Play Status", { FieldText.pick($0, playStates) }) else { return "" }
            return ": " + FieldText.pick(state, playStates)
        case 0x05:
            guard let position = reader.u32be("Playback Position", milliseconds) else { return "" }
            return ": " + milliseconds(position)
        case 0x0D:
            guard let volume = reader.u8("Absolute Volume", volumeText) else { return "" }
            return ": " + volumeText(volume)
        default:
            reader.remainder("Event Parameters")
            return ""
        }
    }

    private static func elementAttributes(_ reader: inout FieldReader) -> String {
        let count = Int(reader.u8("Number of Attributes") ?? 0)
        var texts: [String] = []
        for _ in 0 ..< count {
            guard let id = reader.rawU16be(), let low = reader.rawU16be(), let encoding = reader.rawU16be(),
                  let length = reader.rawU16be(), let data = reader.rawBytes(Int(length)) else { break }
            let isKnown = id == 0 && Int(low) < attributeNames.count
            let name = isKnown ? attributeNames[Int(low)] : "Attribute " + FieldText.hex16(low)
            // 106: UTF-8 nach IANA
            let text = encoding == 106 ? FieldText.string(data) : FieldText.raw(data)
            reader.add(name, text)
            if !text.isEmpty { texts.append(text) }
        }
        return texts.prefix(3).joined(separator: ", ")
    }

    // MARK: Browsing

    static func decodeBrowsing(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let isResponse = header(&reader), reader.u16be("Profile Identifier", profileText) != nil,
              let pdu = reader.u8("PDU ID", pduText) else {
            let fields = reader.finish()
            return DecodedPacket(proto: "AVCTP", title: "AVCTP Browsing Fragment", fields: fields, isError: reader.isTruncated)
        }
        reader.u16be("Parameter Length")
        reader.remainder("Parameters")
        let title = "AVRCP Browsing " + pduText(pdu) + (isResponse ? " Response" : " Command")
        let fields = reader.finish()
        return DecodedPacket(proto: "AVRCP", title: title, fields: fields, isError: reader.isTruncated)
    }
}
