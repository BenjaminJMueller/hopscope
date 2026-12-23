import Foundation

public enum PacketKind: Equatable, Sendable {
    case command
    case event
    case aclSent
    case aclReceived
    case scoSent
    case scoReceived
    case isoSent
    case isoReceived
    /// Textzeile im Protokoll, kein Funkpaket. Der Wert nennt die Art („Syslog“, „Power“ ...), der Text steht im payload.
    case note(String)
    /// Unbekannter Typ mit der Nummer aus der Datei
    case other(UInt8)

    public var title: String {
        switch self {
        case .command: return "HCI Command"
        case .event: return "HCI Event"
        case .aclSent: return "ACL Send"
        case .aclReceived: return "ACL Receive"
        case .scoSent: return "SCO Send"
        case .scoReceived: return "SCO Receive"
        case .isoSent: return "ISO Send"
        case .isoReceived: return "ISO Receive"
        case .note(let name): return name
        case .other(0x0A): return "LMP Send"
        case .other(0x0B): return "LMP Receive"
        case .other(let type): return String(format: "Type 0x%02X", Int(type))
        }
    }

    /// true: vom Rechner zum Gerät, false: umgekehrt, nil: ohne Richtung
    public var isSent: Bool? {
        switch self {
        case .command, .aclSent, .scoSent, .isoSent, .other(0x0A): return true
        case .event, .aclReceived, .scoReceived, .isoReceived, .other(0x0B): return false
        case .note, .other: return nil
        }
    }
}

public struct LoggedPacket: Identifiable, Equatable, Sendable {
    /// Laufende Nummer in der Aufzeichnung, beginnend bei 0
    public let id: Int
    public let time: Date
    public let kind: PacketKind
    /// Ohne das H4-Typbyte
    public let payload: [UInt8]

    public init(id: Int, time: Date, kind: PacketKind, payload: [UInt8]) {
        self.id = id
        self.time = time
        self.kind = kind
        self.payload = payload
    }
}

public enum PacketLogError: LocalizedError, Equatable {
    case unknownFormat
    case unsupportedVersion(UInt32)
    case unsupportedDatalink(UInt32)

    public var errorDescription: String? {
        switch self {
        case .unknownFormat:
            return "Die Datei ist weder eine PacketLogger-Datei (.pklg) noch eine btsnoop-Aufzeichnung."
        case .unsupportedVersion(let version):
            return "Die btsnoop-Version \(version) wird nicht unterstützt."
        case .unsupportedDatalink(let type):
            return "Der btsnoop-Verbindungstyp \(type) wird nicht unterstützt."
        }
    }
}

