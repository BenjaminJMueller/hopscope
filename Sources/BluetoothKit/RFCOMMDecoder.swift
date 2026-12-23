import Foundation

/// RFCOMM (GSM 07.10): serielle Kanäle, darüber laufen unter anderem die AT-Befehle von HFP.
enum RFCOMMDecoder {
    static func decode(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let address = reader.rawU8(), let control = reader.rawU8(), let first = reader.rawU8() else {
            return DecodedPacket(proto: "RFCOMM", title: "RFCOMM - Malformed", fields: reader.finish(), isError: true)
        }
        let dlci = address >> 2
        let hasPoll = control & 0x10 != 0
        let type = frameName(control & 0xEF)
        reader.add("DLCI", "\(dlci) (Server Channel: \(dlci >> 1), Direction: \(dlci & 1))")
        reader.add("C/R", address & 0x02 != 0 ? "1" : "0")
        reader.add("Frame Type", type + " (" + FieldText.hex8(control & 0xEF) + ")")
        reader.add("P/F", hasPoll ? "1" : "0")

        // Bit 0 gesetzt: Länge passt in ein Byte
        var length = Int(first >> 1)
        if first & 1 == 0 {
            guard let second = reader.rawU8() else {
                return DecodedPacket(proto: "RFCOMM", title: "RFCOMM - Malformed", fields: reader.finish(), isError: true)
            }
            length |= Int(second) << 7
        }
        reader.add("Length", String(length))

        var parts: [String] = ["RFCOMM " + type, "DLCI: \(dlci)"]
        let isUIH = control & 0xEF == 0xEF
        // Bei UIH steht P/F für ein zusätzliches Byte mit Credits, das in der Länge nicht mitzählt
        if isUIH && dlci != 0 && hasPoll, let credits = reader.u8("Credits") { parts.append("Credits: \(credits)") }
        let data = reader.rawBytes(length) ?? []
        if isUIH && dlci == 0 && !data.isEmpty {
            parts.append(multiplexer(data, &reader))
        } else if !data.isEmpty {
            let isText = FieldText.isPrintable(data)
            let text = isText ? FieldText.printable(String(decoding: data, as: UTF8.self)) : FieldText.raw(data)
            reader.add("Data", text)
            parts.append(isText ? text : "\(data.count) bytes")
        }
        reader.u8("FCS", FieldText.hex8)
        let fields = reader.finish()
        return DecodedPacket(proto: "RFCOMM", title: parts.joined(separator: " - "), fields: fields, isError: reader.isTruncated)
    }

    private static func frameName(_ control: UInt8) -> String {
        switch control {
        case 0x2F: return "SABM"
        case 0x63: return "UA"
        case 0x0F: return "DM"
        case 0x43: return "DISC"
        case 0xEF: return "UIH"
        case 0x03: return "UI"
        default: return "Unknown Frame"
        }
    }

    private static func messageName(_ type: UInt8) -> String {
        switch type {
        case 0x20: return "DLC Parameter Negotiation (PN)"
        case 0x38: return "Modem Status (MSC)"
        case 0x24: return "Remote Port Negotiation (RPN)"
        case 0x14: return "Remote Line Status (RLS)"
        case 0x08: return "Test"
        case 0x28: return "Flow Control On (FCon)"
        case 0x18: return "Flow Control Off (FCoff)"
        case 0x04: return "Non Supported Command (NSC)"
        default: return "Message " + FieldText.hex8(type)
        }
    }

    /// Steuernachricht auf DLCI 0
    private static func multiplexer(_ data: [UInt8], _ reader: inout FieldReader) -> String {
        var message = FieldReader(data)
        guard let header = message.rawU8() else { return "" }
        let type = header >> 2
        let name = messageName(type)
        let direction = header & 0x02 != 0 ? "Command" : "Response"
        var length = 0
        var shift = 0
        while let part = message.rawU8() {
            length |= Int(part >> 1) << shift
            shift += 7
            if part & 1 != 0 || shift > 14 { break }
        }
        message.add("Length", String(length))
        var detail = ""
        if type == 0x20 {
            detail = negotiation(&message)
        } else if type == 0x38 {
            if let target = message.u8("DLCI", { String($0 >> 2) }) { detail = "DLCI: \(target >> 2)" }
            message.u8("V.24 Signals", signalText)
            if message.remaining > 0 { message.u8("Break Signal", FieldText.hex8) }
        } else {
            message.remainder("Values")
        }
        reader.add(name, direction, message.finish())
        let title = name + " " + direction
        return detail.isEmpty ? title : title + ", " + detail
    }

    private static func negotiation(_ message: inout FieldReader) -> String {
        guard let target = message.u8("DLCI", { String($0 & 0x3F) }) else { return "" }
        message.u8("Convergence Layer", FieldText.hex8)
        message.u8("Priority")
        message.u8("Acknowledgement Timer")
        let size = message.u16("Maximum Frame Size") ?? 0
        message.u8("Maximum Retransmissions")
        message.u8("Initial Credits") { String($0 & 7) }
        return "DLCI: \(target & 0x3F), Maximum Frame Size: \(size)"
    }

    private static func signalText(_ value: UInt8) -> String {
        var parts: [String] = []
        if value & 0x02 != 0 { parts.append("FC") }
        if value & 0x04 != 0 { parts.append("RTC") }
        if value & 0x08 != 0 { parts.append("RTR") }
        if value & 0x40 != 0 { parts.append("IC") }
        if value & 0x80 != 0 { parts.append("DV") }
        return parts.joined(separator: ", ") + " (" + FieldText.hex8(value) + ")"
    }
}

/// HID über L2CAP (Tastaturen, Mäuse, Trackpads)
enum HIDDecoder {
    private static let messages: [String] = [
        "Handshake", "HID Control", "Reserved", "Reserved", "Get Report", "Set Report", "Get Protocol",
        "Set Protocol", "Get Idle", "Set Idle", "Data", "Data Continuation",
    ]
    private static let reportTypes: [String] = ["Other", "Input", "Output", "Feature"]

    static func decode(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let header = reader.rawU8() else {
            return DecodedPacket(proto: "HID", title: "HID - Malformed", fields: reader.finish(), isError: true)
        }
        let type = Int(header >> 4)
        let parameter = header & 0x0F
        let name = type < messages.count ? messages[type] : "Reserved"
        reader.add("Transaction Type", name)
        reader.add("Parameter", FieldText.hex8(parameter))
        var title = "HID " + name
        // Berichte tragen in den unteren zwei Bits ihre Art
        if type == 0x04 || type == 0x05 || type == 0x0A {
            let report = reportTypes[Int(parameter & 3)]
            reader.add("Report Type", report)
            title += " - " + report
        }
        let data = reader.rawRemainder()
        if !data.isEmpty {
            reader.add("Data", FieldText.raw(data))
            title += " - " + FieldText.hexPreview(data)
        }
        let isError = type == 0 && parameter != 0
        return DecodedPacket(proto: "HID", title: title, fields: reader.finish(), isError: isError)
    }
}
