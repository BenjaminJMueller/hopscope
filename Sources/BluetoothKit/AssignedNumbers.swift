import Foundation

/// Namen zu den von der Bluetooth SIG vergebenen Nummern.
public enum AssignedNumbers {
    // MARK: Hersteller, UUIDs, Kanäle

    public static func company(_ id: UInt16) -> String? { companies[id] }

    /// SDP service classes, GATT services und die an Mitglieder vergebenen 16-Bit-UUIDs (0xFC00 und höher)
    public static func service16(_ uuid: UInt16) -> String? { services[uuid] ?? members[uuid] }
    public static func characteristic16(_ uuid: UInt16) -> String? { characteristics[uuid] }
    public static func descriptor16(_ uuid: UInt16) -> String? { descriptors[uuid] }
    public static func declaration16(_ uuid: UInt16) -> String? { declarations[uuid] }
    public static func protocol16(_ uuid: UInt16) -> String? { protocols[uuid] }

    /// Sucht in allen UUID-Listen. Die Nummernbereiche überschneiden sich nicht.
    public static func uuid16(_ uuid: UInt16) -> String? {
        if let name = service16(uuid) { return name }
        if let name = characteristic16(uuid) { return name }
        if let name = descriptor16(uuid) { return name }
        if let name = declaration16(uuid) { return name }
        return protocol16(uuid)
    }

    public static func psm(_ psm: UInt16) -> String? { psms[psm] }
    public static func sdpAttribute(_ id: UInt16) -> String? { sdpAttributes[id] ?? extraAttributes[id] }
    public static func adType(_ type: UInt8) -> String? { adTypes[UInt16(type)] }

    /// GAP appearance: die oberen 10 Bit sind die Kategorie, die unteren 6 die Unterkategorie.
    public static func appearance(_ value: UInt16) -> String? {
        guard let category = appearances[value & 0xFFC0] else { return nil }
        if value & 0x3F == 0 { return category }
        guard let detail = appearances[value] else { return category }
        return category + ": " + detail
    }

    // MARK: Fehler und Versionen

    public static func hciError(_ code: UInt8) -> String {
        hciErrors[code] ?? String(format: "Unknown Error 0x%02X", Int(code))
    }

    public static func attError(_ code: UInt8) -> String {
        if let name = attErrors[code] { return name }
        if code >= 0x80 && code <= 0x9F { return String(format: "Application Error 0x%02X", Int(code)) }
        return String(format: "Unknown Error 0x%02X", Int(code))
    }

    public static func hciVersion(_ version: UInt8) -> String? {
        let index = Int(version)
        return index < versions.count ? versions[index] : nil
    }

    /// HCI und LMP zählen die Versionen gleich.
    public static func lmpVersion(_ version: UInt8) -> String? { hciVersion(version) }

    private static let versions: [String] = [
        "1.0b", "1.1", "1.2", "2.0 + EDR", "2.1 + EDR", "3.0 + HS", "4.0", "4.1", "4.2",
        "5.0", "5.1", "5.2", "5.3", "5.4", "6.0", "6.1", "6.2", "6.3", "7.0",
    ]

    // MARK: Tabellen

    private static let companies: [UInt16: String] = parse(AssignedNumbersData.companies)
    private static let services: [UInt16: String] = parse(AssignedNumbersData.services)
    private static let members: [UInt16: String] = parse(AssignedNumbersData.members)
    private static let characteristics: [UInt16: String] = parse(AssignedNumbersData.characteristics)
    private static let descriptors: [UInt16: String] = parse(AssignedNumbersData.descriptors)
    private static let declarations: [UInt16: String] = parse(AssignedNumbersData.declarations)
    private static let protocols: [UInt16: String] = parse(AssignedNumbersData.protocols)
    private static let psms: [UInt16: String] = parse(AssignedNumbersData.psms)
    private static let sdpAttributes: [UInt16: String] = parse(AssignedNumbersData.sdpAttributes)
    private static let adTypes: [UInt16: String] = parse(AssignedNumbersData.adTypes)
    private static let appearances: [UInt16: String] = parse(AssignedNumbersData.appearances)
    private static let hciErrors: [UInt8: String] = parseBytes(hciErrorText)
    private static let attErrors: [UInt8: String] = parseBytes(attErrorText)

    // Diese Attribute gelten je Profil; hier stehen nur die geläufigen, die sich nicht widersprechen.
    private static let extraAttributes: [UInt16: String] = [
        0x0100: "ServiceName",
        0x0101: "ServiceDescription",
        0x0102: "ProviderName",
    ]

