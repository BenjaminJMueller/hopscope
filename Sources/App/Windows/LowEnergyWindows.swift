import AppKit
import BluetoothKit
import CoreBluetooth
import IOBluetooth

/// Sucht Low-Energy-Geräte. Jedes Fenster hat einen eigenen Sucher, damit das
/// Beenden der Suche im einen das andere nicht stört.
final class LEScanner: NSObject, CBCentralManagerDelegate {
    struct Found { let peripheral: CBPeripheral; var name: String; var rssi: Int; var advertisement: [String: Any]; var seen: Date }

    private(set) var found: [UUID: Found] = [:]
    private var central: CBCentralManager?
    private(set) var wantsScan = false
    var onChange: (() -> Void)?
    var onConnection: ((CBPeripheral, Error?) -> Void)?

    var stateText: String {
        if Demo.isActive { return tr("Bluetooth ist bereit") }
        switch central?.state {
        case .poweredOn: return tr("Bluetooth ist bereit")
        case .poweredOff: return tr("Bluetooth ist ausgeschaltet")
        case .unauthorized: return tr("Kein Zugriff: Systemeinstellungen, Datenschutz und Sicherheit, Bluetooth")
        case .unsupported: return tr("Dieser Mac unterstützt Bluetooth Low Energy nicht")
        case .resetting: return tr("Bluetooth startet neu")
        default: return ""
        }
    }

    /// Erst beim Öffnen des Fensters anlegen: ab hier fragt macOS nach der Erlaubnis.
    func prepare() { if central == nil, !Demo.isActive { central = CBCentralManager(delegate: self, queue: .main) } }

    func setScanning(_ on: Bool) {
        wantsScan = on
        prepare()
        guard let central, central.state == .poweredOn else { return }
        if on {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else if central.isScanning {
            central.stopScan()
        }
    }

    func clear() {
        found = found.filter { $0.value.peripheral.state != .disconnected }
        onChange?()
    }

    func connect(_ peripheral: CBPeripheral) { central?.connect(peripheral) }
    func disconnect(_ peripheral: CBPeripheral) { central?.cancelPeripheralConnection(peripheral) }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn, wantsScan { setScanning(true) }
        onChange?()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let old = found[peripheral.identifier]
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? old?.name ?? tr("ohne Namen")
        // Werbung und Scan-Antwort kommen getrennt an und ergänzen sich.
        let merged = (old?.advertisement ?? [:]).merging(advertisementData) { $1 }
        // 127: Messwert nicht verfügbar
        let value = rssi.intValue == 127 ? old?.rssi ?? 127 : rssi.intValue
        found[peripheral.identifier] = Found(peripheral: peripheral, name: name, rssi: value, advertisement: merged, seen: Date())
        onChange?()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { onConnection?(peripheral, nil) }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) { onConnection?(peripheral, error) }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) { onConnection?(peripheral, error) }

    static func describe(_ advertisement: [String: Any]) -> String {
        var lines: [String] = []
        if let name = advertisement[CBAdvertisementDataLocalNameKey] as? String { lines.append("Local Name: \(name)") }
        if let connectable = advertisement[CBAdvertisementDataIsConnectable] as? NSNumber { lines.append("Connectable: \(yesNo(connectable.boolValue))") }
        if let power = advertisement[CBAdvertisementDataTxPowerLevelKey] as? NSNumber { lines.append("Tx Power: \(power) dBm") }
        for (key, title) in [(CBAdvertisementDataServiceUUIDsKey, "Services"), (CBAdvertisementDataOverflowServiceUUIDsKey, "Overflow Services"),
                             (CBAdvertisementDataSolicitedServiceUUIDsKey, "Solicited Services")] {
            if let list = advertisement[key] as? [CBUUID] { lines.append("\(title): " + list.map(uuidName).joined(separator: ", ")) }
        }
        if let data = advertisement[CBAdvertisementDataManufacturerDataKey] as? Data {
            let bytes = [UInt8](data)
            let company = bytes.count >= 2 ? manufacturerName(UInt16(bytes[0]) | UInt16(bytes[1]) << 8) : "?"
            lines.append("Manufacturer: \(company)\n    \(Hex.string(bytes))")
        }
        // Sortiert, damit die Reihenfolge zwischen zwei Aufrufen gleich bleibt
        for (uuid, data) in (advertisement[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]).sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            lines.append("Service Data \(uuidName(uuid)):\n    \(Hex.string([UInt8](data)))")
        }
        return lines.joined(separator: "\n")
    }
}

