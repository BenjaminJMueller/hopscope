import AppKit
import BluetoothKit
import IOBluetooth

/// „Device Discovery“
final class DiscoveryWindow: ExplorerWindow, IOBluetoothDeviceInquiryDelegate {
    private let table = TableController([.init(id: "name", title: "Name", width: 180), .init(id: "address", title: tr("Adresse"), width: 125),
                                         .init(id: "type", title: tr("Typ"), width: 140)], sortable: true)
    private var message = NSTextField(), searchButton: NSButton?, updateNames: NSButton?, infoButton: NSButton?
    private let progress = NSProgressIndicator()
    private var inquiry: IOBluetoothDeviceInquiry?
    private var devices: [String: IOBluetoothDevice] = [:]
    private var isSearching = false

    init() {
        super.init("Device Discovery", 509, 411, resizable: true, name: "DeviceDiscovery")
        root.label(tr("Sucht Bluetooth-Geräte in der Nähe. Für die Diensteinträge (SDP) ein Gerät auswählen und auf „Geräteinfo“ klicken."), 17, 357, 475, 34, wraps: true, pin: .top)
        root.add(table.scroll, 20, 83, 469, 233, pin: .fill)
        updateNames = root.checkbox(tr("Namen abfragen"), 350, 320, 140, on: true, pin: .topRight)
        message = root.label(tr("„Suchen“ zeigt Geräte in der Nähe, die sichtbar sind."), 20, 46, 468, 29, wraps: true, pin: .bottom)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        root.add(progress, 21, 20, 16, 16, pin: .bottomLeft)
        infoButton = root.button(tr("Geräteinfo …"), 180, 10, 135, pin: .bottomRight) { [weak self] in self?.showInfo() }
        root.button(tr("Leeren"), 315, 10, 90, pin: .bottomRight) { [weak self] in self?.clear() }
        searchButton = root.button(tr("Suchen"), 405, 10, 92, pin: .bottomRight) { [weak self] in self?.toggle() }
        table.onSelect = { [weak self] in self?.infoButton?.isEnabled = self?.table.selectedKey != nil }
        table.onDoubleClick = { [weak self] in self?.showInfo() }
        infoButton?.isEnabled = false
    }

    override func didOpen() {
        if Demo.isActive {
            table.set([.init("aa-bb-cc-00-11-22", ["Studio-Kopfhörer", "aa-bb-cc-00-11-22", "Audio/Video, Headphones"]),
                       .init("aa-bb-cc-00-11-44", ["Drucker", "aa-bb-cc-00-11-44", "Imaging, Printer"])])
        }
    }

    override func didClose() { stop() }

    func clear() {
        inquiry?.clearFoundDevices()
        devices.removeAll()
        table.set([])
    }

    private func showInfo() { table.selectedKey.map(Windows.openDeviceInformation) }
    private func toggle() { isSearching ? stop() : start() }

    private func start() {
        guard !Demo.isActive else { return }
        inquiry = IOBluetoothDeviceInquiry(delegate: self)
        inquiry?.inquiryLength = 12
        inquiry?.updateNewDeviceNames = updateNames?.isOn ?? true
        let code = inquiry?.start() ?? kIOReturnError
        guard code == kIOReturnSuccess else {
            message.stringValue = tr("Die Suche startet nicht (%@). Ist Bluetooth eingeschaltet und der App erlaubt?", String(format: "0x%08X", UInt32(bitPattern: code)))
            return
        }
        setSearching(true)
        message.stringValue = tr("Suche läuft …")
    }

    private func stop() {
        guard isSearching else { return }
        let running = inquiry
        inquiry = nil
        _ = running?.stop()
        setSearching(false)
        message.stringValue = tr("Suche beendet. Gefundene Geräte: %d", devices.count)
    }

    private func setSearching(_ on: Bool) {
        isSearching = on
        searchButton?.title = on ? tr("Stopp") : tr("Suchen")
        on ? progress.startAnimation(nil) : progress.stopAnimation(nil)
    }