/// Liest und schreibt Aufzeichnungen von HCI-Paketen.
public enum PacketLog {
    /// Erkennt das Format selbst. Ist der letzte Eintrag abgeschnitten, kommen alle Pakete davor zurück.
    public static func read(_ data: Data) throws -> [LoggedPacket] {
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) throws -> [LoggedPacket] in
            let source = Source(raw: raw)
            if source.startsWith(snoopMagic) { return try readSnoop(source) }
            if isPacketLogger(source, bigEndian: true) { return readPacketLogger(source, bigEndian: true) }
            if isPacketLogger(source, bigEndian: false) { return readPacketLogger(source, bigEndian: false) }
            throw PacketLogError.unknownFormat
        }
    }

    public static func writePacketLogger(_ packets: [LoggedPacket]) -> Data {
        var size = 0
        for packet in packets { size += packet.payload.count + 13 }
        var data = Data(capacity: size)
        for packet in packets {
            let micros = clampedMicroseconds(packet.time)
            appendBigEndian(UInt32(clamping: packet.payload.count + 9), to: &data)
            appendBigEndian(UInt32(clamping: micros / 1_000_000), to: &data)
            appendBigEndian(UInt32(clamping: micros % 1_000_000), to: &data)
            data.append(typeByte(packet.kind))
            data.append(contentsOf: packet.payload)
        }
        return data
    }

    // MARK: Rohdaten

    /// Zugriff auf die Datei ohne Kopie; alle Lesezugriffe setzen eine vorherige Längenprüfung voraus.
    private struct Source {
        let raw: UnsafeRawBufferPointer

        var count: Int { raw.count }

        func startsWith(_ prefix: [UInt8]) -> Bool {
            guard count >= prefix.count else { return false }
            for index in 0 ..< prefix.count where raw[index] != prefix[index] { return false }
            return true
        }

        func u32(_ offset: Int, bigEndian: Bool) -> UInt32 {
            let a = UInt32(raw[offset])
            let b = UInt32(raw[offset + 1])
            let c = UInt32(raw[offset + 2])
            let d = UInt32(raw[offset + 3])
            if bigEndian {
                let high: UInt32 = (a << 24) | (b << 16)
                let low: UInt32 = (c << 8) | d
                return high | low
            }
            let high: UInt32 = (d << 24) | (c << 16)
            let low: UInt32 = (b << 8) | a
            return high | low
        }

        func bytes(_ start: Int, _ end: Int) -> [UInt8] {
            guard start < end else { return [] }
            return [UInt8](UnsafeRawBufferPointer(rebasing: raw[start ..< end]))
        }
    }

    // MARK: PacketLogger

    // Länge (zählt alles nach sich selbst), Sekunden, Mikrosekunden, Typ
    private static let packetLoggerHeader = 13

    private static func hasValidHeader(_ source: Source, at offset: Int, bigEndian: Bool) -> Bool {
        let length = source.u32(offset, bigEndian: bigEndian)
        let micros = source.u32(offset + 8, bigEndian: bigEndian)
        return length >= 9 && length < 0x20000 && micros < 1_000_000
    }

    private static func isPacketLogger(_ source: Source, bigEndian: Bool) -> Bool {
        guard source.count >= packetLoggerHeader,
              hasValidHeader(source, at: 0, bigEndian: bigEndian) else { return false }
        let type = source.raw[12]
        guard type <= 0x0F || type >= 0xF0 else { return false }
        // Auch der zweite Eintrag muss passen, sonst gälten beliebige Dateien mit kleinen Zahlen als Treffer
        let next = 4 + Int(source.u32(0, bigEndian: bigEndian))
        guard next + packetLoggerHeader <= source.count else { return true }
        return hasValidHeader(source, at: next, bigEndian: bigEndian)
    }

    private static func readPacketLogger(_ source: Source, bigEndian: Bool) -> [LoggedPacket] {
        var packets: [LoggedPacket] = []
        packets.reserveCapacity(source.count / 64)
        var offset = 0
        while offset + packetLoggerHeader <= source.count {
            let length = Int(source.u32(offset, bigEndian: bigEndian))
            let end = offset + 4 + length
            guard length >= 9, end <= source.count else { break }
            let seconds = Double(source.u32(offset + 4, bigEndian: bigEndian))
            let micros = Double(source.u32(offset + 8, bigEndian: bigEndian))
            let time = Date(timeIntervalSince1970: seconds + micros / 1_000_000)
            let kind = packetKind(forType: source.raw[offset + 12])
            let payload = source.bytes(offset + packetLoggerHeader, end)
            packets.append(LoggedPacket(id: packets.count, time: time, kind: kind, payload: payload))
            offset = end
        }
        return packets
    }

    private static let noteTypes: [UInt8: String] = [
        0xF7: "Syslog", 0xF8: "Kernel", 0xF9: "Kernel Debug", 0xFA: "Error",
        0xFB: "Power", 0xFC: "Note", 0xFD: "Config", 0xFE: "New Controller",
    ]

    private static func packetKind(forType type: UInt8) -> PacketKind {
        switch type {
        case 0x00: return .command
        case 0x01: return .event
        case 0x02: return .aclSent
        case 0x03: return .aclReceived
        case 0x08: return .scoSent
        case 0x09: return .scoReceived
        case 0x0C: return .isoSent
        case 0x0D: return .isoReceived
        default:
            if let name = noteTypes[type] { return .note(name) }
            return .other(type)
        }
    }

    private static func typeByte(_ kind: PacketKind) -> UInt8 {
        switch kind {
        case .command: return 0x00
        case .event: return 0x01
        case .aclSent: return 0x02
        case .aclReceived: return 0x03
        case .scoSent: return 0x08
        case .scoReceived: return 0x09
        case .isoSent: return 0x0C
        case .isoReceived: return 0x0D
        case .other(let type): return type
        case .note(let name):
            for (type, title) in noteTypes where title == name { return type }
            return 0xFC
        }
    }

    private static func clampedMicroseconds(_ time: Date) -> Int64 {
        let micros = (time.timeIntervalSince1970 * 1_000_000).rounded()
        guard micros.isFinite, micros > 0 else { return 0 }
        let limit: Double = 4_294_967_295_999_999
        return Int64(min(micros, limit))
    }

    private static func appendBigEndian(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(truncatingIfNeeded: value >> 24))
        data.append(UInt8(truncatingIfNeeded: value >> 16))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
        data.append(UInt8(truncatingIfNeeded: value))
    }

    // MARK: btsnoop

    private static let snoopMagic: [UInt8] = [0x62, 0x74, 0x73, 0x6E, 0x6F, 0x6F, 0x70, 0x00]

    // 1.1.1970 in Mikrosekunden seit dem Jahr 0
    private static let snoopEpoch: Int64 = 0x00DC_DDB3_0F2F_8000

    private static func readSnoop(_ source: Source) throws -> [LoggedPacket] {
        guard source.count >= 16 else { return [] }
        let version = source.u32(8, bigEndian: true)
        guard version == 1 else { throw PacketLogError.unsupportedVersion(version) }
        let datalink = source.u32(12, bigEndian: true)
        guard datalink == 1001 || datalink == 1002 || datalink == 2001 else {
            throw PacketLogError.unsupportedDatalink(datalink)
        }

        var packets: [LoggedPacket] = []
        packets.reserveCapacity(source.count / 64)
        var offset = 16
        while offset + 24 <= source.count {
            let length = Int(source.u32(offset + 4, bigEndian: true))
            let flags = source.u32(offset + 8, bigEndian: true)
            let high = UInt64(source.u32(offset + 16, bigEndian: true))
            let low = UInt64(source.u32(offset + 20, bigEndian: true))
            var start = offset + 24
            let end = start + length
            guard end <= source.count else { break }
            let stamp = Int64(bitPattern: (high << 32) | low) &- snoopEpoch
            let time = Date(timeIntervalSince1970: Double(stamp) / 1_000_000)

            let kind: PacketKind
            switch datalink {
            case 1002:
                if start < end {
                    kind = h4Kind(source.raw[start], received: flags & 1 != 0)
                    start += 1
                } else {
                    kind = .other(0)
                }
            case 2001:
                kind = monitorKind(flags & 0xFFFF)
            default:
                // Bit 0: Richtung, Bit 1: Command/Event statt Daten
                switch flags & 3 {
                case 0: kind = .aclSent
                case 1: kind = .aclReceived
                case 2: kind = .command
                default: kind = .event
                }
            }
            let payload = source.bytes(start, end)
            packets.append(LoggedPacket(id: packets.count, time: time, kind: kind, payload: payload))
            offset = end
        }
        return packets
    }

    private static func h4Kind(_ type: UInt8, received: Bool) -> PacketKind {
        switch type {
        case 1: return .command
        case 2: return received ? .aclReceived : .aclSent
        case 3: return received ? .scoReceived : .scoSent
        case 4: return .event
        case 5: return received ? .isoReceived : .isoSent
        default: return .other(type)
        }
    }

    // Aufzeichnungen von btmon (Linux)
    private static func monitorKind(_ code: UInt32) -> PacketKind {
        switch code {
        case 0: return .note("New Controller")
        case 2: return .command
        case 3: return .event
        case 4: return .aclSent
        case 5: return .aclReceived
        case 6: return .scoSent
        case 7: return .scoReceived
        case 12, 13: return .note("Note")
        case 18: return .isoSent
        case 19: return .isoReceived
        default: return .other(UInt8(truncatingIfNeeded: code))
        }
    }
}
