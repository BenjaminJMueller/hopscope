import Foundation

/// Namen für den HCI-OpCode-Decoder.
public enum HCINames {
    public static func command(_ opcode: UInt16) -> String? { HCITables.commands[opcode]?.name }
    public static func event(_ code: UInt8) -> String? { HCITables.events[UInt16(code)]?.name }

    public static func opcode(group: UInt8, command: UInt16) -> UInt16 { UInt16(group & 0x3F) << 10 | command & 0x3FF }
    public static func group(_ opcode: UInt16) -> UInt8 { UInt8(opcode >> 10) }
    public static func commandField(_ opcode: UInt16) -> UInt16 { opcode & 0x3FF }
}

/// Die 64 LMP-Feature-Bits (Seite 0) mit ihren Bezeichnungen.
/// Bits, die dort noch reserviert waren, tragen ihren heutigen Namen.
public enum LMPFeatures {
    public static let names: [String] = [
        "3 Slot Packets", "5 Slot Packets", "Encryption", "Slot Offset",
        "Timing Accuracy", "Role Switch", "Hold Mode", "Sniff Mode",
        "Park Mode", "Power Control Requests", "Channel Quality DDR", "SCO Link",
        "HV2 Packets", "HV3 Packets", "µ-law Log", "a-law Log",
        "CVSD", "Paging Parameter Negotiation", "Power Control", "Transparent SCO Data",
        "Flow Control Lag (bit 0)", "Flow Control Lag (bit 1)", "Flow Control Lag (bit 2)", "Broadcast Encryption",
        "Reserved", "EDR 2Mbps Mode", "EDR 3Mbps Mode", "Enhanced Inquiry Scan",
        "Interlaced Inquiry Scan", "Interlaced Page Scan", "RSSI with Inquiry Results", "Extended SCO Link (EV3)",
        "EV4 Packets", "EV5 Packets", "Reserved", "AFH Capable Slave",
        "AFH Classification Slave", "BR/EDR Not Supported", "LE Supported (Controller)", "3 Slot EDR Packets",
        "5 Slot EDR Packets", "Sniff Subrating", "Pause Encryption", "AFH Capable Master",
        "AFH Classification Master", "EDR eSCO 2Mbps Mode", "EDR eSCO 3Mbps Mode", "3 Slot EDR eSCO Packets",
        "Extended Inquiry Response", "Simultaneous LE and BR/EDR", "Reserved", "Secure Simple Pairing",
        "Encapsulated PDU", "Erroneous Data Reporting", "Non-flushable Packet Boundary", "Reserved",
        "Link Supervision Timeout Changed Event", "Inquiry Response TX Power Level", "Enhanced Power Control", "Reserved",
        "Reserved", "Reserved", "Reserved", "Extended Features",
    ]

    /// `bytes` in Übertragungsreihenfolge: Bit 0 steht im ersten Byte.
    public static func isSet(_ bit: Int, in bytes: [UInt8]) -> Bool {
        guard bit >= 0, bit / 8 < bytes.count else { return false }
        return bytes[bit / 8] & (1 << UInt8(bit % 8)) != 0
    }
}

/// AFH-Kanalkarte: 79 Kanäle, Bit gesetzt heißt „wird benutzt“.
public struct AFHMap: Equatable, Sendable {
    public static let channelCount = 79
    public let bytes: [UInt8]

    public init?(_ bytes: [UInt8]) {
        guard bytes.count == 10 else { return nil }
        self.bytes = bytes
    }

    public func isUsed(_ channel: Int) -> Bool {
        guard (0 ..< Self.channelCount).contains(channel) else { return false }
        return bytes[channel / 8] & (1 << UInt8(channel % 8)) != 0
    }

    public var usedCount: Int { (0 ..< Self.channelCount).filter(isUsed).count }

    /// Ein Kanal gilt in der Gesamtkarte als benutzt, wenn ihn mindestens eine Verbindung benutzt.
    public static func composite(_ maps: [AFHMap]) -> AFHMap? {
        guard let first = maps.first else { return nil }
        return AFHMap(maps.dropFirst().reduce(first.bytes) { sum, map in zip(sum, map.bytes).map { $0 | $1 } })
    }
}