func uuidName(_ uuid: CBUUID) -> String { BluetoothUUID(bigEndian: [UInt8](uuid.data))?.description ?? uuid.uuidString }

/// „Low Energy Devices“
final class LowEnergyWindow: ExplorerWindow, NSOutlineViewDataSource, NSOutlineViewDelegate, CBPeripheralDelegate {
    /// Zeile der Baumansicht: Dienst, Eigenschaft oder Beschreibung
    final class Node: NSObject {
        let attribute: CBAttribute?
        let title: String
        var children: [Node] = []
        var value: Data?
        var properties = ""
        init(_ attribute: CBAttribute?, _ title: String) { self.attribute = attribute; self.title = title }
    }

    private let scanner = LEScanner()
    private let table = TableController([.init(id: "device", title: tr("Gerät"), width: 170), .init(id: "rssi", title: "RSSI", width: 40), .init(id: "state", title: tr("Zustand"), width: 105)], sortable: true)
    private let outline = NSOutlineView()
    private var advertisement = NSTextView()
    private var count = NSTextField(), state = NSTextField(), edit = NSTextField(), format = NSPopUpButton()
    private var scanButton: NSButton?, connectButton: NSButton?, writeButton: NSButton?, readButton: NSButton?, notifyButton: NSButton?
    private var nodes: [Node] = []
    private var pendingRefresh = false