    static func parse(_ text: String) -> [UInt16: String] {
        var result: [UInt16: String] = [:]
        for line in text.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let key: Substring = line[line.startIndex ..< tab]
            guard let number = UInt16(key, radix: 16) else { continue }
            result[number] = String(line[line.index(after: tab)...])
        }
        return result
    }

    private static func parseBytes(_ text: String) -> [UInt8: String] {
        var result: [UInt8: String] = [:]
        for (key, name) in parse(text) where key <= 0xFF {
            result[UInt8(key)] = name
        }
        return result
    }

    private static let hciErrorText: String = #"""
    00	Success
    01	Unknown HCI Command
    02	Unknown Connection Identifier
    03	Hardware Failure
    04	Page Timeout
    05	Authentication Failure
    06	PIN or Key Missing
    07	Memory Capacity Exceeded
    08	Connection Timeout
    09	Connection Limit Exceeded
    0A	Synchronous Connection Limit To A Device Exceeded
    0B	Connection Already Exists
    0C	Command Disallowed
    0D	Connection Rejected due to Limited Resources
    0E	Connection Rejected due to Security Reasons
    0F	Connection Rejected due to Unacceptable BD_ADDR
    10	Connection Accept Timeout Exceeded
    11	Unsupported Feature or Parameter Value
    12	Invalid HCI Command Parameters
    13	Remote User Terminated Connection
    14	Remote Device Terminated Connection due to Low Resources
    15	Remote Device Terminated Connection due to Power Off
    16	Connection Terminated By Local Host
    17	Repeated Attempts
    18	Pairing Not Allowed
    19	Unknown LMP PDU
    1A	Unsupported Remote Feature
    1B	SCO Offset Rejected
    1C	SCO Interval Rejected
    1D	SCO Air Mode Rejected
    1E	Invalid LMP Parameters / Invalid LL Parameters
    1F	Unspecified Error
    20	Unsupported LMP Parameter Value / Unsupported LL Parameter Value
    21	Role Change Not Allowed
    22	LMP Response Timeout / LL Response Timeout
    23	LMP Error Transaction Collision / LL Procedure Collision
    24	LMP PDU Not Allowed
    25	Encryption Mode Not Acceptable
    26	Link Key cannot be Changed
    27	Requested QoS Not Supported
    28	Instant Passed
    29	Pairing With Unit Key Not Supported
    2A	Different Transaction Collision
    2C	QoS Unacceptable Parameter
    2D	QoS Rejected
    2E	Channel Classification Not Supported
    2F	Insufficient Security
    30	Parameter Out Of Mandatory Range
    32	Role Switch Pending
    34	Reserved Slot Violation
    35	Role Switch Failed
    36	Extended Inquiry Response Too Large
    37	Secure Simple Pairing Not Supported By Host
    38	Host Busy - Pairing
    39	Connection Rejected due to No Suitable Channel Found
    3A	Controller Busy
    3B	Unacceptable Connection Parameters
    3C	Advertising Timeout
    3D	Connection Terminated due to MIC Failure
    3E	Connection Failed to be Established / Synchronization Timeout
    3F	MAC Connection Failed
    40	Coarse Clock Adjustment Rejected but Will Try to Adjust Using Clock Dragging
    41	Type0 Submap Not Defined
    42	Unknown Advertising Identifier
    43	Limit Reached
    44	Operation Cancelled by Host
    45	Packet Too Long
    46	Too Late
    47	Too Early
    48	Insufficient Channels
    """#

    private static let attErrorText: String = #"""
    01	Invalid Handle
    02	Read Not Permitted
    03	Write Not Permitted
    04	Invalid PDU
    05	Insufficient Authentication
    06	Request Not Supported
    07	Invalid Offset
    08	Insufficient Authorization
    09	Prepare Queue Full
    0A	Attribute Not Found
    0B	Attribute Not Long
    0C	Encryption Key Size Too Short
    0D	Invalid Attribute Value Length
    0E	Unlikely Error
    0F	Insufficient Encryption
    10	Unsupported Group Type
    11	Insufficient Resources
    12	Database Out Of Sync
    13	Value Not Allowed
    FC	Write Request Rejected
    FD	Client Characteristic Configuration Descriptor Improperly Configured
    FE	Procedure Already in Progress
    FF	Out of Range
    """#
}

/// Class of Device (24 Bit): Dienste, Hauptklasse und Unterklasse.
public struct ClassOfDevice: Equatable, Sendable {
    public let rawValue: UInt32
    public let majorDevice: String
    public let minorDevice: String
    public let services: [String]

    public init(_ value: UInt32) {
        rawValue = value & 0x00FF_FFFF
        let major = Int((value >> 8) & 0x1F)
        let minor = Int((value >> 2) & 0x3F)
        majorDevice = ClassOfDevice.majorName(major)
        minorDevice = ClassOfDevice.minorName(major: major, minor: minor)
        var names: [String] = []
        for (bit, name) in ClassOfDevice.serviceBits where value & (UInt32(1) << UInt32(bit)) != 0 {
            names.append(name)
        }
        services = names
    }

    private static let serviceBits: [(Int, String)] = [
        (13, "Limited Discoverable Mode"), (14, "LE Audio"), (16, "Positioning"), (17, "Networking"),
        (18, "Rendering"), (19, "Capturing"), (20, "Object Transfer"), (21, "Audio"),
        (22, "Telephony"), (23, "Information"),
    ]

    private static let majorNames: [String] = [
        "Miscellaneous", "Computer", "Phone", "LAN/Network Access Point", "Audio/Video",
        "Peripheral", "Imaging", "Wearable", "Toy", "Health",
    ]

    private static func majorName(_ major: Int) -> String {
        if major == 31 { return "Uncategorized" }
        return major < majorNames.count ? majorNames[major] : "Reserved (\(major))"
    }

    private static let computer: [String] = [
        "Uncategorized", "Desktop Workstation", "Server-class Computer", "Laptop",
        "Handheld PC/PDA", "Palm-size PC/PDA", "Wearable Computer", "Tablet",
    ]
    private static let phone: [String] = [
        "Uncategorized", "Cellular", "Cordless", "Smartphone",
        "Wired Modem or Voice Gateway", "Common ISDN Access",
    ]
    private static let network: [String] = [
        "Fully available", "1% to 17% utilized", "17% to 33% utilized", "33% to 50% utilized",
        "50% to 67% utilized", "67% to 83% utilized", "83% to 99% utilized", "No service available",
    ]
    private static let audioVideo: [String] = [
        "Uncategorized", "Wearable Headset Device", "Hands-free Device", "Reserved", "Microphone",
        "Loudspeaker", "Headphones", "Portable Audio", "Car Audio", "Set-top box", "HiFi Audio Device",
        "VCR", "Video Camera", "Camcorder", "Video Monitor", "Video Display and Loudspeaker",
        "Video Conferencing", "Reserved", "Gaming/Toy", "Hearing Aid", "Glasses",
    ]
    private static let peripheral: [String] = [
        "Uncategorized", "Joystick", "Gamepad", "Remote Control", "Sensing Device", "Digitizer Tablet",
        "Card Reader", "Digital Pen", "Handheld Scanner", "Handheld Gestural Input Device",
    ]
    private static let wearable: [String] = [
        "Uncategorized", "Wristwatch", "Pager", "Jacket", "Helmet", "Glasses", "Pin",
    ]
    private static let toy: [String] = [
        "Uncategorized", "Robot", "Vehicle", "Doll/Action Figure", "Controller", "Game",
    ]
    private static let health: [String] = [
        "Undefined", "Blood Pressure Monitor", "Thermometer", "Weighing Scale", "Glucose Meter",
        "Pulse Oximeter", "Heart/Pulse Rate Monitor", "Health Data Display", "Step Counter",
        "Body Composition Analyzer", "Peak Flow Monitor", "Medication Monitor", "Knee Prosthesis",
        "Ankle Prosthesis", "Generic Health Manager", "Personal Mobility Device",
    ]

    private static func minorName(major: Int, minor: Int) -> String {
        switch major {
        case 1: return pick(computer, minor)
        case 2: return pick(phone, minor)
        case 3: return pick(network, minor >> 3)
        case 4: return pick(audioVideo, minor)
        case 5: return peripheralName(minor)
        case 6: return imagingName(minor)
        case 7: return pick(wearable, minor)
        case 8: return pick(toy, minor)
        case 9: return pick(health, minor)
        default: return minor == 0 ? "" : "Reserved (\(minor))"
        }
    }

    private static func pick(_ names: [String], _ index: Int) -> String {
        index < names.count ? names[index] : "Reserved (\(index))"
    }

    // Peripheral: zwei Bits für Tastatur und Zeigegerät, vier Bits für die Bauart
    private static func peripheralName(_ minor: Int) -> String {
        let kinds: [String] = ["", "Keyboard", "Pointing Device", "Combo Keyboard/Pointing Device"]
        let kind = kinds[(minor >> 4) & 3]
        let form = minor & 0x0F
        if kind.isEmpty { return pick(peripheral, form) }
        return form == 0 ? kind : kind + ", " + pick(peripheral, form)
    }

    // Imaging: jedes Bit steht für eine Fähigkeit, mehrere können gesetzt sein
    private static func imagingName(_ minor: Int) -> String {
        var names: [String] = []
        if minor & 0x04 != 0 { names.append("Display") }
        if minor & 0x08 != 0 { names.append("Camera") }
        if minor & 0x10 != 0 { names.append("Scanner") }
        if minor & 0x20 != 0 { names.append("Printer") }
        return names.isEmpty ? "Uncategorized" : names.joined(separator: ", ")
    }
}
