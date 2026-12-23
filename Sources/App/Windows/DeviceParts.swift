import AppKit
import BluetoothKit
import IOBluetooth

/// Die 64 LMP-Merkmale in vier Spalten. Vorhandene sind schwarz, fehlende grau.
final class FeatureGrid: NSView {
    private var labels: [NSTextField] = []

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 620, height: 250))
        for (index, name) in LMPFeatures.names.enumerated() {
            let column = index / 16, row = index % 16
            labels.append(label(name, [8.0, 132, 280, 420][column], 234 - CGFloat(row) * 15, [122.0, 146, 138, 200][column], 13, size: 10, color: .tertiaryLabelColor))
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var bytes: [UInt8]? {
        didSet {
            for (index, label) in labels.enumerated() {
                let isSet = bytes.map { LMPFeatures.isSet(index, in: $0) } ?? false
                label.textColor = isSet ? .labelColor : .quaternaryLabelColor
                label.toolTip = bytes == nil ? nil : isSet ? tr("Wird unterstützt") : tr("Wird nicht unterstützt")
            }
        }
    }
}

/// Seite „Class Of Device“: Dienste, Haupt- und Unterklasse
final class ClassOfDeviceView: NSView {
    private static let bits: [(String, Int, CGFloat, CGFloat)] = [
        ("Limited Discoverable", 13, 46, 60), ("LE Audio", 14, 46, 40), ("Reserved 2", 15, 46, 20), ("Positioning", 16, 46, 0),
        ("Networking", 17, 247, 60), ("Rendering", 18, 247, 40), ("Capturing", 19, 247, 20), ("Object Transfer", 20, 247, 0),
        ("Audio", 21, 432, 60), ("Telephony", 22, 432, 40), ("Information", 23, 432, 20),
    ]
    static let majors = [(0, "Miscellaneous"), (1, "Computer"), (2, "Phone"), (3, "LAN Access Point"), (4, "Audio"), (5, "Peripheral"),
                         (6, "Imaging"), (7, "Wearable"), (8, "Toy"), (9, "Health"), (0x1F, "Unclassified")]
    private var boxes: [(bit: Int, box: NSButton)] = []
    private var major = NSPopUpButton(), minor = NSPopUpButton(), field = NSTextField()