    private func show(_ device: IOBluetoothDevice) {
        devices[device.address] = device
        table.set(devices.sorted { $0.key < $1.key }.map { address, device in
            let kind = ClassOfDevice(UInt32(device.classOfDevice))
            return .init(address, [(device.name as String?) ?? "-", address, [kind.majorDevice, kind.minorDevice].filter { !$0.isEmpty }.joined(separator: ", ")])
        })
    }

    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) { if let device { show(device) } }

    func deviceInquiryUpdatingDeviceNamesStarted(_ sender: IOBluetoothDeviceInquiry!, devicesRemaining: UInt32) {
        message.stringValue = tr("Namen werden abgefragt, noch %d", Int(devicesRemaining))
    }

    func deviceInquiryDeviceNameUpdated(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32) { if let device { show(device) } }

    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
        // Der Abschluss einer abgebrochenen Suche kann nach dem Start der nächsten kommen.
        guard sender === inquiry else { return }
        setSearching(false)
        message.stringValue = error == kIOReturnSuccess || aborted ? tr("Suche beendet. Gefundene Geräte: %d", devices.count)
            : tr("Suche abgebrochen (%@)", String(format: "0x%08X", UInt32(bitPattern: error)))
    }
}

/// „Active Bluetooth Connections“
final class ConnectionListWindow: ExplorerWindow {
    private let table = TableController([.init(id: "name", title: "Name", width: 230), .init(id: "address", title: "BDADDR", width: 130), .init(id: "role", title: tr("Rolle"), width: 70)])
    private var name = NSTextField(), address = NSTextField()
    private var buttons: [NSButton] = []

    init() {
        super.init("Active Bluetooth Connections", 506, 277, resizable: true, name: "ActiveBluetoothConnections")
        root.add(table.scroll, 20, 166, 466, 101, pin: .fill)
        let info = root.box(tr("Gerät"), 17, 84, 315, 74, pin: .bottomLeft)
        info.label("Name:", 10, 32, 62)
        name = info.value("", 75, 32, 228)
        info.label("BDADDR:", 10, 10, 62)
        address = info.value("", 75, 10, 228)
        let legend = root.box(tr("Farben"), 334, 84, 155, 74, pin: .bottomRight)
        legend.label(tr("Eingehend"), 18, 34, 117, 14, size: 11, color: .systemBlue)
        legend.label(tr("Ausgehend"), 18, 14, 117, 14, size: 11, color: .systemGreen)
        let actions: [(String, CGFloat, CGFloat, () -> Void)] = [
            ("Link Policy …", 14, 112, { [weak self] in self?.linkPolicy() }), (tr("Pakettypen …"), 126, 122, { [weak self] in self?.packetTypes() }),
            (tr("Rolle wechseln …"), 248, 138, { [weak self] in self?.changeRole() }), (tr("Trennen"), 390, 102, { [weak self] in self?.disconnect() }),
        ]
        for (title, x, width, run) in actions { buttons.append(root.button(title, x, 30, width, pin: .bottomLeft, run)) }
        table.onSelect = { [weak self] in self?.showSelection() }
        table.onDoubleClick = { [weak self] in self?.table.selectedKey.map(Windows.openDeviceInformation) }
    }

    override func didOpen() { Monitor.shared.observe(self) { [weak self] in self?.refresh() } }
    override func didClose() { Monitor.shared.stop(self) }

    private var link: LinkState? { Monitor.shared.links.first { $0.address == table.selectedKey } }

    private func refresh() {
        table.set(Monitor.shared.links.map { link in
            let incoming = Monitor.device(link.address)?.isIncoming() ?? false
            return .init(link.address, [link.name, link.address, link.isMaster.map { $0 ? "Master" : "Slave" } ?? "-"], color: incoming ? .systemBlue : .systemGreen)
        })
        showSelection()
    }

    private func showSelection() {
        name.stringValue = link?.name ?? tr("Kein Gerät")
        address.stringValue = link?.address ?? ""
        for button in buttons { button.isEnabled = link != nil }
    }

