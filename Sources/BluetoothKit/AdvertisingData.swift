import Foundation

/// AD-Strukturen aus Advertising Data, Scan Response und Extended Inquiry Response.
public enum AdvertisingData {
    public static func parse(_ bytes: [UInt8]) -> [DecodedField] {
        var fields: [DecodedField] = []
        forEachStructure(bytes) { type, data, isTruncated in
            var field = decode(type: type, data: data)
            if isTruncated { field.children.append(DecodedField(name: "Malformed", value: "Structure is truncated")) }
            fields.append(field)
        }
        return fields
    }

    /// Vollständiger oder gekürzter Gerätename
    public static func localName(_ bytes: [UInt8]) -> String? {
        var name: String?
        forEachStructure(bytes) { type, data, _ in
            if type == 0x09 || (type == 0x08 && name == nil) { name = FieldText.string(data) }
        }
        return name
    }

    private static func forEachStructure(_ bytes: [UInt8], _ body: (UInt8, [UInt8], Bool) -> Void) {
        var reader = ByteReader(bytes)
        while let length = reader.u8() {
            // Länge 0: ab hier folgen nur noch Füllbytes
            if length == 0 { return }
            guard let type = reader.u8() else { return }
            let wanted = Int(length) - 1
            let available = min(wanted, reader.remaining)
            let data: [UInt8] = reader.take(available) ?? []
            body(type, data, available < wanted)
        }
    }

    private static func decode(type: UInt8, data: [UInt8]) -> DecodedField {
        let name = AssignedNumbers.adType(type) ?? "Unknown AD Type " + FieldText.hex8(type)
        switch type {
        case 0x01:
            return flags(name, data)
        case 0x02, 0x03, 0x14:
            return uuids(name, data, size: 2)
        case 0x04, 0x05, 0x1F:
            return uuids(name, data, size: 4)
        case 0x06, 0x07, 0x15:
            return uuids(name, data, size: 16)
        case 0x08, 0x09, 0x24, 0x30:
            return DecodedField(name: name, value: FieldText.string(data))
        case 0x0A:
            guard let level = data.first else { break }
            return DecodedField(name: name, value: "\(Int8(bitPattern: level)) dBm")
        case 0x0D:
            var reader = ByteReader(data)
            guard let value = reader.u24le() else { break }
            let device = ClassOfDevice(value)
            let text = device.majorDevice + ", " + device.minorDevice
            return DecodedField(name: name, value: FieldText.hex(UInt64(value), bytes: 3) + " " + text)
        case 0x12:
            var reader = FieldReader(data)
            reader.u16("Minimum") { FieldText.duration(UInt64($0), unit: 1250) }
            reader.u16("Maximum") { FieldText.duration(UInt64($0), unit: 1250) }
            return DecodedField(name: name, value: FieldText.raw(data), children: reader.finish())
        case 0x16:
            return serviceData(name, data, size: 2)
        case 0x20:
            return serviceData(name, data, size: 4)
        case 0x21:
            return serviceData(name, data, size: 16)
        case 0x19:
            var reader = ByteReader(data)
            guard let value = reader.u16le() else { break }
            return DecodedField(name: name, value: FieldText.named(value, AssignedNumbers.appearance(value)))
        case 0x1A:
            var reader = ByteReader(data)
            guard let value = reader.u16le() else { break }
            return DecodedField(name: name, value: FieldText.duration(UInt64(value), unit: 625))
        case 0xFF:
            return manufacturer(name, data)
        default:
            break
        }
        return DecodedField(name: name, value: FieldText.raw(data))
    }

    private static func flags(_ name: String, _ data: [UInt8]) -> DecodedField {
        guard let value = data.first else { return DecodedField(name: name) }
        let names: [String] = [
            "LE Limited Discoverable Mode", "LE General Discoverable Mode", "BR/EDR Not Supported",
            "Simultaneous LE and BR/EDR (Controller)", "Simultaneous LE and BR/EDR (Host)",
        ]
        var bits: [DecodedField] = []
        for (bit, text) in names.enumerated() where value & (UInt8(1) << UInt8(bit)) != 0 {
            bits.append(DecodedField(name: "Bit \(bit)", value: text))
        }
        return DecodedField(name: name, value: FieldText.hex8(value), children: bits)
    }

    private static func uuids(_ name: String, _ data: [UInt8], size: Int) -> DecodedField {
        var reader = ByteReader(data)
        var names: [String] = []
        while let part = reader.take(size) {
            if let uuid = BluetoothUUID(littleEndian: part) { names.append(uuid.description) }
        }
        return DecodedField(name: name, value: names.joined(separator: ", "))
    }

    private static func serviceData(_ name: String, _ data: [UInt8], size: Int) -> DecodedField {
        var reader = ByteReader(data)
        guard let part = reader.take(size), let uuid = BluetoothUUID(littleEndian: part) else {
            return DecodedField(name: name, value: FieldText.raw(data))
        }
        let payload = reader.rest
        var children: [DecodedField] = [DecodedField(name: "UUID", value: uuid.description)]
        if uuid.short == 0xFEAA, let beacon = eddystone(payload) {
            children.append(beacon)
        } else if !payload.isEmpty {
            children.append(DecodedField(name: "Data", value: FieldText.raw(payload)))
        }
        return DecodedField(name: name, value: uuid.description, children: children)
    }

    // MARK: Hersteller

