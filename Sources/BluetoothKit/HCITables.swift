import Foundation

/// Beschreibung eines Parameters aus `HCITableText`.
struct HCIParameter {
    enum Kind: Equatable {
        case handle, address, status, reason, classOfDevice, company, version
        case unsigned(Int)
        case hex(Int)
        case signed(Int)
        case dBm
        case time(unit: Int, size: Int)
        case bytes(Int?)
        case text(Int?)
        case advertising(hasLength: Bool)
        case lmpFeatures
        case leFeatures
        case padding
        case repeatByCount
        case repeatByBits
        case repeatEnd
    }

    let kind: Kind
    let name: String
    let enumeration: String?
    let inTitle: Bool

    static func parse(_ text: String) -> HCIParameter? {
        switch text {
        case "[": return marker(.repeatByCount)
        case "<": return marker(.repeatByBits)
        case "]": return marker(.repeatEnd)
        case "p": return marker(.padding)
        default: break
        }
        guard let space = text.firstIndex(of: " ") else { return nil }
        var type = String(text[text.startIndex ..< space])
        let name = String(text[text.index(after: space)...])
        var inTitle = false
        if type.hasSuffix("!") {
            type.removeLast()
            inTitle = true
        }
        var enumeration: String?
        if let colon = type.firstIndex(of: ":") {
            enumeration = String(type[type.index(after: colon)...])
            type = String(type[type.startIndex ..< colon])
        }
        guard let kind = parseKind(type, enumeration) else { return nil }
        return HCIParameter(kind: kind, name: name, enumeration: enumeration, inTitle: inTitle)
    }

    private static func marker(_ kind: Kind) -> HCIParameter {
        HCIParameter(kind: kind, name: "", enumeration: nil, inTitle: false)
    }

    private static func parseKind(_ type: String, _ enumeration: String?) -> Kind? {
        switch type {
        case "h": return .handle
        case "a": return .address
        case "s": return .status
        case "r": return .reason
        case "c": return .classOfDevice
        case "v": return .company
        case "V": return .version
        case "d1": return .dBm
        case "D": return .advertising(hasLength: false)
        case "D1": return .advertising(hasLength: true)
        case "F": return enumeration == "le" ? .leFeatures : .lmpFeatures
        case "b": return .bytes(nil)
        case "n": return .text(nil)
        default: break
        }
        guard let first = type.first else { return nil }
        let rest = String(type.dropFirst())
        if first == "t" {
            let parts = rest.split(separator: "/")
            guard parts.count == 2, let unit = Int(parts[0]), let size = Int(parts[1]) else { return nil }
            return .time(unit: unit, size: size)
        }
        guard let size = Int(rest), size > 0 else { return nil }
        switch first {
        case "u": return .unsigned(size)
        case "x": return .hex(size)
        case "i": return .signed(size)
        case "b": return .bytes(size)
        case "n": return .text(size)
        default: return nil
        }
    }
}

struct HCICommandInfo {
    let name: String
    let parameters: [HCIParameter]
    let results: [HCIParameter]
}

struct HCIEventInfo {
    let name: String
    let parameters: [HCIParameter]
}

enum HCITables {
    static let commands: [UInt16: HCICommandInfo] = loadCommands()
    static let events: [UInt16: HCIEventInfo] = loadEvents(HCITableText.events)
    static let leEvents: [UInt16: HCIEventInfo] = loadEvents(HCITableText.leEvents)
    static let enumerations: [String: [UInt64: String]] = loadEnumerations()

    /// Auch Herstellerbefehle melden zuerst einen Status.
    static let vendorResults: [HCIParameter] = parameters("s Status;b Return Parameters") ?? []

    static func commandName(_ opcode: UInt16) -> String {
        if let info = commands[opcode] { return info.name }
        if opcode >> 10 == 0x3F { return "Vendor Specific Command" }
        return "Unknown Command"
    }

    /// Kurzform wie in PacketLogger: [1405]
    static func opcodeTag(_ opcode: UInt16) -> String { String(format: "[%04X]", Int(opcode)) }

    /// Nil bei einem Schreibfehler in der Tabelle; die Tests prüfen, dass das nicht vorkommt.
    static func parameters(_ text: String) -> [HCIParameter]? {
        var result: [HCIParameter] = []
        for part in text.split(separator: ";") {
            guard let parameter = HCIParameter.parse(String(part)) else { return nil }
            result.append(parameter)
        }
        return result
    }

