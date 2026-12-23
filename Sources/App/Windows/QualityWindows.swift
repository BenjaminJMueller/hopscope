import AppKit
import BluetoothKit
import IOBluetooth

/// „Connection Quality Window“: Tabelle und vier Verläufe
final class ConnectionQualityWindow: ExplorerWindow {
    private let table = TableController([
        .init(id: "role", title: tr("Rolle"), width: 48), .init(id: "handle", title: "Hdl", width: 36),
        .init(id: "address", title: tr("Bluetooth-Adresse"), width: 140), .init(id: "name", title: tr("Gerätename"), width: 190),
        .init(id: "rssi", title: "RSSI", width: 46), .init(id: "raw", title: "Raw RSSI", width: 62),
        .init(id: "lq", title: "Link Qual.", width: 64), .init(id: "txp", title: "Tx Pwr", width: 56),
    ])
    private let charts: [(Metric, ChartView)] = [Metric.rssi, .linkQuality, .rawRSSI, .transmitPower].map { ($0, metricChart($0)) }
    private var startStop: NSButton?
    private var isRunning = false
    private var log = ""
    private var isLogging = false
    private var logButton: NSButton?

    init() {
        super.init("Connection Quality Window", 796, 541, resizable: true, name: "Connection Quality Window")
        root.add(table.scroll, 20, 446, 680, 75, pin: .top)
        let left = splitView([charts[0].1, charts[1].1])
        let right = splitView([charts[2].1, charts[3].1])
        let split = splitView([left, right], vertical: true)
        root.add(split, 20, 20, 756, 418, pin: .fill)
        split.distribute()
        startStop = root.button("Start", 704, 493, 82, 32, pin: .topRight) { [weak self] in self?.toggle() }
        let button = root.button(tr("Log"), 704, 465, 82, 32, pin: .topRight) { [weak self] in self?.toggleLog() }
        button.setButtonType(.pushOnPushOff)
        button.toolTip = tr("Messwerte mitschreiben. Beim Ausschalten fragt die App, wohin sie gespeichert werden.")
        logButton = button
        root.button(tr("Leeren"), 704, 438, 82, 32, pin: .topRight) { Monitor.shared.clearHistory() }
    }

    override func didOpen() { isRunning = true; run() }
    override func didClose() { Monitor.shared.stop(self) }
    private func toggle() { isRunning.toggle(); run() }

    private func run() {
        startStop?.title = isRunning ? tr("Stopp") : tr("Start")
        guard isRunning else { return Monitor.shared.stop(self) }
        Monitor.shared.observe(self) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        let links = Monitor.shared.links
        table.set(links.map { link in
            .init(link.address, [link.isMaster.map { $0 ? "Master" : "Slave" } ?? "-", link.handleText, link.address, link.name,
                                 text(link.rssi), text(link.rawRSSI), text(link.linkQuality), text(link.transmitPower)])
        })
        update(charts)
        guard isLogging else { return }
        let time = ISO8601DateFormatter().string(from: Date())
        for link in links {
            // Gerätenamen sind frei wählbar: Tabulatoren würden die Spalten verschieben.
            let name = link.name.replacingOccurrences(of: "\t", with: " ")
            log += [time, link.address, name, text(link.rssi), text(link.rawRSSI), text(link.linkQuality), text(link.transmitPower)].joined(separator: "\t") + "\n"
        }
    }

    private func toggleLog() {
        isLogging = logButton?.isOn ?? false
        if isLogging {
            log = "Time\tAddress\tName\tRSSI\tRaw RSSI\tLink Quality\tTransmit Power\n"
        } else {
            save(log, as: "Bluetooth Connection Quality.txt")
        }
    }
}

/// Fenster „Audio“: Bitrate, Wiederholungen, Signal
final class AudioGraphWindow: ExplorerWindow {
    private let charts: [(Metric, ChartView)] = [Metric.bitrate, .retransmission, .rawRSSI, .transmitPower].map { ($0, metricChart($0)) }
    private var fields: [String: NSTextField] = [:]
    private var startStop: NSButton?
    private var isRunning = true