    private static func manufacturer(_ name: String, _ data: [UInt8]) -> DecodedField {
        var reader = ByteReader(data)
        guard let id = reader.u16le() else { return DecodedField(name: name, value: FieldText.raw(data)) }
        let payload = reader.rest
        let company = FieldText.company(id)
        var children: [DecodedField] = [DecodedField(name: "Company", value: company)]
        if id == 0x004C {
            children += apple(payload)
        } else if !payload.isEmpty {
            children.append(DecodedField(name: "Data", value: FieldText.raw(payload)))
        }
        return DecodedField(name: name, value: company, children: children)
    }

    // Nicht von Apple dokumentiert, die Bezeichnungen stammen aus veröffentlichten Protokollanalysen
    private static let appleTypes: [UInt8: String] = [
        0x03: "AirPrint", 0x05: "AirDrop", 0x06: "HomeKit", 0x07: "Proximity Pairing", 0x08: "Hey Siri",
        0x09: "AirPlay Target", 0x0A: "AirPlay Source", 0x0B: "Magic Switch", 0x0C: "Handoff",
        0x0D: "Tethering Target Presence", 0x0E: "Tethering Source Presence", 0x0F: "Nearby Action",
        0x10: "Nearby Info", 0x12: "Find My",
    ]

    /// Apple reiht mehrere Nachrichten aus Typ, Länge und Inhalt aneinander.
    private static func apple(_ data: [UInt8]) -> [DecodedField] {
        var fields: [DecodedField] = []
        var reader = ByteReader(data)
        while let type = reader.u8() {
            guard let length = reader.u8(), let content = reader.take(Int(length)) else {
                fields.append(DecodedField(name: "Type " + FieldText.hex8(type), value: FieldText.raw(reader.rest)))
                return fields
            }
            if type == 0x02, let beacon = iBeacon(content) {
                fields.append(beacon)
            } else {
                let name = appleTypes[type] ?? "Type " + FieldText.hex8(type)
                fields.append(DecodedField(name: name, value: FieldText.raw(content)))
            }
        }
        return fields
    }

    private static func iBeacon(_ content: [UInt8]) -> DecodedField? {
        var reader = ByteReader(content)
        guard content.count == 21,
              let uuid = reader.take(16), let major = reader.u16be(), let minor = reader.u16be(),
              let power = reader.i8() else { return nil }
        let name = BluetoothUUID(bigEndian: uuid)?.description ?? FieldText.raw(uuid)
        let children: [DecodedField] = [
            DecodedField(name: "Proximity UUID", value: name),
            DecodedField(name: "Major", value: String(major)),
            DecodedField(name: "Minor", value: String(minor)),
            DecodedField(name: "Measured Power", value: "\(power) dBm"),
        ]
        return DecodedField(name: "iBeacon", value: "Major \(major), Minor \(minor)", children: children)
    }

    // MARK: Eddystone

    private static let urlSchemes: [String] = ["http://www.", "https://www.", "http://", "https://"]
    private static let urlEndings: [String] = [
        ".com/", ".org/", ".edu/", ".net/", ".info/", ".biz/", ".gov/",
        ".com", ".org", ".edu", ".net", ".info", ".biz", ".gov",
    ]

    private static func eddystone(_ data: [UInt8]) -> DecodedField? {
        var reader = ByteReader(data)
        guard let frame = reader.u8() else { return nil }
        var children: [DecodedField] = []
        switch frame {
        case 0x00:
            guard let power = reader.i8(), let space = reader.take(10), let instance = reader.take(6) else { return nil }
            children.append(DecodedField(name: "TX Power at 0 m", value: "\(power) dBm"))
            children.append(DecodedField(name: "Namespace", value: FieldText.raw(space, separator: "")))
            children.append(DecodedField(name: "Instance", value: FieldText.raw(instance, separator: "")))
            return DecodedField(name: "Eddystone-UID", value: FieldText.raw(space + instance, separator: ""), children: children)
        case 0x10:
            guard let power = reader.i8(), let scheme = reader.u8() else { return nil }
            var url = Int(scheme) < urlSchemes.count ? urlSchemes[Int(scheme)] : ""
            for byte in reader.rest {
                if Int(byte) < urlEndings.count {
                    url += urlEndings[Int(byte)]
                } else if byte > 0x20 && byte < 0x7F {
                    url.unicodeScalars.append(UnicodeScalar(byte))
                }
            }
            children.append(DecodedField(name: "TX Power at 0 m", value: "\(power) dBm"))
            children.append(DecodedField(name: "URL", value: url))
            return DecodedField(name: "Eddystone-URL", value: url, children: children)
        case 0x20:
            guard let version = reader.u8(), version == 0, let voltage = reader.u16be(), let whole = reader.i8(),
                  let fraction = reader.u8(), let count = reader.u32be(), let uptime = reader.u32be() else { return nil }
            let temperature = Double(whole) + Double(fraction) / 256
            children.append(DecodedField(name: "Battery Voltage", value: "\(voltage) mV"))
            children.append(DecodedField(name: "Temperature", value: String(format: "%.1f C", temperature)))
            children.append(DecodedField(name: "Advertising Count", value: String(count)))
            children.append(DecodedField(name: "Time Since Power-On", value: FieldText.trimmed(Double(uptime) / 10) + " s"))
            return DecodedField(name: "Eddystone-TLM", value: "\(voltage) mV", children: children)
        case 0x30:
            guard let power = reader.i8(), let id = reader.take(8) else { return nil }
            children.append(DecodedField(name: "TX Power at 0 m", value: "\(power) dBm"))
            children.append(DecodedField(name: "Ephemeral ID", value: FieldText.raw(id, separator: "")))
            return DecodedField(name: "Eddystone-EID", value: FieldText.raw(id, separator: ""), children: children)
        default:
            return nil
        }
    }
}
