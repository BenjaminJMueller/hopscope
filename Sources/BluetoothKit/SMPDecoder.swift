import Foundation

/// Security Manager Protocol
enum SMPDecoder {
    private static let names: [String] = [
        "Reserved", "Pairing Request", "Pairing Response", "Pairing Confirm", "Pairing Random", "Pairing Failed",
        "Encryption Information", "Central Identification", "Identity Information",
        "Identity Address Information", "Signing Information", "Security Request", "Pairing Public Key",
        "Pairing DHKey Check", "Pairing Keypress Notification",
    ]
    private static let capabilities: [String] = [
        "DisplayOnly", "DisplayYesNo", "KeyboardOnly", "NoInputNoOutput", "KeyboardDisplay",
    ]
    private static let reasons: [String] = [
        "Reserved", "Passkey Entry Failed", "OOB Not Available", "Authentication Requirements",
        "Confirm Value Failed", "Pairing Not Supported", "Encryption Key Size", "Command Not Supported",
        "Unspecified Reason", "Repeated Attempts", "Invalid Parameters", "DHKey Check Failed",
        "Numeric Comparison Failed", "BR/EDR Pairing in Progress",
        "Cross-transport Key Derivation/Generation Not Allowed", "Key Rejected", "Busy",
    ]
    private static let keypresses: [String] = [
        "Passkey entry started", "Passkey digit entered", "Passkey digit erased", "Passkey cleared",
        "Passkey entry completed",
    ]

    static func decode(_ bytes: [UInt8]) -> DecodedPacket {
        var reader = FieldReader(bytes)
        guard let code = reader.rawU8() else {
            return DecodedPacket(proto: "SMP", title: "SMP - Malformed", fields: reader.finish(), isError: true)
        }
        let name = Int(code) < names.count ? names[Int(code)] : "Unknown Command"
        reader.add("Code", name + " (" + FieldText.hex8(code) + ")")
        var detail = ""
        switch code {
        case 0x01, 0x02:
            let io = reader.u8("IO Capability", ioText)
            reader.u8("OOB Data Flag") { $0 == 0 ? "Not Present" : "Present" }
            let requirements = reader.u8("AuthReq", authenticationText)
            reader.u8("Maximum Encryption Key Size")
            reader.u8("Initiator Key Distribution", keyText)
            reader.u8("Responder Key Distribution", keyText)
            if let io = io, let requirements = requirements {
                detail = ioText(io) + ", " + authenticationText(requirements)
            }
        case 0x03: reader.bytes("Confirm Value", 16)
        case 0x04: reader.bytes("Random Value", 16)
        case 0x05:
            if let reason = reader.u8("Reason", { FieldText.pick($0, reasons) }) { detail = FieldText.pick(reason, reasons) }
        case 0x06: reader.bytes("Long Term Key", 16)
        case 0x07:
            reader.u16("Encrypted Diversifier", FieldText.hex16)
            reader.bytes("Random Number", 8)
        case 0x08: reader.bytes("Identity Resolving Key", 16)
        case 0x09:
            reader.u8("Address Type") { $0 == 0 ? "Public" : "Random" }
            if let address = reader.address("BD_ADDR") { detail = address.description }
        case 0x0A: reader.bytes("Signature Key", 16)
        case 0x0B:
            if let requirements = reader.u8("AuthReq", authenticationText) { detail = authenticationText(requirements) }
        case 0x0C:
            reader.bytes("Public Key X", 32)
            reader.bytes("Public Key Y", 32)
        case 0x0D: reader.bytes("DHKey Check", 16)
        case 0x0E:
            if let type = reader.u8("Notification Type", { FieldText.pick($0, keypresses) }) {
                detail = FieldText.pick(type, keypresses)
            }
        default: break
        }
        let title = detail.isEmpty ? "SMP " + name : "SMP " + name + " - " + detail
        let fields = reader.finish()
        return DecodedPacket(proto: "SMP", title: title, fields: fields, isError: code == 0x05 || reader.isTruncated)
    }

    private static func ioText(_ value: UInt8) -> String { FieldText.pick(value, capabilities) }

    private static func authenticationText(_ value: UInt8) -> String {
        var parts: [String] = [value & 0x03 == 1 ? "Bonding" : "No Bonding"]
        if value & 0x04 != 0 { parts.append("MITM") }
        if value & 0x08 != 0 { parts.append("Secure Connections") }
        if value & 0x10 != 0 { parts.append("Keypress") }
        if value & 0x20 != 0 { parts.append("CT2") }
        return parts.joined(separator: " | ") + " (" + FieldText.hex8(value) + ")"
    }

    private static func keyText(_ value: UInt8) -> String {
        var parts: [String] = []
        if value & 0x01 != 0 { parts.append("EncKey") }
        if value & 0x02 != 0 { parts.append("IdKey") }
        if value & 0x04 != 0 { parts.append("SignKey") }
        if value & 0x08 != 0 { parts.append("LinkKey") }
        let text = parts.isEmpty ? "None" : parts.joined(separator: " | ")
        return text + " (" + FieldText.hex8(value) + ")"
    }
}
