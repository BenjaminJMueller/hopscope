import AppKit
import BluetoothKit
import IOBluetooth

/// „Verbindungstest“: zeigt, was dieses macOS zu bestehenden Verbindungen hergibt, und sucht nach
/// gültigen Verbindungsnummern (Handles) für die AFH-Karte. Der Test liest nur und verändert nichts.
final class ConnectionTestWindow: ExplorerWindow {
    private static let role = "BluetoothHCIRoleDiscovery:outCurrentRole:"
    /// Diese Nummer vergibt kein Controller. Meldet macOS dafür Erfolg, sagt Erfolg nichts aus.
    private static let invented: UInt16 = 0x0EFE
    private static let searched: ClosedRange<UInt16> = 1 ... 0x0200
    private static let timeLimit: TimeInterval = 15

    private var output = NSTextView()
    private var status: NSTextField?
    private var startButton: NSButton?
    private var copyButton: NSButton?
    private var lines: [String] = []
    private var names: [String] = []
    private var run = 0

    init() {
        super.init(tr("Verbindungstest"), 640, 440, resizable: true, name: "Connection Test")
        root.label(tr("Bitte Kopfhörer verbinden, Musik abspielen und den Test starten. Er liest nur und dauert bis zu einer Minute."), 16, 402, 608, 32, wraps: true, pin: .top)
        output = root.textArea(16, 48, 608, 346)
        startButton = root.button(tr("Test starten"), 12, 12, 130, pin: .bottomLeft) { [weak self] in self?.start() }
        copyButton = root.button(tr("Ergebnis kopieren"), 146, 12, 160, pin: .bottomLeft) { [weak self] in self?.copyResult() }
        copyButton?.isEnabled = false
        status = root.label("", 316, 18, 308, 16, size: 11, color: .secondaryLabelColor, pin: .bottom)
    }

    override func didOpen() {
        if Demo.isActive { output.string = "macOS 26\n\n" + tr("Gerät %d", 1) + "\n  connectionHandle: 0x000B" }
    }

    override func didClose() {
        run += 1
        startButton?.isEnabled = true
        status?.stringValue = ""
    }

    private func add(_ text: String) {
        lines.append(Redaction.clean(text, names: names))
        output.string = lines.joined(separator: "\n")
    }