    init() {
        super.init("Low Energy Devices", 1052, 522, resizable: true, name: "LowEnergyWindow")
        scanButton = root.button(tr("Suchen"), 14, 485, 105, pin: .topLeft) { [weak self] in self?.toggleScan() }
        connectButton = root.button(tr("Verbinden"), 119, 485, 115, pin: .topLeft) { [weak self] in self?.toggleConnection() }
        root.button(tr("Leeren"), 234, 485, 90, pin: .topLeft) { [weak self] in self?.scanner.clear() }
        state = root.label("", 340, 493, 690, pin: .top)
        let split = NSSplitView()
        split.isVertical = false
        split.dividerStyle = .paneSplitter
        root.add(split, 20, 45, 340, 438, pin: [.height, .maxXMargin])
        let bottom = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 124))
        advertisement = bottom.textArea(0, 0, 340, 124)
        table.scroll.frame = NSRect(x: 0, y: 0, width: 340, height: 304)
        split.addArrangedSubview(table.scroll)
        split.addArrangedSubview(bottom)
        split.layoutSubtreeIfNeeded()
        split.setPosition(304, ofDividerAt: 0)

        for (id, title, width) in [("uuid", "UUID", 260.0), ("value", tr("Wert"), 210), ("properties", tr("Eigenschaften"), 160)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            outline.addTableColumn(column)
            if id == "uuid" { outline.outlineTableColumn = column }
        }
        outline.style = .plain
        outline.rowHeight = 17
        outline.intercellSpacing = NSSize(width: 4, height: 0)
        outline.usesAlternatingRowBackgroundColors = true
        outline.dataSource = self
        outline.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        root.add(scroll, 379, 45, 653, 438, pin: .fill)

        count = root.label("", 18, 16, 230, pin: .bottomLeft)
        edit = root.field("", 379, 13, 300, placeholder: "01 A0 FF", pin: .bottom)
        format = root.popup(["Raw", "UTF8"], 686, 10, 90, pin: .bottomRight) { [weak self] in
            self?.edit.placeholderString = self?.format.indexOfSelectedItem == 0 ? "01 A0 FF" : tr("Text")
        }
        writeButton = root.button(tr("Schreiben"), 776, 6, 90, pin: .bottomRight) { [weak self] in self?.write() }
        readButton = root.button(tr("Lesen"), 866, 6, 80, pin: .bottomRight) { [weak self] in self?.read() }
        notifyButton = root.button(tr("Melden"), 946, 6, 92, pin: .bottomRight) { [weak self] in self?.toggleNotify() }
        notifyButton?.toolTip = tr("Das Gerät schickt neue Werte von selbst (Notify)")
        table.onSelect = { [weak self] in self?.selectionChanged() }
        table.onDoubleClick = { [weak self] in self?.toggleConnection() }
        scanner.onChange = { [weak self] in self?.scheduleRefresh() }
        scanner.onConnection = { [weak self] peripheral, error in self?.connectionChanged(peripheral, error) }
        updateButtons()
    }

    override func didOpen() {
        scanner.prepare()
        if Demo.isActive { return showDemo() }
        refresh()
    }

    override func didClose() {
        scanner.setScanning(false)
        // Verbindungen gehören zum Fenster und enden mit ihm.
        for item in scanner.found.values where item.peripheral.state != .disconnected { scanner.disconnect(item.peripheral) }
        scanButton?.title = tr("Suchen")
    }

    private var selected: LEScanner.Found? { table.selectedKey.flatMap(UUID.init(uuidString:)).flatMap { scanner.found[$0] } }
    private var node: Node? { outline.selectedRow >= 0 ? outline.item(atRow: outline.selectedRow) as? Node : nil }

    private func toggleScan() {
        scanner.setScanning(!scanner.wantsScan)
        scanButton?.title = scanner.wantsScan ? tr("Stopp") : tr("Suchen")
    }

    /// Werbepakete kommen hundertfach je Sekunde an, die Anzeige folgt höchstens zweimal je Sekunde.
    private func scheduleRefresh() {
        guard !pendingRefresh else { return }
        pendingRefresh = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.pendingRefresh = false
            self?.refresh()
        }
    }

    private func refresh() {
        state.stringValue = scanner.stateText
        table.set(scanner.found.values.sorted { $0.peripheral.identifier.uuidString < $1.peripheral.identifier.uuidString }.map {
            .init($0.peripheral.identifier.uuidString, [$0.name, $0.rssi == 127 ? "-" : String($0.rssi), Self.stateName($0.peripheral.state)])
        })
        count.stringValue = tr("Geräte: %d", scanner.found.count)
        showAdvertisement()
        updateButtons()
    }

    private static func stateName(_ state: CBPeripheralState) -> String {
        switch state {
        case .connected: return tr("Verbunden")
        case .connecting: return tr("Verbindet …")
        case .disconnecting: return tr("Trennt …")
        default: return ""
        }
    }

    private func selectionChanged() {
        showAdvertisement()
        rebuild()
    }

    private func showAdvertisement() {
        let text = selected.map { LEScanner.describe($0.advertisement) + "\nIdentifier: " + $0.peripheral.identifier.uuidString } ?? ""
        // Nur bei Änderung, sonst ginge eine Textauswahl verloren.
        if advertisement.string != text { advertisement.string = text }
    }

    private func toggleConnection() {
        guard let peripheral = selected?.peripheral else { return }
        peripheral.state == .disconnected ? scanner.connect(peripheral) : scanner.disconnect(peripheral)
        refresh()
    }

    private func connectionChanged(_ peripheral: CBPeripheral, _ error: Error?) {
        if let error { inform(tr("Die Verbindung ist abgebrochen."), error.localizedDescription) }
        if peripheral.state == .connected {
            peripheral.delegate = self
            peripheral.discoverServices(nil)
        }
        refresh()
        if peripheral.identifier == selected?.peripheral.identifier { rebuild() }
    }

    // MARK: Baum

    private func rebuild() {
        let peripheral = selected?.peripheral
        nodes = peripheral?.state == .connected ? (peripheral?.services ?? []).map { service in
            let parent = Node(service, uuidName(service.uuid))
            parent.children = (service.characteristics ?? []).map { characteristic in
                let child = Node(characteristic, uuidName(characteristic.uuid))
                child.value = characteristic.value
                child.properties = Self.properties(characteristic)
                child.children = (characteristic.descriptors ?? []).map { descriptor in
                    let leaf = Node(descriptor, uuidName(descriptor.uuid))
                    if let data = descriptor.value as? Data { leaf.value = data } else if let value = descriptor.value { leaf.value = Data("\(value)".utf8) }
                    return leaf
                }
                return child
            }
            return parent
        } : []
        let row = outline.selectedRow
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        if row >= 0, row < outline.numberOfRows { outline.selectRowIndexes([row], byExtendingSelection: false) }
        updateButtons()
    }

    private static func properties(_ characteristic: CBCharacteristic) -> String {
        let p = characteristic.properties
        var names: [String] = []
        for (flag, name) in [(CBCharacteristicProperties.broadcast, "Broadcast"), (.read, "Read"), (.writeWithoutResponse, "Write w/o Response"), (.write, "Write"),
                             (.notify, "Notify"), (.indicate, "Indicate"), (.authenticatedSignedWrites, "Signed Write"), (.extendedProperties, "Extended")] where p.contains(flag) {
            names.append(name)
        }
        return names.joined(separator: ", ") + (characteristic.isNotifying ? " (" + tr("meldet") + ")" : "")
    }

    private func updateButtons() {
        let peripheral = selected?.peripheral
        connectButton?.isEnabled = peripheral != nil
        connectButton?.title = peripheral == nil || peripheral?.state == .disconnected ? tr("Verbinden") : tr("Trennen")
        let characteristic = node?.attribute as? CBCharacteristic
        let p = characteristic?.properties ?? []
        readButton?.isEnabled = p.contains(.read) || node?.attribute is CBDescriptor
        writeButton?.isEnabled = p.contains(.write) || p.contains(.writeWithoutResponse)
        notifyButton?.isEnabled = p.contains(.notify) || p.contains(.indicate)
        notifyButton?.title = characteristic?.isNotifying == true ? tr("Beenden") : tr("Melden")
    }

    private func read() {
        guard let peripheral = selected?.peripheral else { return }
        if let characteristic = node?.attribute as? CBCharacteristic { peripheral.readValue(for: characteristic) }
        if let descriptor = node?.attribute as? CBDescriptor { peripheral.readValue(for: descriptor) }
    }

    private func write() {
        guard let peripheral = selected?.peripheral, let characteristic = node?.attribute as? CBCharacteristic else { return }
        let data: Data
        if format.indexOfSelectedItem == 1 {
            data = Data(edit.stringValue.utf8)
        } else {
            let text = edit.stringValue.filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
            let digits = Array(text)
            let bytes = stride(from: 0, to: digits.count - digits.count % 2, by: 2).compactMap { UInt8(String(digits[$0 ... $0 + 1]), radix: 16) }
            guard !digits.isEmpty, digits.count % 2 == 0, bytes.count == digits.count / 2 else { return inform(tr("Bitte Bytes hexadezimal eingeben, zum Beispiel 01 A0 FF.")) }
            data = Data(bytes)
        }
        let type: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        let limit = peripheral.maximumWriteValueLength(for: type)
        guard data.count <= limit else { return inform(tr("Höchstens %d Bytes", limit)) }
        peripheral.writeValue(data, for: characteristic, type: type)
    }

    private func toggleNotify() {
        guard let peripheral = selected?.peripheral, let characteristic = node?.attribute as? CBCharacteristic else { return }
        peripheral.setNotifyValue(!characteristic.isNotifying, for: characteristic)
    }

    private func report(_ error: Error?) { if let error { inform(tr("Das Gerät hat das abgelehnt."), error.localizedDescription) } }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] { peripheral.discoverCharacteristics(nil, for: service) }
        rebuild()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for characteristic in service.characteristics ?? [] {
            peripheral.discoverDescriptors(for: characteristic)
            if characteristic.properties.contains(.read) { peripheral.readValue(for: characteristic) }
        }
        rebuild()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) { rebuild() }
    /// Beim ersten Einlesen verweigern viele Geräte einzelne Werte. Das steht nur im Protokoll.
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { EventLog.shared.add("\(uuidName(characteristic.uuid)): \(error.localizedDescription)", .warning) }
        rebuild()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor descriptor: CBDescriptor, error: Error?) { rebuild() }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        report(error)
        if error == nil, characteristic.properties.contains(.read) { peripheral.readValue(for: characteristic) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) { report(error); rebuild() }
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) { peripheral.discoverServices(nil) }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Node)?.children.count ?? (item == nil ? nodes.count : 0) }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Node)?.children[index] ?? nodes[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !((item as? Node)?.children.isEmpty ?? true) }
    func outlineViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let text: String
        switch tableColumn?.identifier.rawValue {
        case "uuid": text = node.title
        case "value": text = node.value.map(Self.show) ?? ""
        default: text = node.properties
        }
        let view = NSTextField(labelWithString: text)
        view.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        view.lineBreakMode = .byTruncatingTail
        view.allowsExpansionToolTips = true
        return view
    }

    private static func show(_ data: Data) -> String {
        let hex = Hex.string([UInt8](data))
        guard data.count > 1, let text = String(data: data, encoding: .utf8), text.unicodeScalars.allSatisfy({ $0.value >= 32 }) else { return hex }
        return "\"\(text)\"  \(hex)"
    }

    private func showDemo() {
        table.set([.init("1", ["Pulsmesser", "-58", tr("Verbunden")]), .init("2", ["Thermometer", "-71", ""]), .init("3", [tr("ohne Namen"), "-88", ""])])
        table.select("1")
        advertisement.string = "Local Name: Pulsmesser\nConnectable: \(tr("Ja"))\nServices: Heart Rate (0x180D)"
        let heart = Node(nil, "Heart Rate (0x180D)"), rate = Node(nil, "Heart Rate Measurement (0x2A37)"), battery = Node(nil, "Battery (0x180F)"), level = Node(nil, "Battery Level (0x2A19)")
        rate.value = Data([0x00, 0x48]); rate.properties = "Notify"
        level.value = Data([0x5A]); level.properties = "Read, Notify"
        heart.children = [rate]; battery.children = [level]
        nodes = [heart, battery]
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        state.stringValue = scanner.stateText
        count.stringValue = tr("Geräte: %d", 3)
    }
}