    /// Dialog mit Ankreuzfeldern. Liefert die Summe der Werte der gewählten Felder.
    private func choose(_ text: String, _ detail: String, _ options: [(String, UInt16)], _ current: UInt16, _ action: String, _ done: @escaping (UInt16) -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: CGFloat((options.count + 1) / 2) * 22))
        var boxes: [(NSButton, UInt16)] = []
        for (index, option) in options.enumerated() {
            boxes.append((view.checkbox(option.0, CGFloat(index % 2) * 125, view.frame.height - CGFloat(index / 2 + 1) * 22, 125, on: current & option.1 != 0), option.1))
        }
        alert.accessoryView = view
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: tr("Abbrechen"))
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            done(boxes.reduce(0) { $1.0.isOn ? $0 | $1.1 : $0 })
        }
    }

    private func attempt(_ run: () throws -> Void) {
        do { try run() } catch {
            let text = "\(error)"
            // Erst nach dem Schließen des Dialogs, sonst erscheint die Meldung nicht.
            DispatchQueue.main.async { [weak self] in self?.inform(tr("Der Controller hat das abgelehnt."), text) }
        }
    }

    private func linkPolicy() {
        guard let link else { return }
        guard let handle = link.handle else { return noHandle() }
        let current: UInt16
        do { current = try HCI.shared.linkPolicy(handle) } catch {
            return inform(tr("Die Einstellungen lassen sich nicht lesen."), "\(error)")
        }
        choose(tr("Link Policy für „%@“", link.name), "", [("Role Switch", 1), ("Hold Mode", 2), ("Sniff Mode", 4), ("Park Mode", 8)], current, tr("Setzen")) { [weak self] value in
            self?.attempt { try HCI.shared.setLinkPolicy(handle, value) }
        }
    }

    private func noHandle() {
        inform(tr("Das geht mit dieser Verbindung nicht."), tr("macOS nennt für das Gerät keine gültige Verbindungsnummer (Handle)."))
    }

    private func packetTypes() {
        guard let link else { return }
        guard let handle = link.handle else { return noHandle() }
        choose(tr("Erlaubte Pakettypen für „%@“", link.name), "", [("DM1", 0x0008), ("DH1", 0x0010), ("DM3", 0x0400), ("DH3", 0x0800), ("DM5", 0x4000), ("DH5", 0x8000)], 0xCC18, tr("Senden")) { [weak self] value in
            self?.attempt { try HCI.shared.setPacketTypes(handle, value) }
        }
    }

    private func changeRole() {
        guard let link, let target = DeviceAddress(link.address) else { return }
        let toMaster = !(link.isMaster ?? true)
        confirm(toMaster ? tr("Diesen Mac zum Master machen?") : tr("Diesen Mac zum Slave machen?"), tr("Die Verbindung zu „%@“ kann dabei kurz aussetzen.", link.name), action: tr("Wechseln")) { [weak self] in
            self?.attempt { try HCI.shared.switchRole(target, toMaster: toMaster) }
        }
    }

    private func disconnect() {
        guard let link else { return }
        confirm(tr("„%@“ trennen?", link.name), tr("Das Gerät bleibt gekoppelt."), action: tr("Trennen")) { _ = Monitor.device(link.address)?.closeConnection() }
    }
}

/// „Bluetooth Device Cache“
final class DeviceCacheWindow: ExplorerWindow {
    private let list = TableController([.init(id: "devices", title: tr("Geräte"), width: 185)])
    private let details = TableController([.init(id: "key", title: tr("Eigenschaft"), width: 170), .init(id: "value", title: tr("Wert"), width: 235)])
    private var filter = NSSegmentedControl()
    private var devices: [String: IOBluetoothDevice] = [:]
    private var deleteButton: NSButton?

    init() {
        super.init("Bluetooth Device Cache", 669, 334, resizable: true, name: "DeviceCache")
        filter = NSSegmentedControl(labels: [tr("Alle"), tr("Gekoppelt"), tr("Favoriten"), tr("Zuletzt")], trackingMode: .selectOne, target: nil, action: nil)
        filter.selectedSegment = 0
        filter.onAction { [weak self] in self?.refresh() }
        root.add(filter, 18, 296, 340, 24, pin: .topLeft)
        root.button(tr("Alle löschen …"), 516, 292, 143, pin: .topRight) { [weak self] in self?.delete(all: true) }
        root.add(list.scroll, 20, 52, 207, 236, pin: [.height, .maxXMargin])
        root.add(details.scroll, 235, 28, 414, 260, pin: .fill)
        deleteButton = root.button("−", 20, 27, 28, 22, pin: .bottomLeft) { [weak self] in self?.delete(all: false) }
        root.button(tr("Geräteinfo …"), 80, 27, 147, 22, pin: .bottomLeft) { [weak self] in self?.list.selectedKey.map(Windows.openDeviceInformation) }
        root.label(tr("Löschen hebt die Kopplung auf."), 20, 5, 629, size: 11, color: .secondaryLabelColor, pin: .bottom)
        list.onSelect = { [weak self] in self?.showDetails() }
    }

    override func didOpen() { refresh() }