    init() {
        super.init("Audio", 385, 596, resizable: true, panel: true, name: "Audio Graphing")
        let split = splitView(charts.map(\.1))
        root.add(split, 0, 118, 385, 478, pin: .fill)
        split.distribute()
        let left: [(String, String, CGFloat)] = [("profile", tr("Profil:"), 93), ("codec", tr("Audio-Codec:"), 75),
                                                 ("retransmission", tr("Wiederholungen:"), 57), ("jitter", tr("Jitter-Puffer:"), 39)]
        for (key, title, y) in left {
            root.label(title, 9, y, 110, 16, size: 12, align: .right, pin: .bottomLeft)
            fields[key] = root.value("-", 123, y, 80, 16, size: 12, pin: .bottomLeft)
        }
        let right: [(String, String, CGFloat)] = [("bitpool", "A2DP Bitpool:", 93), ("bitrate", "Bitrate:", 75), ("snr", "SNR:", 57), ("noise", tr("Rauschen:"), 39)]
        for (key, title, y) in right {
            root.label(title, 200, y, 90, 16, size: 12, align: .right, pin: .bottomLeft)
            fields[key] = root.value("-", 295, y, 86, 16, size: 12, pin: .bottomLeft)
        }
        fields["bitpool"]?.toolTip = tr("macOS gibt den Bitpool nicht bekannt. In Paketmitschnitten steht er bei den Audiopaketen.")
        fields["codec"]?.toolTip = tr("AAC-ELD ist Apples eigenes Verfahren für AirPods. Es läuft auch bei Musik über A2DP.")
        root.line(0, 32, 385, pin: .bottom)
        root.button(tr("Leeren"), 11, 7, 88, 19, pin: .bottomLeft) { Monitor.shared.clearHistory() }
        startStop = root.button(tr("Stopp"), 102, 7, 80, 19, pin: .bottomLeft) { [weak self] in self?.toggle() }
    }

    override func didOpen() { isRunning = true; run() }
    override func didClose() { Monitor.shared.stop(self) }
    private func toggle() { isRunning.toggle(); run() }

    private func run() {
        startStop?.title = isRunning ? tr("Stopp") : tr("Start")
        guard isRunning else { return Monitor.shared.stop(self) }
        Monitor.shared.observe(self) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        let links = Monitor.shared.links
        let device = links.first { $0.audio != nil } ?? links.first(where: \.isAudio)
        let audio = device?.audio
        fields["profile"]?.stringValue = links.contains(where: \.isSCO) ? "HFP" : audio != nil ? "A2DP" : tr("Keins")
        fields["codec"]?.stringValue = audio?.codec ?? tr("Keiner")
        fields["retransmission"]?.stringValue = audio?.retransmissionPercent.map { "\($0) %" } ?? "-"
        fields["jitter"]?.stringValue = audio?.jitterBufferMs.map { "\($0) ms" } ?? "-"
        fields["bitrate"]?.stringValue = audio?.bitrateKbps.map { "\($0) kb/s" } ?? "-"
        fields["snr"]?.stringValue = audio?.snr.map { "\($0) dB" } ?? "-"
        fields["noise"]?.stringValue = audio?.noiseFloor.map { "\($0) dBm" } ?? "-"
        update(charts, only: device?.address)
    }
}

/// AFH-Karte aller Verbindungen zusammen
final class AFHCompositeWindow: ExplorerWindow {
    private let map = AFHMapView(grid: true)
    private var status: NSTextField?

    init() {
        super.init("AFH Channel Map", 244, 236, resizable: true, panel: true, name: "composite-AFH-map")
        root.add(map, 29, 33, 186, 184, pin: .fill)
        root.label("0", 6, 200, 23, size: 11, align: .center, pin: .topLeft)
        root.label("78", 217, 33, 25, size: 11, pin: .bottomRight)
        root.line(0, 18, 244, pin: .bottom)
        status = root.label("", 8, 2, 228, 15, size: 11, align: .center, pin: .bottom)
        map.showsChannels = true
    }

    override func didOpen() { Monitor.shared.observe(self) { [weak self] in self?.refresh() } }
    override func didClose() { Monitor.shared.stop(self) }

    private func refresh() {
        let maps = Monitor.shared.links.compactMap(\.afh)
        map.map = AFHMap.composite(maps)
        map.note = maps.isEmpty && HCI.shared.isHollow ? Notes.noAFH : ""
        status?.stringValue = afhStatus(maps.count)
    }
}

func afhStatus(_ maps: Int) -> String {
    let links = Monitor.shared.links.count
    if links == 0 { return tr("keine Verbindungen") }
    if maps == 0 { return HCI.shared.isHollow ? tr("macOS gibt die AFH-Karte nicht heraus") : tr("macOS liefert keine AFH-Karte") }
    return maps == 1 ? tr("1 Verbindung") : tr("%d Verbindungen", maps)
}

/// AFH-Karten von bis zu fünf Geräten nebeneinander
final class AFHMultipleWindow: ExplorerWindow {
    private let maps = (0 ..< 5).map { _ in AFHMapView(grid: false) }
    private var status: NSTextField?