    init(editable: Bool) {
        super.init(frame: NSRect(x: 0, y: 0, width: 655, height: 300))
        label("Service Class (Major)", 35, 270, 160, bold: true)
        line(200, 276, 400)
        for (title, bit, x, y) in Self.bits {
            let box = checkbox(title, x, 180 + y, 170) { [weak self] in self?.changed() }
            box.isEnabled = editable
            boxes.append((bit, box))
        }
        label("Class of Device", 35, 140, 120, bold: true)
        line(160, 146, 440)
        label("Major:", 49, 109, 50)
        major = popup(Self.majors.map { String(format: "(0x%02X) %@", $0.0, $0.1) }, 100, 103, 275) { [weak self] in
            self?.fillMinor(0)
            self?.changed()
        }
        label("Minor:", 49, 80, 50)
        minor = popup([], 100, 74, 275) { [weak self] in self?.changed() }
        major.isEnabled = editable
        minor.isEnabled = editable
        label("Composite Class Of Device Value:", 49, 40, 225)
        label("0x", 278, 40, 21)
        field = field("000000", 299, 37, 90) { [weak self] in
            guard let self, let value = UInt32(self.field.stringValue, radix: 16) else { return }
            self.value = value
        }
        field.isEditable = editable
        value = 0
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var value: UInt32 = 0 { didSet { value &= 0xFFFFFF; show() } }

    private func show() {
        for (bit, box) in boxes { box.isOn = value & (1 << UInt32(bit)) != 0 }
        let class_ = Int(value >> 8 & 0x1F)
        major.selectItem(at: Self.majors.firstIndex { $0.0 == class_ } ?? 0)
        fillMinor(Int(value >> 2 & 0x3F))
        field.stringValue = String(format: "%06X", value)
    }

    private func fillMinor(_ selected: Int) {
        minor.removeAllItems()
        let class_ = UInt32(Self.majors[max(0, major.indexOfSelectedItem)].0)
        for code in 0 ..< 64 {
            let name = ClassOfDevice(class_ << 8 | UInt32(code) << 2).minorDevice
            // Reservierte Werte nur zeigen, wenn das Gerät einen davon meldet.
            guard code == selected || code == 0 || !(name.isEmpty || name.hasPrefix("Reserved")) else { continue }
            let item = NSMenuItem(title: String(format: "(0x%02X) %@", code, name.isEmpty ? "Unclassified" : name), action: nil, keyEquivalent: "")
            item.tag = code
            minor.menu?.addItem(item)
        }
        minor.selectItem(withTag: selected)
    }

    private func changed() {
        var new = UInt32(Self.majors[max(0, major.indexOfSelectedItem)].0) << 8 | UInt32(max(0, minor.selectedTag())) << 2
        for (bit, box) in boxes where box.isOn { new |= 1 << UInt32(bit) }
        value = new
    }
}

/// Diensteinträge (SDP) als eingerückter Text
enum ServiceText {
    static func text(_ records: [IOBluetoothSDPServiceRecord]) -> String {
        records.enumerated().map { index, record in
            let name = (record.getServiceName() as String?) ?? tr("ohne Namen")
            var lines = ["Service \(index + 1): \(name)"]
            var channel: BluetoothRFCOMMChannelID = 0
            if record.getRFCOMMChannelID(&channel) == kIOReturnSuccess { lines.append("    RFCOMM Channel: \(channel)") }
            var psm: BluetoothL2CAPPSM = 0
            if record.getL2CAPPSM(&psm) == kIOReturnSuccess { lines.append("    L2CAP PSM: " + String(format: "0x%04X", psm)) }
            let attributes = (record.attributes as? [NSNumber: IOBluetoothSDPDataElement]) ?? [:]
            for (id, element) in attributes.sorted(by: { $0.key.intValue < $1.key.intValue }) {
                let number = id.uint16Value
                lines.append(String(format: "    0x%04X ", number) + (AssignedNumbers.sdpAttribute(number) ?? tr("Unbekanntes Attribut")) + ":")
                lines += element_(element, "        ", 0)
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func element_(_ element: IOBluetoothSDPDataElement, _ indent: String, _ depth: Int) -> [String] {
        // Die Angaben kommen vom fremden Gerät, die Tiefe ist deshalb begrenzt.
        guard depth < 16 else { return [indent + "…"] }
        switch element.getTypeDescriptor() {
        case 0: return [indent + "nil"]
        case 1: return [indent + "uint " + number(element)]
        case 2: return [indent + "int " + ((element.getNumberValue() as NSNumber?)?.stringValue ?? "?")]
        case 3:
            guard let data = element.getUUIDValue() as Data? else { return [indent + "uuid ?"] }
            let uuid = BluetoothUUID(bigEndian: [UInt8](data))
            return [indent + "uuid " + (uuid?.description ?? Hex.string([UInt8](data)))]
        case 4, 8: return [indent + "\"" + ((element.getStringValue() as String?) ?? "") + "\""]
        case 5: return [indent + "bool " + ((element.getNumberValue() as NSNumber?)?.boolValue == true ? "true" : "false")]
        case 6, 7:
            let children = (element.getArrayValue() as? [IOBluetoothSDPDataElement]) ?? []
            return [indent + (element.getTypeDescriptor() == 6 ? "sequence {" : "alternative {")]
                + children.flatMap { element_($0, indent + "    ", depth + 1) } + [indent + "}"]
        default: return [indent + "?"]
        }
    }

    private static func number(_ element: IOBluetoothSDPDataElement) -> String {
        guard let value = element.getNumberValue() as NSNumber? else {
            return ((element.getDataValue() as Data?).map { Hex.string([UInt8]($0)) }) ?? "?"
        }
        return "\(value.uint64Value) (0x" + String(value.uint64Value, radix: 16, uppercase: true) + ")"
    }
}

/// Hersteller des Funkbausteins. nil, wenn macOS nur einen Platzhalter liefert.
func manufacturerName(_ id: UInt16, lmp: UInt8) -> String? { AssignedNumbers.manufacturer(id, lmp: lmp).map(manufacturerName) }
func manufacturerName(_ id: UInt16) -> String { AssignedNumbers.company(id) ?? String(format: "0x%04X", id) }
func versionName(_ version: UInt8) -> String { (AssignedNumbers.lmpVersion(version) ?? "?") + String(format: " (0x%X)", version) }