    static func rows(_ text: String) -> [[String]] {
        var result: [[String]] = []
        for line in text.split(separator: "\n") {
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            result.append(columns.map { String($0) })
        }
        return result
    }

    private static func loadCommands() -> [UInt16: HCICommandInfo] {
        var result: [UInt16: HCICommandInfo] = [:]
        let statusOnly: [HCIParameter] = parameters("s Status") ?? []
        for row in rows(HCITableText.commands) {
            guard row.count >= 2, let opcode = UInt16(row[0], radix: 16) else { continue }
            let input: [HCIParameter] = row.count > 2 ? parameters(row[2]) ?? [] : []
            let output: [HCIParameter] = row.count > 3 ? parameters(row[3]) ?? [] : statusOnly
            result[opcode] = HCICommandInfo(name: row[1], parameters: input, results: output)
        }
        return result
    }

    private static func loadEvents(_ text: String) -> [UInt16: HCIEventInfo] {
        var result: [UInt16: HCIEventInfo] = [:]
        for row in rows(text) {
            guard row.count >= 2, let code = UInt16(row[0], radix: 16) else { continue }
            let input: [HCIParameter] = row.count > 2 ? parameters(row[2]) ?? [] : []
            result[code] = HCIEventInfo(name: row[1], parameters: input)
        }
        return result
    }

    private static func loadEnumerations() -> [String: [UInt64: String]] {
        var result: [String: [UInt64: String]] = [:]
        for row in rows(HCITableText.enumerations) where row.count == 2 {
            var values: [UInt64: String] = [:]
            for part in row[1].split(separator: "|") {
                guard let equals = part.firstIndex(of: "=") else { continue }
                let key: Substring = part[part.startIndex ..< equals]
                guard let number = UInt64(key, radix: 16) else { continue }
                values[number] = String(part[part.index(after: equals)...])
            }
            result[row[0]] = values
        }
        return result
    }

    // MARK: Feature-Bits

    static let lmpFeatures: [Int: String] = loadFeatures(lmpFeatureText)
    static let leFeatures: [Int: String] = loadFeatures(leFeatureText)

    private static func loadFeatures(_ text: String) -> [Int: String] {
        var result: [Int: String] = [:]
        for row in rows(text) where row.count == 2 {
            if let bit = Int(row[0]) { result[bit] = row[1] }
        }
        return result
    }

