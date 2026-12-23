import AppKit
import BluetoothKit
import CoreWLAN
import IOKit

/// Hinweise, die mehrere Fenster zeigen
enum Notes {
    static var noDevice: String { tr("Kein Gerät verbunden") }
    static var withheld: String { tr("macOS gibt diesen Wert nicht mehr an Apps heraus.") }
    static var notDelivered: String { HCI.shared.isHollow ? withheld : tr("macOS liefert diesen Wert für die verbundenen Geräte nicht.") }
    static var noAFH: String { tr("Die Kanalkarte kennt nur der Bluetooth-Controller. macOS nimmt die Abfrage an, liefert aber keinen Wert.") }
    static var noAudio: String { SystemFeed.shared.logProblem ?? tr("Es läuft kein Ton über Bluetooth.") }
    static var gone: String { tr("Das gibt es auf heutigem macOS nicht mehr.") }

    static func chart(_ metric: Metric) -> String {
        if Monitor.shared.links.isEmpty { return noDevice }
        return metric == .retransmission || metric == .bitrate ? noAudio : metric == .rawRSSI ? tr("Dieses Signal nennt macOS nur bei Geräten, über die Ton läuft.") : notDelivered
    }
}

/// Diagramm, das eine Messgröße aller Geräte zeigt
func metricChart(_ metric: Metric) -> ChartView {
    switch metric {
    case .rssi: return ChartView("RSSI", range: -20 ... 20)
    case .rawRSSI: return ChartView("Raw RSSI (dBm)", range: -100 ... -20)
    case .linkQuality: return ChartView("Link Quality", range: 0 ... 255)
    case .transmitPower: return ChartView("Transmit Power (dBm)", range: -20 ... 20)
    case .retransmission: return ChartView("Retransmission (%)", range: 0 ... 20)
    case .bitrate: return ChartView("Audio Bitrate (kb/s)", range: 0 ... 350)
    }
}

func update(_ charts: [(Metric, ChartView)], only address: String? = nil) {
    for (metric, chart) in charts {
        chart.now = Date()
        chart.note = Notes.chart(metric)
        chart.lines = Monitor.shared.lines(metric, only: address)
    }
}

final class DashboardWindow: ExplorerWindow {
    init() {
        super.init("Dashboard", 327, 110, panel: true, name: "Dashboard")
        let entries: [(String, CGFloat, CGFloat, () -> Void)] = [
            ("Bluetooth Status", 17, 82, { Windows.open(.status) }),
            ("Bluetooth AFH Maps", 17, 58, { Windows.open(.afhMultiple) }),
            ("Bluetooth Throughput", 17, 34, { Windows.open(.throughput) }),
            ("Event Log", 17, 10, { Windows.open(.eventLog) }),
            ("Wi-Fi & Coex Status", 166, 82, { Windows.open(.wifi) }),
            ("Bluetooth Link Quality", 166, 58, { Windows.open(.linkCharacteristics) }),
            ("Bluetooth Device Info", 166, 34, { Windows.openInspectors() }),
            ("Crash Logs", 166, 10, Self.openCrashLogs),
        ]
        for (title, x, y, run) in entries { root.button(title, x, y, 141, 19, run) }
    }

    private static func openCrashLogs() {
        // Ordner der Absturzberichte: seit macOS 10.15 „DiagnosticReports“ statt „CrashReporter“
        for path in [NSHomeDirectory() + "/Library/Logs/DiagnosticReports", "/Library/Logs/DiagnosticReports"] {
            NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
        }
    }
}

final class StatusWindow: ExplorerWindow {
    private let table = TableController([
        .init(id: "name", title: "Name", width: 110), .init(id: "address", title: tr("Adresse"), width: 112),
        .init(id: "role", title: "R", width: 20), .init(id: "handle", title: "H", width: 30),
        .init(id: "edr", title: "EDR", width: 31), .init(id: "rssi", title: "RSSI", width: 37),
        .init(id: "raw", title: "rRSSI", width: 38), .init(id: "lq", title: "LQ", width: 34),
        .init(id: "txp", title: "TxP", width: 32), .init(id: "mode", title: tr("Modus"), width: 42),
        .init(id: "int", title: "Int", width: 26),
    ])
    private var fields: [String: NSTextField] = [:]