/// „Near by devices“
final class NearbyWindow: ExplorerWindow, IOBluetoothDeviceInquiryDelegate {
    private struct Entry { var name: String; var rssi: Int?; var type: String; var id: String; var seen: Date }

    private let scanner = LEScanner()
    private let table = TableController([.init(id: "device", title: tr("Gerät"), width: 185), .init(id: "rssi", title: "RSSI", width: 45), .init(id: "type", title: tr("Gerätetyp"), width: 60),
                                         .init(id: "id", title: tr("Adresse oder Kennung"), width: 215), .init(id: "seen", title: tr("Zuletzt gesehen"), width: 98)], sortable: true)
    private var classicBox: NSButton?, lowEnergyBox: NSButton?, button: NSButton?
    private var count = NSTextField(), state = NSTextField()
    private var inquiry: IOBluetoothDeviceInquiry?
    private var classic: [String: Entry] = [:]
    private var isScanning = false
    private var timer: Timer?

    init() {
        super.init("Near by devices", 647, 431, resizable: true, name: "NearByDevices")
        classicBox = root.checkbox(tr("Klassische Geräte (BR/EDR)"), 18, 396, 230, on: true) { [weak self] in self?.optionsChanged() }
        lowEnergyBox = root.checkbox(tr("Low-Energy-Geräte"), 18, 376, 230, on: true) { [weak self] in self?.optionsChanged() }
        button = root.button(tr("Suche starten"), 255, 383, 135) { [weak self] in self?.toggle() }
        state = root.label("", 400, 391, 230, size: 11, color: .secondaryLabelColor, pin: .top)
        root.add(table.scroll, 20, 54, 607, 312, pin: .fill)
        count = root.label("", 21, 22, 329, pin: .bottomLeft)
        root.button(tr("Ergebnisse sichern …"), 455, 13, 180, pin: .bottomRight) { [weak self] in self?.export() }
    }