    private func refresh() {
        if Demo.isActive {
            list.set([.init("aa-bb-cc-00-11-22", ["Studio-Kopfhörer"]), .init("aa-bb-cc-00-11-33", ["Maus"])])
            list.select("aa-bb-cc-00-11-22")
            details.set([["Name", "Studio-Kopfhörer"], [tr("Adresse"), "aa-bb-cc-00-11-22"], ["Class of Device", "0x240418"], [tr("Gekoppelt"), tr("Ja")], [tr("Verbunden"), tr("Ja")]].map { .init($0[0], $0) })
            return
        }
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let favorites = (IOBluetoothDevice.favoriteDevices() as? [IOBluetoothDevice]) ?? []
        let recent = (IOBluetoothDevice.recentDevices(0) as? [IOBluetoothDevice]) ?? []
        let chosen = [paired + favorites + recent, paired, favorites, recent][max(0, filter.selectedSegment)]
        devices = Dictionary(chosen.map { ($0.address, $0) }) { first, _ in first }
        list.set(devices.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }.map { .init($0.address, [$0.title]) })
        showDetails()
    }

    private func showDetails() {
        guard !Demo.isActive else { return }
        deleteButton?.isEnabled = list.selectedKey != nil
        guard let device = list.selectedKey.flatMap({ devices[$0] }) else { return details.set([]) }
        let kind = ClassOfDevice(UInt32(device.classOfDevice))
        func date(_ date: Date?) -> String { date.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .medium) } ?? "-" }
        var rows = [["Name", device.title], [tr("Adresse"), device.address], ["Class of Device", String(format: "0x%06X", UInt32(device.classOfDevice))],
                    [tr("Typ"), kind.majorDevice + ", " + kind.minorDevice], [tr("Gekoppelt"), yesNo(device.isPaired())], [tr("Favorit"), yesNo(device.isFavorite())],
                    [tr("Verbunden"), yesNo(device.isConnected())], [tr("Zuletzt benutzt"), date(device.recentAccessDate() as Date?)],
                    [tr("Zuletzt gesucht"), date(device.getLastInquiryUpdate() as Date?)], [tr("Dienste zuletzt gelesen"), date(device.getLastServicesUpdate() as Date?)]]
        if let version = device.cachedVersion {
            rows += [[tr("Hersteller"), manufacturerName(version.manufacturer, lmp: version.lmp) ?? device.vendorName ?? "-"], ["LMP Version", versionName(version.lmp)]]
        }
        for record in (device.services as? [IOBluetoothSDPServiceRecord]) ?? [] { rows.append([tr("Dienst"), (record.getServiceName() as String?) ?? "?"]) }
        details.set(rows.enumerated().map { .init(String($0.offset), $0.element) })
    }

    private func delete(all: Bool) {
        let targets = all ? Array(devices.values) : list.selectedKey.flatMap { devices[$0] }.map { [$0] } ?? []
        guard !targets.isEmpty else { return }
        unpair(targets) { [weak self] in self?.refresh() }
    }
}

extension ExplorerWindow {
    /// Hebt Kopplungen nach einer Rückfrage auf.
    func unpair(_ devices: [IOBluetoothDevice], _ done: @escaping () -> Void) {
        let title = devices.count == 1 ? tr("Kopplung mit „%@“ aufheben?", devices[0].title) : tr("Alle %d Geräte entfernen?", devices.count)
        confirm(title, tr("Die Geräte müssen danach neu gekoppelt werden. Mit Bluetooth-Tastatur oder -Maus lässt sich der Mac dann nicht mehr bedienen.") + "\n\n" + devices.map(\.title).joined(separator: "\n"),
                action: tr("Kopplung aufheben")) { [weak self] in
            var failed = false
            for device in devices {
                _ = device.removeFromFavorites()
                if device.hiddenCall("remove") { EventLog.shared.add("\(device.title) removed") } else { failed = true }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                done()
                if failed { self?.inform(tr("Das geht nur noch in den Systemeinstellungen unter Bluetooth.")) }
            }
        }
    }
}

/// „Modify Software Configuration“
final class ModifySoftwareWindow: ExplorerWindow {
    private var unpairAll: NSButton?, removeFavorites: NSButton?, restart: NSButton?
    private var progress = NSTextField()

