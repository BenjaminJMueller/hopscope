import AppKit
import BluetoothKit
import IOBluetooth

/// „Bluetooth™ Host Controller Information“
final class HostControllerWindow: ExplorerWindow {
    private let tabs = NSTabView()
    private var values: [String: NSTextField] = [:]
    private let grid = FeatureGrid()
    private let classView = ClassOfDeviceView(editable: true)
    private var serviceText = NSTextView(), inquiryText = NSTextView()
    private var inquiryMode = NSPopUpButton(), simplePairing = NSPopUpButton(), debugMode = NSPopUpButton()
    private var inquiryPower = NSTextField()
    private let sent = ChartView(tr("Gesendete Daten (Bytes/s)"), range: 0 ... 40000)
    private let received = ChartView(tr("Empfangene Daten (Bytes/s)"), range: 0 ... 40000)

    init() {
        super.init("Bluetooth Host Controller Information", 705, 564, name: "HostControllerInformationWindow")
        root.add(tabs, 13, 44, 679, 514)
        root.button(tr("Alles neu vom Controller lesen"), 250, 8, 240) { [weak self] in self?.refresh() }
        root.button(tr("USB neu anmelden"), 490, 8, 200) {}.disable(tr("Das Modul hängt bei heutigen Macs nicht mehr am USB."))
        addTab("General", general())
        addTab("Class Of Device", classPage())
        addTab("Services", servicePage())
        addTab("Extended Inquiry", inquiryPage())
        addTab("Debug Settings", debugPage())
        addTab("Throughput", throughputPage())
    }

    private func addTab(_ title: String, _ view: NSView) {
        let item = NSTabViewItem(identifier: title)
        item.label = title
        item.view = view
        tabs.addTabViewItem(item)
    }

    private func page() -> NSView { NSView(frame: NSRect(x: 0, y: 0, width: 659, height: 468)) }

    private func general() -> NSView {
        let page = page()
        page.label(tr("Gerätename:"), 20, 441, 112, align: .right)
        values["name"] = page.value("-", 137, 441, 343)
        page.button(tr("Setzen"), 540, 433, 90) {}.disable(tr("Den Namen ändern Sie in den Systemeinstellungen unter Allgemein, Info."))
        page.label(tr("Geräteadresse:"), 20, 418, 112, align: .right)
        values["address"] = page.value("-", 137, 418, 285)
        let box = page.box("", 6, 320, 647, 92)
        let rows: [(String, String, CGFloat, CGFloat)] = [
            ("software", "Software Version:", 10, 58), ("hci", "HCI Version:", 10, 36), ("hciRevision", "HCI Revision:", 10, 14),
            ("manufacturer", tr("Hersteller:"), 300, 58), ("lmp", "LMP Version:", 300, 36), ("sub", "LMP Subversion:", 300, 14),
        ]
        for (key, title, x, y) in rows {
            box.label(title, x, y, 118, align: .right)
            values[key] = box.value("-", x + 124, y, x < 100 ? 170 : 215)
        }
        let features = page.box("", 6, 2, 647, 314)
        features.label("Features Data:", 10, 286, 100)
        values["features"] = features.value("-", 114, 286, 500)
        features.label("Feature Flags:", 10, 266, 100)
        features.add(grid, 6, 8, 630, 250)
        return page
    }

    private func classPage() -> NSView {
        let page = page()
        page.add(classView, 0, 160, 655, 300)
        page.button(tr("Setzen"), 395, 190, 90) { [weak self] in self?.setClass() }
        page.label(tr("Der gesetzte Wert gilt zwei Minuten, danach stellt macOS den alten wieder her."), 49, 165, 580, size: 11, color: .secondaryLabelColor)
        return page
    }

    private func servicePage() -> NSView {
        let page = page()
        page.label(tr("Dienste, die dieser Mac anderen Geräten anbietet"), 14, 440, 620)
        serviceText = page.textArea(14, 54, 628, 378)
        page.button(tr("Dienst hinzufügen …"), 322, 10, 165) {}.disable(tr("macOS lässt Dienste nur noch von der App anbieten, die sie auch bedient."))
        page.button(tr("Dienst entfernen …"), 487, 10, 160) {}.disable(tr("macOS lässt Dienste nur noch von der App anbieten, die sie auch bedient."))
        return page
    }

