import AppKit
import BluetoothKit
import IOBluetooth

/// Zustand einer Verbindung zu einem Zeitpunkt. nil heißt: macOS liefert den Wert nicht.
struct LinkState {
    let address: String
    var name: String
    /// nil: macOS nennt keine gültige Nummer. Dann fehlen auch alle Werte, die der Controller je Verbindung misst.
    var handle: UInt16?
    var isMaster: Bool?
    var supportsEDR: Bool?
    var isAudio = false
    var isHID = false
    var isSCO = false
    var rssi: Int?
    var rawRSSI: Int?
    var linkQuality: Int?
    var transmitPower: Int?
    var mode: UInt8?
    var interval: UInt16?
    var afh: AFHMap?
    var audio: AudioLinkSample?

    init(address: String, name: String, handle: UInt16?) {
        self.address = address
        self.name = name
        self.handle = handle
    }

    var handleText: String { handle.map { String(format: "0x%02X", $0) } ?? "-" }

    var modeName: String {
        switch mode {
        case 0: return "Active"
        case 1: return "Hold"
        case 2: return "Sniff"
        case 3: return "Park"
        default: return "-"
        }
    }

    /// 1 Slot = 0,625 ms
    var intervalText: String { mode == 2 ? interval.map { String(format: "%.0f", Double($0) * 0.625) } ?? "-" : "-" }
}

enum Metric: CaseIterable { case rssi, rawRSSI, linkQuality, transmitPower, retransmission, bitrate }

/// Fragt verbundene Geräte im Takt ab und sammelt die Verläufe. Läuft nur, solange
/// mindestens ein Fenster Werte braucht.
final class Monitor: NSObject {
    static let shared = Monitor()

    private(set) var links: [LinkState] = []
    private(set) var history: [String: [Metric: TimeSeries]] = [:]
    /// Reihenfolge des ersten Auftretens: daran hängt die Farbe, sie bleibt je Gerät gleich.
    private(set) var order: [String] = []
    private(set) var names: [String: String] = [:]
    /// Gesendeter Ton je Gerät, aus der Bitrate errechnet. Zählt so lange wie die Diagramme.
    private(set) var sent: [String: ByteCounter] = [:]
    var interval: TimeInterval = 1 { didSet { if timer != nil { schedule() } } }

    struct Counters { var connections = 0, notifications = 0, qualityReads = 0, disconnects: [String: Int] = [:], reloads = 0 }
    private(set) var counters = Counters()

    private var observers: [ObjectIdentifier: () -> Void] = [:]
    private var timer: Timer?
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var ticks = 0
    private var edr: [String: Bool?] = [:]

    // MARK: Beobachter

    func observe(_ owner: AnyObject, _ update: @escaping () -> Void) {
        observers[ObjectIdentifier(owner)] = update
        if timer == nil {
            SystemFeed.shared.start()
            if !Demo.isActive { markGaps(at: Date(), all: true) }
            schedule()
        }
        sample()
    }

    func stop(_ owner: AnyObject) {
        observers[ObjectIdentifier(owner)] = nil
        if observers.isEmpty {
            timer?.invalidate()
            timer = nil
            SystemFeed.shared.stop()
        }
    }

    func clearHistory() {
        history.removeAll()
        sent.removeAll()
        observers.values.forEach { $0() }
    }