    init() {
        super.init("Bluetooth Status", 514, 372, resizable: true, name: "Bluetooth Status")
        root.add(table.scroll, -1, 291, 516, 82, pin: .fill)
        table.scroll.borderType = .noBorder

        root.label(tr("Verbindungsstatus:"), 8, 262, 231, 18, size: 14, bold: true, pin: .bottomLeft)
        let connections: [(String, String, CGFloat)] = [
            ("4slot", tr("4-Slot-HID-Verbindungen:"), 236), ("2slot", tr("2-Slot-HID-Verbindungen:"), 209),
            ("sco", tr("SCO-Verbindungen:"), 182), ("acl", tr("ACL-Verbindungen:"), 155), ("a2dp", tr("Audio-ACL-Verbindungen:"), 127),
            ("codec", tr("Aktiver Audio-Codec:"), 96), ("scoActive", tr("SCO aktiv?"), 71), ("a2dpActive", tr("A2DP aktiv?"), 46),
        ]
        for (key, title, y) in connections {
            root.label(title, 21, y, 205, 18, size: 14, pin: .bottomLeft)
            fields[key] = root.value("-", 229, y, 99, 18, size: 14, pin: .bottomLeft)
        }
        for (text, y) in [(tr("(z. B. Headsets, Freisprechen)"), 169.0), (tr("(z. B. FTP, PAN, HID, A2DP, AVRCP)"), 143), (tr("(z. B. A2DP)"), 115)] {
            root.label(text, 53, y, 200, 13, size: 10, color: .secondaryLabelColor, pin: .bottomLeft)
        }
        root.label("Bitpool:", 53, 24, 56, 18, size: 14, pin: .bottomLeft)
        fields["bitpool"] = root.value("-", 120, 24, 60, 18, size: 14, pin: .bottomLeft)
        root.label("Bitrate:", 53, 6, 60, 18, size: 14, pin: .bottomLeft)
        fields["bitrate"] = root.value("-", 120, 6, 90, 18, size: 14, pin: .bottomLeft)

        root.label(tr("Statistik:"), 303, 262, 120, 18, size: 14, bold: true, pin: .bottomLeft)
        let statistics: [(String, String, CGFloat)] = [
            ("ok", tr("Erfolgreiche Verbindungen"), 240), ("auth", tr("Anmeldefehler"), 227), ("page", tr("Page-Timeouts"), 214),
            ("other", tr("Andere Verbindungsfehler"), 201), ("notes", tr("Empfangene Meldungen"), 187),
            ("reads", tr("Link-Quality-Abfragen"), 174), ("reloads", tr("Neustarts des Controllers"), 161),
        ]
        for (key, title, y) in statistics {
            root.label(title, 314, y, 150, 14, size: 11, pin: .bottomLeft)
            fields[key] = root.value("0", 458, y, 48, 14, size: 11, align: .right, pin: .bottomLeft)
        }
        fields["bitpool"]?.toolTip = tr("macOS gibt den Bitpool nicht bekannt. In Paketmitschnitten steht er bei den Audiopaketen.")
    }

    override func didOpen() { Monitor.shared.observe(self) { [weak self] in self?.refresh() } }
    override func didClose() { Monitor.shared.stop(self) }

    private func refresh() {
        let monitor = Monitor.shared
        table.set(monitor.links.map { link in
            .init(link.address, [link.name, link.address, link.isMaster.map { $0 ? "M" : "S" } ?? "-", link.handle.map { String(format: "%X", $0) } ?? "-",
                                 link.supportsEDR.map { $0 ? "✓" : "" } ?? "-", text(link.rssi), text(link.rawRSSI), text(link.linkQuality),
                                 text(link.transmitPower), link.modeName, link.intervalText])
        })
        let hid = monitor.links.filter(\.isHID)
        // Sniff-Intervall in Slots: die Tabelle unterscheidet Eingabegeräte nach der Zahl der belegten Slots.
        set("4slot", String(hid.filter { ($0.interval ?? 0) > 16 }.count))
        set("2slot", String(hid.filter { ($0.interval ?? 0) <= 16 }.count))
        set("sco", String(monitor.links.filter(\.isSCO).count))
        set("acl", String(monitor.links.count))
        set("a2dp", String(monitor.links.filter(\.isAudio).count))
        let audio = monitor.links.compactMap(\.audio).first
        set("codec", audio?.codec ?? "-")
        set("scoActive", yesNo(monitor.links.contains(where: \.isSCO)))
        set("a2dpActive", yesNo(audio != nil))
        set("bitrate", audio?.bitrateKbps.map { "\($0) kb/s" } ?? "-")
        set("ok", String(monitor.counters.connections))
        set("notes", String(monitor.counters.notifications))
        set("reads", String(monitor.counters.qualityReads))
        set("reloads", String(monitor.counters.reloads))
        let failures = ConnectionFailures.shared
        set("auth", String(failures.authentication))
        set("page", String(failures.pageTimeout))
        set("other", String(failures.other))
    }