    private func copyResult() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output.string, forType: .string)
        status?.stringValue = tr("Kopiert")
    }

    private func start() {
        guard !Demo.isActive else { return }
        run += 1
        lines = []
        startButton?.isEnabled = false
        copyButton?.isEnabled = false
        let devices = Monitor.connectedDevices()
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        // Auch Rechner- und Benutzername stehen manchmal im Protokoll.
        names = paired.map(\.title) + [Host.current().localizedName, NSFullUserName(), NSUserName()].compactMap { $0 }
        add("macOS " + ProcessInfo.processInfo.operatingSystemVersionString)
        add(tr("Verbundene Geräte: %d", devices.count))
        for (index, device) in devices.enumerated() { describe(device, index + 1) }

        let hci = HCI.shared
        add("\n" + tr("Gegenprobe mit erfundener Nummer 0x%04X", Int(Self.invented)))
        let control = hci.rawByte(Self.role, Self.invented)
        let controlMap = hci.rawAFHMap(Self.invented)
        add("  Role: \(control.text)\n  AFH: \(controlMap.text)")
        add("\n" + tr("Suche nach Verbindungsnummern"))
        search(from: Self.searched.lowerBound, control: control.isValue, found: [], until: Date().addingTimeInterval(Self.timeLimit), run)
    }

    private func describe(_ device: IOBluetoothDevice, _ number: Int) {
        func hex(_ value: UInt16?) -> String { value.map { String(format: "0x%04X", $0) } ?? "-" }
        func plain<T>(_ value: T?) -> String { value.map { "\($0)" } ?? "-" }
        let major = Int(device.classOfDevice >> 8 & 0x1F)
        add("\n" + tr("Gerät %d", number) + " (Major Class \(major))")
        add("  connectionHandle: \(hex(device.connectionHandle)), getConnectionHandle: \(hex(device.hiddenUInt16("getConnectionHandle")))")
        add("  Low Energy: \(plain(device.hiddenBool("isLowEnergyConnection"))), Mode: \(plain(device.hiddenUInt8("connectionMode"))), Interval: \(plain(device.hiddenUInt16("connectionModeInterval")))")
        add("  RSSI: \(device.rssi()), rawRSSI: \(device.rawRSSI()), codecType: \(plain(device.hiddenUInt8("codecType")))")
        add("  PnP Vendor: \(hex(device.hiddenUInt16("PnPVendorID"))), Source: \(hex(device.hiddenUInt16("PnPVendorIDSource")))")
        add("  LMP: " + (device.cachedVersion.map { "\($0.lmp), Manufacturer \(hex($0.manufacturer)), Subversion \(hex($0.subversion))" } ?? "-"))
        add("  AFH (connectionHandle): \(HCI.shared.rawAFHMap(device.connectionHandle).text)")
    }

    /// Kleine Schritte auf dem Hauptthread, damit das Fenster bedienbar bleibt.
    private func search(from first: UInt16, control: Bool, found: [UInt16], until end: Date, _ current: Int) {
        guard current == run else { return }
        var found = found
        var next = first
        let pause = Date().addingTimeInterval(0.05)
        while next <= Self.searched.upperBound, Date() < pause {
            let role = HCI.shared.rawByte(Self.role, next)
            let map = HCI.shared.rawAFHMap(next)
            let hasMap = map.isValue && map.bytes?.dropFirst().contains { $0 != 0 } == true
            if hasMap || (role.isValue && !control) { found.append(next) }
            next += 1
        }
        status?.stringValue = tr("Suche bei 0x%04X", Int(next))
        if next <= Self.searched.upperBound, Date() < end, found.count < 16 {
            DispatchQueue.main.async { [weak self] in self?.search(from: next, control: control, found: found, until: end, current) }
            return
        }
        add("  " + tr("Geprüft bis 0x%04X, Treffer: %d", Int(next) - 1, found.count))
        for handle in found {
            let hci = HCI.shared
            add(String(format: "  0x%04X", handle) + "  Role: \(hci.rawByte(Self.role, handle).text)")
            add("    AFH: \(hci.rawAFHMap(handle).text)")
            add("    RSSI: \(hci.rawByte("BluetoothHCIReadRSSI:outRSSI:", handle).text), Link Quality: \(hci.rawByte("BluetoothHCIReadLinkQuality:outLinkQuality:", handle).text)")
        }
        searchLog(current)
    }

    /// Sucht im Protokoll von bluetoothd nach Zeilen, die Handles oder Kanalkarten nennen.
    private func searchLog(_ current: Int) {
        status?.stringValue = tr("Das Protokoll wird durchsucht …")
        let words = ["AFH", "channel map", "channelmap", "connection handle", "connectionHandle", "lmHandle", "tx power", "txPower"]
        let predicate = "process == \"bluetoothd\" AND (" + words.map { "eventMessage CONTAINS[c] \"\($0)\"" }.joined(separator: " OR ") + ")"
        Tool.run("/usr/bin/log", ["show", "--last", "5m", "--info", "--debug", "--style", "compact", "--predicate", predicate]) { [weak self] data, code in
            guard let self, current == self.run else { return }
            let all = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
            self.add("\n" + tr("Protokoll von bluetoothd, letzte 5 Minuten"))
            if code != 0 { self.add("  " + tr("Fehler %d", Int(code))) }
            for word in words {
                let hits = all.filter { $0.range(of: word, options: .caseInsensitive) != nil && !$0.contains("Filtering the log data") }
                self.add("  \(word): \(hits.count)")
                // Die neuesten Zeilen genügen, sie sagen am meisten über die laufende Verbindung.
                for line in hits.suffix(4) { self.add("    " + String(Redaction.clean(line, names: self.names).prefix(300))) }
            }
            self.status?.stringValue = tr("Fertig")
            self.startButton?.isEnabled = true
            self.copyButton?.isEnabled = true
        }
    }
}