    private func inquiryPage() -> NSView {
        let page = page()
        page.label(tr("Einstellungen für die Suche nach Bluetooth 2.1. Sie gelten nur vorübergehend, macOS kann sie jederzeit überschreiben."), 14, 420, 631, 36, wraps: true)
        page.label("Inquiry Mode:", 14, 384, 136, align: .right)
        inquiryMode = page.popup(["Standard", "With RSSI", "With RSSI or Extended Inquiry Result"], 153, 378, 345)
        page.button(tr("Setzen"), 500, 374, 90) { [weak self] in
            guard let self else { return }
            self.attempt { try HCI.shared.setInquiryMode(UInt8(self.inquiryMode.indexOfSelectedItem)) }
        }
        page.label("Inquiry Tx Power:", 14, 350, 136, align: .right)
        inquiryPower = page.field("", 156, 347, 46)
        page.label("dBm", 206, 350, 32)
        page.button(tr("Setzen"), 241, 341, 90) { [weak self] in
            guard let self else { return }
            guard let value = Int8(self.inquiryPower.stringValue), (-70 ... 20).contains(value) else { return self.inform(tr("Bitte eine Zahl von -70 bis 20 eingeben.")) }
            self.attempt { try HCI.shared.setInquiryPower(value) }
        }
        page.label("EIR Device Name:", 14, 320, 136, align: .right)
        page.field("", 156, 317, 339).isEnabled = false
        page.label("EIR Model ID:", 14, 290, 136, align: .right)
        page.field("", 156, 287, 339).isEnabled = false
        page.button(tr("Setzen"), 500, 314, 90) {}.disable(tr("Den Namen ändern Sie in den Systemeinstellungen unter Allgemein, Info."))
        page.line(17, 269, 625)
        page.label(tr("Antwort dieses Macs auf eine erweiterte Suche (Extended Inquiry Response)"), 14, 240, 631)
        inquiryText = page.textArea(14, 52, 628, 180)
        page.button(tr("Aktualisieren"), 520, 10, 127) { [weak self] in self?.refresh() }
        return page
    }

    private func debugPage() -> NSView {
        let page = page()
        let box = page.box("Simple Pairing", 6, 310, 647, 152)
        box.label(tr("Zum Testen des einfachen Koppelns. Die Werte gelten nur vorübergehend. Im Debug-Modus benutzt der Controller öffentlich bekannte Schlüssel."), 15, 82, 615, 36, wraps: true)
        box.label("Simple Pairing:", 15, 51, 190)
        simplePairing = box.popup([tr("Aus"), tr("Ein")], 211, 46, 114) { [weak self] in
            guard let self else { return }
            self.setSimplePairing(self.simplePairing.indexOfSelectedItem == 1)
        }
        box.label("Simple Pairing Debug Mode:", 15, 17, 190)
        debugMode = box.popup([tr("Aus"), tr("Ein")], 211, 12, 114) { [weak self] in self?.setDebugMode() }
        let log = page.box("LMP Logging", 6, 240, 647, 61)
        log.label("LMP Logging:", 15, 14, 190)
        let popup = log.popup([tr("Aus"), tr("Ein")], 211, 9, 114)
        popup.isEnabled = false
        popup.toolTip = tr("Das schaltet heute das Bluetooth-Protokollprofil von Apple ein.")
        return page
    }

    private func throughputPage() -> NSView {
        let page = page()
        let split = splitView([sent, received])
        page.add(split, 17, 34, 625, 430)
        split.distribute()
        page.button(tr("Leeren"), 550, 6, 92, 19) { Monitor.shared.clearHistory() }
        return page
    }

    override func didOpen() {
        refresh()
        Monitor.shared.observe(self) { [weak self] in
            guard let self else { return }
            sent.now = Date()
            received.now = Date()
            sent.note = Notes.chart(.bitrate)
            received.note = tr("macOS nennt nur die Rate des gesendeten Tons. Für alle Daten einen Mitschnitt in „Pakete“ öffnen.")
            sent.lines = bytesPerSecond(only: nil)
        }
    }

    override func didClose() { Monitor.shared.stop(self) }
    func showTab(_ index: Int) { tabs.selectTabViewItem(at: index) }

    // MARK: Lesen

    private func set(_ key: String, _ text: String) { values[key]?.stringValue = text }

    private func refresh() {
        if Demo.isActive { return showDemo() }
        guard let controller = IOBluetoothHostController.default() else { return set("name", tr("Kein Controller gefunden")) }
        set("name", (controller.nameAsString() as String?) ?? "-")
        set("address", (controller.addressAsString() as String?) ?? "-")
        classView.value = UInt32(controller.classOfDevice())
        set("software", "macOS " + ProcessInfo.processInfo.operatingSystemVersionString)
        if let version = HCI.shared.version() { show(version) }
        show(HCI.shared.features())
        if let mode = HCI.shared.inquiryMode(), mode < 3 { inquiryMode.selectItem(at: Int(mode)) }
        if let power = HCI.shared.inquiryPower() { inquiryPower.stringValue = String(power) }
        if let on = HCI.shared.simplePairing() { simplePairing.selectItem(at: on ? 1 : 0) }
        inquiryText.string = HCI.shared.inquiryResponse().map { fieldText(AdvertisingData.parse($0)) } ?? tr("Der Controller gibt die Antwort nicht heraus.")
        SystemFeed.shared.refresh { [weak self] in self?.showProfile() }
    }