    private func set(_ key: String, _ text: String) { fields[key]?.stringValue = text }
}

func text(_ value: Int?) -> String { value.map(String.init) ?? "-" }
func yesNo(_ value: Bool) -> String { value ? tr("Ja") : tr("Nein") }

/// Zählt Verbindungsversuche aus dieser App, die gescheitert sind.
final class ConnectionFailures {
    static let shared = ConnectionFailures()
    private(set) var authentication = 0, pageTimeout = 0, other = 0

    func add(_ code: Int32, device: String) {
        guard code != 0 else { return }
        let status = UInt8(truncatingIfNeeded: code)
        switch status {
        case 0x05, 0x06: authentication += 1
        case 0x04: pageTimeout += 1
        default: other += 1
        }
        EventLog.shared.add("\(device) connection failed, " + String(format: "status: 0x%08X", UInt32(bitPattern: code)), .error)
    }
}

/// „Bluetooth Link Characteristics“: vier Verläufe untereinander
final class LinkCharacteristicsWindow: ExplorerWindow {
    private let charts: [(Metric, ChartView)] = [Metric.retransmission, .rawRSSI, .transmitPower, .linkQuality].map { ($0, metricChart($0)) }
    private var startStop: NSButton?
    private var every: NSTextField?
    private var isRunning = true

    init() {
        super.init("Bluetooth Link Characteristics", 377, 654, resizable: true, panel: true, name: "Bluetooth Link Characteristics")
        let split = splitView(charts.map(\.1))
        root.add(split, 0, 22, 377, 632, pin: .fill)
        split.distribute()
        root.button(tr("Leeren"), 5, 1, 88, 19, pin: .bottomLeft) { Monitor.shared.clearHistory() }
        startStop = root.button(tr("Stopp"), 96, 1, 80, 19, pin: .bottomLeft) { [weak self] in self?.toggle() }
        root.label(tr("Messung alle"), 216, 4, 80, 13, size: 10, align: .right, pin: .bottomRight)
        let field = root.field("1", 302, 1, 34, pin: .bottomRight) { [weak self] in self?.changeInterval() }
        field.controlSize = .small
        field.font = .systemFont(ofSize: 10)
        field.frame.size.height = 19
        every = field
        root.label("s", 341, 4, 20, 13, size: 10, pin: .bottomRight)
    }

    override func didOpen() { isRunning = true; run() }
    override func didClose() { Monitor.shared.stop(self) }

    private func run() {
        startStop?.title = isRunning ? tr("Stopp") : tr("Start")
        if isRunning {
            Monitor.shared.observe(self) { [weak self] in self.map { update($0.charts) } }
        } else {
            Monitor.shared.stop(self)
        }
    }

    private func toggle() { isRunning.toggle(); run() }

    private func changeInterval() {
        let value = Double((every?.stringValue ?? "").replacingOccurrences(of: ",", with: ".")) ?? 1
        Monitor.shared.interval = min(60, max(0.5, value))
        every?.stringValue = String(format: "%g", Monitor.shared.interval)
    }
}

/// „Total Bluetooth Throughput“: gesendete und empfangene Daten je Sekunde
final class ThroughputGraphWindow: ExplorerWindow {
    private let sent = ChartView(tr("Gesendete Daten (Bytes/s)"), range: 0 ... 40000)
    private let received = ChartView(tr("Empfangene Daten (Bytes/s)"), range: 0 ... 40000)
    private var startStop: NSButton?
    private var isRunning = true