    private static let lmpFeatureText: String = #"""
    0	3-slot packets
    1	5-slot packets
    2	Encryption
    3	Slot offset
    4	Timing accuracy
    5	Role switch
    6	Hold mode
    7	Sniff mode
    9	Power control requests
    10	Channel quality driven data rate
    11	SCO link
    12	HV2 packets
    13	HV3 packets
    14	u-law log synchronous data
    15	A-law log synchronous data
    16	CVSD synchronous data
    17	Paging parameter negotiation
    18	Power control
    19	Transparent synchronous data
    20	Flow control lag (least significant bit)
    21	Flow control lag (middle bit)
    22	Flow control lag (most significant bit)
    23	Broadcast encryption
    25	Enhanced Data Rate ACL 2 Mb/s mode
    26	Enhanced Data Rate ACL 3 Mb/s mode
    27	Enhanced inquiry scan
    28	Interlaced inquiry scan
    29	Interlaced page scan
    30	RSSI with inquiry results
    31	Extended SCO link (EV3 packets)
    32	EV4 packets
    33	EV5 packets
    35	AFH capable Peripheral
    36	AFH classification Peripheral
    37	BR/EDR Not Supported
    38	LE Supported (Controller)
    39	3-slot Enhanced Data Rate ACL packets
    40	5-slot Enhanced Data Rate ACL packets
    41	Sniff subrating
    42	Pause encryption
    43	AFH capable Central
    44	AFH classification Central
    45	Enhanced Data Rate eSCO 2 Mb/s mode
    46	Enhanced Data Rate eSCO 3 Mb/s mode
    47	3-slot Enhanced Data Rate eSCO packets
    48	Extended Inquiry Response
    49	Simultaneous LE and BR/EDR to Same Device Capable (Controller)
    51	Secure Simple Pairing (Controller Support)
    52	Encapsulated PDU
    53	Erroneous Data Reporting
    54	Non-flushable Packet Boundary Flag
    56	HCI_Link_Supervision_Timeout_Changed event
    57	Variable Inquiry TX Power Level
    58	Enhanced Power Control
    63	Extended features
    """#

    private static let leFeatureText: String = #"""
    0	LE Encryption
    1	Connection Parameters Request Procedure
    2	Extended Reject Indication
    3	Peripheral-initiated Features Exchange
    4	LE Ping
    5	LE Data Packet Length Extension
    6	LL Privacy
    7	Extended Scanning Filter Policies
    8	LE 2M PHY
    9	Stable Modulation Index - Transmitter
    10	Stable Modulation Index - Receiver
    11	LE Coded PHY
    12	LE Extended Advertising
    13	LE Periodic Advertising
    14	Channel Selection Algorithm #2
    15	LE Power Class 1
    16	Minimum Number of Used Channels Procedure
    17	Connection CTE Request
    18	Connection CTE Response
    19	Connectionless CTE Transmitter
    20	Connectionless CTE Receiver
    21	Antenna Switching During CTE Transmission (AoD)
    22	Antenna Switching During CTE Reception (AoA)
    23	Receiving Constant Tone Extensions
    24	Periodic Advertising Sync Transfer - Sender
    25	Periodic Advertising Sync Transfer - Recipient
    26	Sleep Clock Accuracy Updates
    27	Remote Public Key Validation
    28	Connected Isochronous Stream - Central
    29	Connected Isochronous Stream - Peripheral
    30	Isochronous Broadcaster
    31	Synchronized Receiver
    32	Connected Isochronous Stream (Host Support)
    33	LE Power Control Request
    34	LE Power Control Request
    35	LE Path Loss Monitoring
    36	Periodic Advertising ADI Support
    37	Connection Subrating
    38	Connection Subrating (Host Support)
    39	Channel Classification
    40	Advertising Coding Selection
    41	Advertising Coding Selection (Host Support)
    43	Periodic Advertising with Responses - Advertiser
    44	Periodic Advertising with Responses - Scanner
    """#
}

/// Liest die Parameter eines Commands oder Events anhand der Tabelle.
struct HCIParameterReader {
    private var reader: FieldReader
    private var lastNumber: UInt64 = 0
    /// Teile für die Titelzeile
    private(set) var highlights: [String] = []
    private(set) var handle: UInt16?
    private(set) var address: DeviceAddress?
    private(set) var status: UInt8?

    init(_ bytes: [UInt8]) { reader = FieldReader(bytes) }

    var isTruncated: Bool { reader.isTruncated }

    mutating func run(_ parameters: [HCIParameter]) -> [DecodedField] {
        var index = 0
        while index < parameters.count {
            let parameter = parameters[index]
            switch parameter.kind {
            case .repeatByCount, .repeatByBits:
                var end = index + 1
                while end < parameters.count && parameters[end].kind != .repeatEnd { end += 1 }
                let body: [HCIParameter] = Array(parameters[(index + 1) ..< end])
                let byBits = parameter.kind == .repeatByBits
                let count = byBits ? lastNumber.nonzeroBitCount : Int(min(lastNumber, 255))
                repeatBody(body, count: count)
                index = end + 1
            default:
                read(parameter)
                index += 1
            }
        }
        // Nach einem Fehler lassen Controller die übrigen Rückgabewerte weg
        if reader.isTruncated, let status = status, status != 0 { return reader.fields }
        return reader.finish()
    }

    private mutating func repeatBody(_ body: [HCIParameter], count: Int) {
        guard count > 0 else { return }
        for number in 1 ... count {
            if reader.remaining == 0 {
                // Löst die Kennzeichnung als abgeschnitten aus
                _ = reader.rawU8()
                return
            }
            if body.count == 1 || count == 1 {
                for parameter in body { read(parameter) }
                continue
            }
            let start = reader.fields.count
            for parameter in body { read(parameter) }
            reader.group(from: start, name: "[\(number)]")
        }
    }

    private mutating func highlight(_ parameter: HCIParameter, _ text: String) {
        // Mehr als acht Teile machen die Zeile unlesbar
        if parameter.inTitle && highlights.count < 8 { highlights.append(parameter.name + ": " + text) }
    }

    private mutating func number(_ size: Int) -> UInt64? {
        guard let bytes = reader.rawBytes(size) else { return nil }
        var value: UInt64 = 0
        for byte in bytes.reversed() { value = (value << 8) | UInt64(byte) }
        return value
    }

    private mutating func show(_ parameter: HCIParameter, _ text: String) {
        reader.add(parameter.name, text)
        highlight(parameter, text)
    }

    private mutating func read(_ parameter: HCIParameter) {
        switch parameter.kind {
        case .handle:
            guard let raw = reader.rawU16() else { return }
            let value = raw & 0x0FFF
            if handle == nil { handle = value }
            reader.add(parameter.name, FieldText.hex16(value))
        case .address:
            guard let value = reader.address(parameter.name) else { return }
            if address == nil { address = value }
        case .status:
            guard let value = reader.u8(parameter.name, FieldText.error) else { return }
            if status == nil { status = value }
        case .reason:
            guard let value = reader.rawU8() else { return }
            show(parameter, FieldText.error(value))
        case .classOfDevice:
            guard let value = number(3) else { return }
            readClass(parameter, UInt32(truncatingIfNeeded: value))
        case .company:
            guard let value = reader.rawU16() else { return }
            show(parameter, FieldText.company(value))
        case .version:
            guard let value = reader.rawU8() else { return }
            let name = AssignedNumbers.hciVersion(value) ?? "Unknown"
            show(parameter, "Bluetooth " + name + " (" + FieldText.hex8(value) + ")")
        case .unsigned(let size), .hex(let size):
            guard let value = number(size) else { return }
            lastNumber = value
            let isHex = parameter.kind == .hex(size)
            show(parameter, numberText(parameter, value, size: size, isHex: isHex))
        case .signed(let size):
            guard let value = number(size) else { return }
            let signed = size == 1 ? Int(Int8(truncatingIfNeeded: value)) : Int(Int16(truncatingIfNeeded: value))
            show(parameter, String(signed))
        case .dBm:
            guard let raw = reader.rawU8() else { return }
            show(parameter, "\(Int8(bitPattern: raw)) dBm")
        case .time(let unit, let size):
            guard let value = number(size) else { return }
            show(parameter, FieldText.duration(value, unit: unit))
        case .bytes(let count):
            if let count = count {
                reader.bytes(parameter.name, count)
            } else {
                reader.remainder(parameter.name)
            }
        case .text(let count):
            guard let bytes = reader.rawBytes(count ?? reader.remaining) else { return }
            show(parameter, FieldText.string(bytes))
        case .advertising(let hasLength):
            readAdvertising(parameter, hasLength: hasLength)
        case .lmpFeatures:
            readFeatures(parameter, HCITables.lmpFeatures)
        case .leFeatures:
            readFeatures(parameter, HCITables.leFeatures)
        case .padding:
            _ = reader.rawRemainder()
        case .repeatByCount, .repeatByBits, .repeatEnd:
            break
        }
    }

    private func numberText(_ parameter: HCIParameter, _ value: UInt64, size: Int, isHex: Bool) -> String {
        let plain = isHex ? FieldText.hex(value, bytes: size) : String(value)
        guard let key = parameter.enumeration, let values = HCITables.enumerations[key] else { return plain }
        guard let name = values[value] else { return "Unknown (" + FieldText.hex(value, bytes: size) + ")" }
        return name + " (" + FieldText.hex(value, bytes: size) + ")"
    }

    private mutating func readClass(_ parameter: HCIParameter, _ value: UInt32) {
        let device = ClassOfDevice(value)
        var children: [DecodedField] = []
        children.append(DecodedField(name: "Major Device Class", value: device.majorDevice))
        children.append(DecodedField(name: "Minor Device Class", value: device.minorDevice))
        children.append(DecodedField(name: "Services", value: device.services.joined(separator: ", ")))
        let text = FieldText.hex(UInt64(value), bytes: 3)
        reader.add(parameter.name, text, children)
        highlight(parameter, device.minorDevice.isEmpty ? device.majorDevice : device.majorDevice + ", " + device.minorDevice)
    }

    private mutating func readFeatures(_ parameter: HCIParameter, _ names: [Int: String]) {
        guard let bytes = reader.rawBytes(8) else { return }
        var children: [DecodedField] = []
        for bit in 0 ..< 64 {
            let mask = UInt8(1) << UInt8(bit % 8)
            guard bytes[bit / 8] & mask != 0 else { continue }
            children.append(DecodedField(name: "Bit \(bit)", value: names[bit] ?? "Reserved"))
        }
        reader.add(parameter.name, FieldText.raw(bytes), children)
    }

    private mutating func readAdvertising(_ parameter: HCIParameter, hasLength: Bool) {
        var count = reader.remaining
        if hasLength {
            guard let length = reader.rawU8() else { return }
            count = Int(length)
        }
        guard let bytes = reader.rawBytes(count) else { return }
        reader.add(parameter.name, FieldText.plural(bytes.count, "byte"), AdvertisingData.parse(bytes))
        if let name = AdvertisingData.localName(bytes), highlights.count < 8 { highlights.append("\"" + name + "\"") }
    }
}