    private func schedule() {
        timer?.invalidate()
        let timer = Timer(timeInterval: max(0.5, interval), repeats: true) { [weak self] _ in self?.sample() }
        // .common: auch während Menüs offen sind oder ein Fenster bewegt wird
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Messung

    static func connectedDevices() -> [IOBluetoothDevice] {
        guard !Demo.isActive else { return [] }
        return (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() }
    }

    static func device(_ address: String) -> IOBluetoothDevice? {
        Demo.isActive ? nil : IOBluetoothDevice(addressString: address)
    }

    private func sample() {
        let now = Date()
        if Demo.isActive {
            links = Demo.devices(at: now)
        } else {
            if ticks % max(1, Int(3 / max(0.5, interval))) == 0 { SystemFeed.shared.refresh() }
            links = Self.connectedDevices().map(read)
        }
        ticks += 1
        record(at: now)
        observers.values.forEach { $0() }
    }

    /// Füllt die Verläufe mit Beispieldaten der letzten zwei Minuten.
    func fillDemo() {
        let now = Date()
        for second in stride(from: -120.0, through: 0, by: 1) {
            let time = now.addingTimeInterval(second)
            links = Demo.devices(at: time)
            record(at: time)
        }
        counters.connections = 2
        counters.notifications = 14
    }

    /// Lücke im Verlauf für Geräte, die gerade nicht verbunden sind, und nach einer Messpause
    private func markGaps(at time: Date, all: Bool) {
        for address in order where all || !links.contains(where: { $0.address == address }) {
            sent[address]?.pause()
            for metric in Metric.allCases where history[address]?[metric]?.points.last?.value != nil {
                history[address]?[metric]?.append(nil, at: time)
            }
        }
    }

    private func record(at time: Date) {
        markGaps(at: time, all: false)
        for link in links {
            if !order.contains(link.address) { order.append(link.address) }
            names[link.address] = link.name
            sent[link.address, default: ByteCounter()].add(kilobitsPerSecond: link.audio?.bitrateKbps, at: time)
            let values: [(Metric, Int?)] = [(.rssi, link.rssi), (.rawRSSI, link.rawRSSI), (.linkQuality, link.linkQuality),
                                            (.transmitPower, link.transmitPower), (.retransmission, link.audio?.retransmissionPercent),
                                            (.bitrate, link.audio?.bitrateKbps)]
            for (metric, value) in values {
                history[link.address, default: [:]][metric, default: TimeSeries(capacity: 1200)].append(value.map(Double.init), at: time)
            }
            if link.linkQuality != nil { counters.qualityReads += 1 }
        }
    }

    private func read(_ device: IOBluetoothDevice) -> LinkState {
        let address = (device.addressString as String?) ?? "?"
        let name = (device.nameOrAddress as String?) ?? address
        var link = LinkState(address: address, name: name, handle: device.activeHandle)
        let hci = HCI.shared
        let major = device.classOfDevice >> 8 & 0x1F
        link.isHID = major == 5
        link.isAudio = major == 4 || device.hiddenBool("isA2DPSink") == true
        // Gültige Handles sind 1 bis 0x0EFF, alles andere heißt „keine Sprachverbindung“.
        link.isSCO = device.hiddenUInt16("SCOConnectionHandle").map(ConnectionHandle.isValid) ?? false
        if let handle = link.handle {
            link.supportsEDR = supportsEDR(address, handle)
            link.isMaster = hci.isMaster(handle)
            link.rssi = hci.rssi(handle)
            link.linkQuality = hci.linkQuality(handle)
            link.transmitPower = hci.transmitPower(handle)
            link.afh = hci.afhMap(handle)
        }
        link.mode = device.hiddenUInt8("connectionMode")
        // 0 bedeutet „Active“, ist ohne gültige Verbindungsnummer aber nur ein Platzhalter.
        if link.handle == nil, link.mode == 0 { link.mode = nil }
        link.interval = device.hiddenUInt16("connectionModeInterval")
        link.audio = SystemFeed.shared.audioSample(named: name)
        let known = SystemFeed.shared.profile?.devices.first { $0.address?.description == address }
        let raw = Int(device.rawRSSI())
        // 127 und 0 stehen für „nicht verfügbar“, dann hilft system_profiler oder das Audioprotokoll.
        link.rawRSSI = raw < 0 && raw > -127 ? raw : known?.rssi ?? link.audio?.rssi
        return link
    }

    /// Einmal je Verbindung gelesen, weil der Aufruf auf das Gerät wartet.
    private func supportsEDR(_ address: String, _ handle: UInt16) -> Bool? {
        let key = "\(address) \(handle)"
        if let known = edr[key] { return known }
        let value = HCI.shared.remoteFeatures(handle).map { LMPFeatures.isSet(25, in: $0) || LMPFeatures.isSet(26, in: $0) }
        edr[key] = .some(value)
        return value
    }

    // MARK: Für die Diagramme

    func lines(_ metric: Metric, only address: String? = nil) -> [ChartView.Line] {
        order.enumerated().compactMap { index, key in
            guard address == nil || address == key, let series = history[key]?[metric] else { return nil }
            return ChartView.Line(name: names[key] ?? key, color: ChartView.color(index), points: series.points)
        }
    }

    // MARK: Ereignisse

    func startNotifications() {
        guard !Demo.isActive, connectNotification == nil else { return }
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        let center = NotificationCenter.default
        center.addObserver(forName: .IOBluetoothHostControllerPoweredOn, object: nil, queue: .main) { [weak self] _ in
            self?.counters.notifications += 1
            self?.counters.reloads += 1
            EventLog.shared.add("Bluetooth Module powered on.")
        }
        center.addObserver(forName: .IOBluetoothHostControllerPoweredOff, object: nil, queue: .main) { [weak self] _ in
            self?.counters.notifications += 1
            EventLog.shared.add("Bluetooth Module powered off.", .warning)
        }
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let address = (device.addressString as String?) ?? "?"
        counters.connections += 1
        counters.notifications += 1
        EventLog.shared.add("\((device.nameOrAddress as String?) ?? address) connected, handle: \(device.activeHandle.map { String(format: "0x%X", $0) } ?? "-")")
        disconnectNotifications[address]?.unregister()
        disconnectNotifications[address] = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
    }

    @objc private func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let address = (device.addressString as String?) ?? "?"
        counters.notifications += 1
        counters.disconnects[address, default: 0] += 1
        EventLog.shared.add("\((device.nameOrAddress as String?) ?? address) disconnected", .warning)
        disconnectNotifications.removeValue(forKey: address)?.unregister()
    }
}