    init() {
        super.init("Total Bluetooth Throughput", 373, 513, resizable: true, panel: true, name: "Total Bluetooth Throughput")
        let split = splitView([sent, received])
        root.add(split, 0, 28, 373, 485, pin: .fill)
        split.distribute()
        root.button(tr("Leeren"), 6, 5, 88, 19, pin: .bottomLeft) { Monitor.shared.clearHistory() }
        startStop = root.button(tr("Stopp"), 97, 5, 80, 19, pin: .bottomLeft) { [weak self] in self?.toggle() }
    }

    override func didOpen() { isRunning = true; run() }
    override func didClose() { Monitor.shared.stop(self) }
    private func toggle() { isRunning.toggle(); run() }

    private func run() {
        startStop?.title = isRunning ? tr("Stopp") : tr("Start")
        guard isRunning else { return Monitor.shared.stop(self) }
        Monitor.shared.observe(self) { [weak self] in
            guard let self else { return }
            sent.now = Date()
            received.now = Date()
            sent.note = Notes.chart(.bitrate)
            // Audio ist der einzige Datenstrom, dessen Rate macOS nennt.
            received.note = tr("macOS nennt nur die Rate des gesendeten Tons. Für alle Daten einen Mitschnitt in „Pakete“ öffnen.")
            sent.lines = bytesPerSecond(only: nil)
        }
    }
}

/// „Wi-Fi & Coex Status“
final class WiFiWindow: ExplorerWindow {
    private var fields: [String: NSTextField] = [:]
    private var timer: Timer?

    init() {
        super.init("Wi-Fi & Coex Status", 411, 111, name: "Wi-Fi & Coex Status")
        let left: [(String, String, CGFloat)] = [
            ("state", tr("Zustand:"), 91), ("frequency", tr("Frequenz:"), 77), ("clamshell", tr("Deckel:"), 63),
            ("bandwidth", tr("Bluetooth-Bandbreite:"), 49), ("coex", tr("Coex-Modus:"), 35), ("width", tr("Kanalbreite:"), 20), ("rssi", tr("RSSI der Basis:"), 6),
        ]
        for (key, title, y) in left {
            root.label(title, 11, y, 130, 14, size: 11)
            fields[key] = root.value("n/a", 142, y, 85, 14, size: 11)
        }
        for index in 0 ..< 3 {
            root.label(tr("Antenne %d RSSI:", index), 231, 91 - CGFloat(index) * 14, 107, 14, size: 11)
            root.label(tr("Kette %d Tx-Status:", index), 231, 48 - CGFloat(index) * 14, 110, 14, size: 11)
            for (key, y) in [("ant", 91.0), ("chain", 48)] {
                fields["\(key)\(index)"] = root.value("n/a", 343, y - Double(index) * 14, 62, 14, size: 11)
            }
        }
        for key in ["bandwidth", "coex", "ant0", "ant1", "ant2", "chain0", "chain1", "chain2"] { fields[key]?.toolTip = Notes.gone }
    }

    override func didOpen() {
        refresh()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func didClose() { timer?.invalidate(); timer = nil }

    private func refresh() {
        if Demo.isActive {
            for (key, value) in ["state": tr("Läuft"), "frequency": "5 GHz (36)", "width": "80 MHz", "rssi": "-52 dBm", "clamshell": tr("offen")] {
                fields[key]?.stringValue = value
            }
            return
        }
        let interface = CWWiFiClient.shared().interface()
        let isOn = interface?.powerOn() ?? false
        fields["state"]?.stringValue = interface == nil ? "n/a" : !isOn ? tr("Aus") : interface?.serviceActive() == true ? tr("Läuft") : tr("Nicht verbunden")
        let channel = interface?.wlanChannel()
        fields["frequency"]?.stringValue = channel.map { channel in
            let band: String
            switch channel.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default: band = "?"
            }
            return "\(band) (\(channel.channelNumber))"
        } ?? "n/a"
        fields["width"]?.stringValue = channel.map { channel in
            switch channel.channelWidth {
            case .width20MHz: return "20 MHz"
            case .width40MHz: return "40 MHz"
            case .width80MHz: return "80 MHz"
            case .width160MHz: return "160 MHz"
            default: return "?"
            }
        } ?? "n/a"
        let rssi = interface?.rssiValue() ?? 0
        fields["rssi"]?.stringValue = rssi < 0 ? "\(rssi) dBm" : "n/a"
        fields["clamshell"]?.stringValue = Self.isLidClosed.map { $0 ? tr("zu") : tr("offen") } ?? "n/a"
    }

    private static var isLidClosed: Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }
}