    /// Angaben aus system_profiler. Sie füllen auch die Felder, die HCI nicht hergibt.
    private func showProfile() {
        let c = SystemFeed.shared.profile?.controller ?? [:]
        if values["manufacturer"]?.stringValue == "-", !c.isEmpty {
            set("manufacturer", [c["controller_vendorID"], c["controller_chipset"]].compactMap { $0 }.joined(separator: ", "))
            set("hciRevision", c["controller_firmwareVersion"] ?? "-")
        }
        serviceText.string = c.isEmpty ? tr("macOS nennt keine Dienste.") : c.sorted { $0.key < $1.key }
            .map { "\($0.key.replacingOccurrences(of: "controller_", with: "")): \($0.value)" }.joined(separator: "\n")
    }

    private func show(_ version: HCI.Version) {
        set("hci", versionName(version.hci))
        set("hciRevision", String(format: "0x%04X", version.hciRevision))
        set("lmp", versionName(version.lmp))
        set("sub", String(format: "0x%04X", version.lmpSubversion))
        set("manufacturer", manufacturerName(version.manufacturer, lmp: version.lmp) ?? "-")
    }

    private func show(_ bytes: [UInt8]?) {
        grid.bytes = bytes
        set("features", bytes.map { Hex.string($0) } ?? tr("Der Controller gibt die Merkmale nicht heraus."))
    }

    private func showDemo() {
        set("name", "Mein Mac")
        set("address", "aa-bb-cc-00-00-01")
        set("software", "macOS 26")
        show(.init(hci: 12, hciRevision: 0x1000, lmp: 12, manufacturer: 0x000F, lmpSubversion: 0x4153))
        show([0xBF, 0xFE, 0xCF, 0xFE, 0xDB, 0xFF, 0x7B, 0x87])
        classView.value = 0x38010C
        serviceText.string = "supportedServices: HFP AVRCP A2DP HID GATT SerialPort"
        inquiryText.string = "Complete Local Name: Mein Mac"
        inquiryMode.selectItem(at: 2)
        inquiryPower.stringValue = "4"
    }

    // MARK: Ändern

    @discardableResult
    private func attempt(_ run: () throws -> Void) -> Bool {
        do { try run(); refresh(); return true } catch {
            inform(tr("Der Controller hat das abgelehnt."), "\(error)")
            return false
        }
    }

    private func setSimplePairing(_ on: Bool) {
        // Die Anzeige folgt dem Controller, nicht dem Wunsch.
        simplePairing.selectItem(at: on ? 0 : 1)
        let run = { [weak self] in
            if self?.attempt({ try HCI.shared.setSimplePairing(on) }) == true { self?.simplePairing.selectItem(at: on ? 1 : 0) }
        }
        if on { return run() }
        confirm(tr("Simple Pairing ausschalten?"), tr("Neue Kopplungen sind dann schlechter geschützt. Nach dem Test wieder einschalten."), action: tr("Ausschalten"), run)
    }

    private func setClass() {
        guard !Demo.isActive, let controller = IOBluetoothHostController.default() else { return }
        let code = controller.setClassOfDevice(BluetoothClassOfDevice(classView.value), forTimeInterval: 120)
        if code != kIOReturnSuccess { inform(tr("Der Controller hat das abgelehnt."), String(format: "0x%08X", UInt32(bitPattern: code))) }
    }

    private func setDebugMode() {
        let on = debugMode.indexOfSelectedItem == 1
        guard on else {
            if !attempt({ try HCI.shared.setSimplePairingDebug(false) }) { debugMode.selectItem(at: 1) }
            return
        }
        debugMode.selectItem(at: 0)
        confirm(tr("Debug-Modus einschalten?"), tr("Neue Kopplungen sind dann abhörbar. Nach dem Test wieder ausschalten."), action: tr("Einschalten")) { [weak self] in
            if self?.attempt({ try HCI.shared.setSimplePairingDebug(true) }) == true { self?.debugMode.selectItem(at: 1) }
        }
    }
}

func fieldText(_ fields: [DecodedField], _ indent: String = "") -> String {
    fields.map { field in
        let head = indent + field.name + (field.value.isEmpty ? "" : ": " + field.value)
        return field.children.isEmpty ? head : head + "\n" + fieldText(field.children, indent + "    ")
    }.joined(separator: "\n")
}

/// Tonrate aus dem Audioprotokoll, umgerechnet von kb/s in Bytes je Sekunde
func bytesPerSecond(only address: String?) -> [ChartView.Line] {
    Monitor.shared.lines(.bitrate, only: address).map { line in
        ChartView.Line(name: line.name, color: line.color, points: line.points.map { .init(time: $0.time, value: $0.value.map { $0 * 125 }) })
    }
}