    init() {
        super.init("Modify Software Configuration", 782, 501, name: "ModifySoftwareConfiguration")
        root.label(tr("Werkzeuge zum Ändern der Bluetooth-Einstellungen dieses Macs. Aktionen auswählen und dann auf „Ausführen“ klicken. Graue Einträge lässt macOS nicht mehr zu, der Grund steht im Hinweis unter dem Mauszeiger."), 17, 448, 748, 33, wraps: true)
        let box = root.box(tr("Aktionen"), 17, 48, 511, 395)
        let system = tr("Dieser Bereich ist auf heutigem macOS geschützt.")
        let recant = tr("Dafür gibt es keine Schnittstelle mehr. Bei Apple-Geräten: aus- und einschalten, dann neu koppeln.")
        let dead: [(String, String, CGFloat, String)] = [
            (tr("Verbundene Apple-Eingabegeräte vergessen lassen (Recant)"), "", 348, recant),
            (tr("Verbundene Apple-Eingabegeräte ganz zurücksetzen"), "", 318, recant),
            (tr("Verbindungsschlüssel im Bluetooth-Modul löschen"), "", 288, system),
            (tr("Globale Bluetooth-Einstellungen löschen"), "/Library/Preferences/com.apple.Bluetooth.plist", 244, system),
            (tr("Einrichtungsassistenten beim nächsten Start zeigen"), "/var/db/.AppleSetupDone", 200, system),
            (tr("Sprachauswahl beim nächsten Start zeigen"), "/var/db/.RunLanguageChooserToo", 156, system),
        ]
        for (title, detail, y, reason) in dead {
            box.checkbox(title, 15, y, 480).disable(reason)
            if !detail.isEmpty { box.label(detail, 35, y - 16, 450, 14, size: 11, color: .tertiaryLabelColor) }
        }
        unpairAll = box.checkbox(tr("Alle gekoppelten Geräte entfernen"), 15, 112, 480)
        removeFavorites = box.checkbox(tr("Alle Favoriten entfernen"), 15, 86, 480)
        restart = box.checkbox(tr("Bluetooth aus- und wieder einschalten"), 15, 60, 480)
        box.checkbox(tr("Mac neu starten"), 15, 34, 480).disable(tr("Bitte im Apple-Menü über „Neustart …“."))

        let quick = root.box(tr("Schnellaktionen"), 536, 48, 229, 395)
        for (title, text, y) in [("SETUP 1", tr("Sprachauswahl und Assistent zeigen, Zwischenspeicher leeren, neu starten"), 250.0),
                                 ("SETUP 2", tr("Wie oben, dazu die Schlüssel im Modul löschen"), 130), ("AUTO BTSA", tr("Zwischenspeicher und Schlüssel löschen, Eingabegeräte vergessen, neu starten"), 10)] {
            let group = quick.box(title, 10, y, 205, 115)
            group.label(text, 10, 40, 180, 50, size: 11, color: .secondaryLabelColor, wraps: true)
            group.button("Go", 130, 4, 60) {}.disable(system)
        }
        progress = root.label("", 20, 20, 400, color: .secondaryLabelColor)
        root.button(tr("Schließen"), 530, 9, 100) { [weak self] in self?.window?.performClose(nil) }
        root.button(tr("Ausführen …"), 630, 9, 140) { [weak self] in self?.perform() }
    }

    private func perform() {
        guard !Demo.isActive else { return }
        let favorites = (IOBluetoothDevice.favoriteDevices() as? [IOBluetoothDevice]) ?? []
        guard removeFavorites?.isOn == true, !favorites.isEmpty else { return performUnpair() }
        confirm(tr("Alle Favoriten entfernen?"), favorites.map(\.title).joined(separator: "\n"), action: tr("Entfernen")) { [weak self] in
            for device in favorites { _ = device.removeFromFavorites() }
            self?.progress.stringValue = tr("Favoriten entfernt")
            // Die nächste Rückfrage erst zeigen, wenn diese geschlossen ist
            DispatchQueue.main.async { self?.performUnpair() }
        }
    }

    private func performUnpair() {
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        if unpairAll?.isOn == true, !paired.isEmpty {
            unpair(paired) { [weak self] in
                self?.progress.stringValue = tr("Kopplungen aufgehoben")
                self?.restartBluetooth()
            }
        } else {
            restartBluetooth()
        }
    }

    private func restartBluetooth() {
        guard restart?.isOn == true else { return }
        confirm(tr("Bluetooth neu starten?"), tr("Alle Verbindungen brechen für einige Sekunden ab."), action: tr("Neu starten")) { [weak self] in
            HCI.shared.restart { error in
                self?.progress.stringValue = error == nil ? tr("Bluetooth neu gestartet") : ""
                if let error { self?.inform(tr("Das hat nicht geklappt."), "\(error)") }
            }
        }
    }
}