    override func didOpen() {
        if Demo.isActive {
            table.set([.init("1", ["Studio-Kopfhörer", "-48", "BR/EDR", "aa-bb-cc-00-11-22", "10:41:07"]), .init("2", ["Pulsmesser", "-58", "LE", "5F1A20C4", "10:41:09"])])
            count.stringValue = tr("Geräte: %d", 2)
        } else {
            scanner.prepare()
            refresh()
        }
    }

    override func didClose() { if isScanning { toggle() } }

    private func toggle() {
        guard !Demo.isActive else { return }
        isScanning.toggle()
        button?.title = isScanning ? tr("Suche beenden") : tr("Suche starten")
        timer?.invalidate()
        timer = nil
        if isScanning {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        optionsChanged()
    }

    private func optionsChanged() {
        scanner.setScanning(isScanning && lowEnergyBox?.isOn == true)
        let wantsClassic = isScanning && classicBox?.isOn == true
        if wantsClassic, inquiry == nil {
            inquiry = IOBluetoothDeviceInquiry(delegate: self)
            inquiry?.updateNewDeviceNames = false
            if inquiry?.start() != kIOReturnSuccess { inquiry = nil }
        } else if !wantsClassic, let running = inquiry {
            inquiry = nil
            _ = running.stop()
        }
        refresh()
    }

    private var entries: [Entry] {
        (classicBox?.isOn == true ? Array(classic.values) : []) + (lowEnergyBox?.isOn == true ? scanner.found.values.map {
            Entry(name: $0.name, rssi: $0.rssi == 127 ? nil : $0.rssi, type: "LE", id: $0.peripheral.identifier.uuidString, seen: $0.seen)
        } : [])
    }

    private func refresh() {
        state.stringValue = scanner.stateText
        state.toolTip = scanner.stateText
        let list = entries.sorted { $0.id < $1.id }
        table.set(list.map { .init($0.id, [$0.name, text($0.rssi), $0.type, $0.id, DateFormatter.localizedString(from: $0.seen, dateStyle: .none, timeStyle: .medium)]) })
        count.stringValue = tr("Geräte: %d", list.count)
    }

    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) {
        guard let device else { return }
        // rawRSSI gilt nur für verbundene Geräte, den Wert aus der Suche nennt inquiryRSSI.
        let raw = Int(device.hiddenInt8("inquiryRSSI") ?? 0)
        classic[device.address] = Entry(name: device.title, rssi: raw < 0 && raw > -127 ? raw : nil, type: "BR/EDR", id: device.address, seen: Date())
    }

    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
        guard sender === inquiry else { return }
        inquiry = nil
        // Eine Suche dauert rund zehn Sekunden. Nach einer Pause beginnt die nächste.
        if error == kIOReturnSuccess, !aborted { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.optionsChanged() } }
    }

    private func export() {
        let date = ISO8601DateFormatter()
        save("Device\tRSSI\tDevice Type\tIdentifier\tLast seen\n" + entries.map {
            [$0.name.replacingOccurrences(of: "\t", with: " "), text($0.rssi), $0.type, $0.id, date.string(from: $0.seen)].joined(separator: "\t")
        }.joined(separator: "\n") + "\n", as: "Near by devices.txt")
    }
}