    init() {
        super.init("AFH Channel Map Viewer", 806, 152, resizable: true, panel: true, name: "AFH Channel Map Viewer")
        let split = splitView(maps, vertical: true)
        root.add(split, 0, 27, 806, 125, pin: .fill)
        split.distribute()
        root.label(tr("Beschriftung:"), 8, 6, 85, 14, size: 11, pin: .bottomLeft)
        var devices: NSButton?
        devices = root.checkbox(tr("Geräte"), 96, 5, 80, on: true, small: true, pin: .bottomLeft) { [weak self] in
            self?.maps.forEach { $0.showsTitle = devices?.isOn ?? true }
        }
        var channels: NSButton?
        channels = root.checkbox(tr("Kanäle"), 176, 5, 80, small: true, pin: .bottomLeft) { [weak self] in
            self?.maps.forEach { $0.showsChannels = channels?.isOn ?? false }
        }
        status = root.label("", 560, 5, 236, 15, size: 11, align: .right, pin: .bottomRight)
    }

    override func didOpen() { Monitor.shared.observe(self) { [weak self] in self?.refresh() } }
    override func didClose() { Monitor.shared.stop(self) }

    private func refresh() {
        let links = Monitor.shared.links
        for (index, view) in maps.enumerated() {
            view.title = index < links.count ? links[index].name : ""
            view.note = view.title
            view.map = index < links.count ? links[index].afh : nil
        }
        status?.stringValue = afhStatus(links.compactMap(\.afh).count)
    }
}

/// Kleines Fenster je verbundenem Gerät
final class DeviceInspectorWindow: ExplorerWindow {
    private let address: String
    private let sent = ChartView(tr("Gesendete Daten (Bytes/s)"), range: 0 ... 40000)
    private let signal = metricChart(.rawRSSI)
    private var fields: [String: NSTextField] = [:]
    private var startStop: NSButton?
    private var isRunning = true

    init(address: String, name: String) {
        self.address = address
        super.init(name, 316, 391, resizable: true, panel: true, name: "Device \(address)")
        let split = splitView([sent, signal])
        root.add(split, 0, 102, 316, 289, pin: .fill)
        split.distribute()
        root.button(tr("Leeren"), 5, 76, 80, 19, pin: .bottomLeft) { Monitor.shared.clearHistory() }
        startStop = root.button(tr("Stopp"), 88, 76, 75, 19, pin: .bottomLeft) { [weak self] in self?.toggle() }
        root.button(tr("Trennen"), 216, 76, 92, 19, pin: .bottomRight) { [weak self] in self?.disconnect() }
        let rows: [(String, String, CGFloat)] = [("bytes", tr("Gesendeter Ton:"), 57), ("last", tr("Zuletzt gesendet:"), 43),
                                                 ("mode", tr("Modus:"), 29), ("quality", "Link Quality:", 14)]
        for (key, title, y) in rows {
            root.label(title, 10, y, 125, 14, size: 11, pin: .bottomLeft)
            fields[key] = root.value("-", 136, y, 175, 14, size: 11, pin: .bottomLeft)
        }
    }

    override func didOpen() {
        fields["bytes"]?.toolTip = tr("Aus der Bitrate errechnet, seit Beginn der Messung oder dem letzten Leeren.")
        isRunning = true
        run()
    }
    override func didClose() { Monitor.shared.stop(self) }
    private func toggle() { isRunning.toggle(); run() }

    private func run() {
        startStop?.title = isRunning ? tr("Stopp") : tr("Start")
        guard isRunning else { return Monitor.shared.stop(self) }
        Monitor.shared.observe(self) { [weak self] in self?.refresh() }
    }

    private func refresh() {
        let now = Date()
        let link = Monitor.shared.links.first { $0.address == address }
        let counter = Monitor.shared.sent[address]
        let totalBytes = counter?.bytes ?? 0
        sent.now = now
        sent.note = Notes.chart(.bitrate)
        sent.lines = bytesPerSecond(only: address)
        update([(.rawRSSI, signal)], only: address)
        fields["bytes"]?.stringValue = totalBytes > 0 ? ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file) : "-"
        fields["last"]?.stringValue = counter?.last.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .medium) } ?? "-"
        fields["mode"]?.stringValue = link == nil ? tr("Nicht verbunden") : (link?.modeName ?? "-")
        fields["quality"]?.stringValue = text(link?.linkQuality)
    }

    private func disconnect() {
        confirm(tr("„%@“ trennen?", window?.title ?? ""), tr("Das Gerät bleibt gekoppelt."), action: tr("Trennen")) { [address] in
            _ = Monitor.device(address)?.closeConnection()
        }
    }
}

/// „HID Connection Monitor“: zählt Abbrüche von Tastaturen, Mäusen und Trackpads
final class HIDMonitorWindow: ExplorerWindow {
    private let table = TableController([
        .init(id: "name", title: "Name", width: 152), .init(id: "address", title: tr("Adresse"), width: 124),
        .init(id: "disconnects", title: tr("Abbrüche"), width: 77), .init(id: "state", title: tr("Zustand"), width: 90),
    ])
    private var resets: NSTextField?
    private var tracked: [String: (name: String, base: Int, since: Date)] = [:]
    private var reloadBase = 0

    init() {
        super.init("HID Connection Monitor", 460, 180, resizable: true, name: "HID Connection Monitor")
        root.add(table.scroll, -1, 48, 462, 133, pin: .fill)
        root.button("+", 4, 24, 28, 20, pin: .bottomLeft) { [weak self] in self?.addDevice() }.toolTip = tr("Gerät über seine Adresse hinzufügen")
        root.button("−", 34, 24, 28, 20, pin: .bottomLeft) { [weak self] in self?.removeDevice() }.toolTip = tr("Ausgewähltes Gerät entfernen")
        root.button(tr("Gerät zurücksetzen"), 66, 24, 130, 20, pin: .bottomLeft) { [weak self] in self?.reset(all: false) }
        root.button(tr("Speichern …"), 200, 24, 100, 20, pin: .bottomLeft) { [weak self] in self?.export() }
        root.button(tr("Alle zurücksetzen"), 304, 24, 130, 20, pin: .bottomLeft) { [weak self] in self?.reset(all: true) }
        root.label(tr("Neustarts des Controllers:"), 6, 5, 160, 14, size: 11, pin: .bottomLeft)
        resets = root.value("0", 170, 5, 60, 14, size: 11, pin: .bottomLeft)
    }

    override func didOpen() {
        for device in IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] where device.classOfDevice >> 8 & 0x1F == 5 {
            track(device.addressString ?? "?", device.nameOrAddress ?? "?")
        }
        if Demo.isActive { track("aa-bb-cc-00-11-33", "Maus") }
        Monitor.shared.observe(self) { [weak self] in self?.refresh() }
    }

    override func didClose() { Monitor.shared.stop(self) }

    private func count(_ address: String) -> Int { Monitor.shared.counters.disconnects[address] ?? 0 }

    private func track(_ address: String, _ name: String) {
        if tracked[address] == nil { tracked[address] = (name, count(address), Date()) }
    }

    private func refresh() {
        let connected = Set(Monitor.shared.links.map(\.address))
        table.set(tracked.sorted { $0.value.name < $1.value.name }.map { address, entry in
            .init(address, [entry.name, address, String(count(address) - entry.base), connected.contains(address) ? tr("Verbunden") : tr("Nicht verbunden")])
        })
        resets?.stringValue = String(Monitor.shared.counters.reloads - reloadBase)
    }

    private func reset(all: Bool) {
        for key in all ? Array(tracked.keys) : table.selectedKeys {
            tracked[key]?.base = count(key)
            tracked[key]?.since = Date()
        }
        if all { reloadBase = Monitor.shared.counters.reloads }
        refresh()
    }

    private func removeDevice() {
        for key in table.selectedKeys { tracked[key] = nil }
        refresh()
    }

    private func addDevice() {
        guard let window else { return }
        askForAddress(window) { [weak self] address in
            guard let self else { return }
            if self.tracked[address] != nil { return self.inform(tr("Das Gerät wird schon beobachtet.")) }
            self.track(address, Monitor.device(address)?.nameOrAddress ?? address)
            self.refresh()
        }
    }

    private func export() {
        let lines = tracked.sorted { $0.value.name < $1.value.name }.map { address, entry in
            "\(entry.name) [\(address)]\nFirst Seen\t\(entry.since)\nNumber of HID Disconnects\t\(count(address) - entry.base)\n"
        }
        save(lines.joined(separator: "\n") + "\nNumber of Host Controller Disconnects\t\(Monitor.shared.counters.reloads - reloadBase)\n", as: "Bluetooth ConnectionMonitor Data.txt")
    }
}

/// Fragt nach einer Geräteadresse und meldet sie in der Schreibweise von IOBluetooth.
func askForAddress(_ window: NSWindow, _ done: @escaping (String) -> Void) {
    let alert = NSAlert()
    alert.messageText = tr("Bluetooth-Adresse des Geräts:")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 22))
    field.placeholderString = "00-11-22-33-44-55"
    alert.accessoryView = field
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: tr("Abbrechen"))
    alert.window.initialFirstResponder = field
    alert.beginSheetModal(for: window) { response in
        guard response == .alertFirstButtonReturn else { return }
        if let address = DeviceAddress(field.stringValue) {
            done(address.description)
        } else {
            let failure = NSAlert()
            failure.messageText = tr("Ungültige Adresse")
            failure.informativeText = tr("Erwartet werden sechs Bytes, zum Beispiel 00-11-22-33-44-55.")
            DispatchQueue.main.async { failure.beginSheetModal(for: window) }
        }
    }
}
