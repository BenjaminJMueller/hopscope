import AppKit
import BluetoothKit
import IOBluetooth
import IOBluetoothUI

/// „Throughput Test (L2CAP)“: Ein Mac sendet (Client), ein anderer empfängt (Server).
/// Auf beiden muss dieses Fenster offen sein.
final class ThroughputTestWindow: ExplorerWindow, IOBluetoothL2CAPChannelDelegate {
    /// Freier PSM aus dem dynamischen Bereich. Beide Seiten müssen denselben benutzen.
    private static let psm: BluetoothL2CAPPSM = 0x1035

    private let chart = ChartView("Bitrate (kb/s)", range: 0 ... 2000)
    private let tabs = NSTabView()
    private var fields: [String: NSTextField] = [:]
    private var seconds = NSTextField(), size = NSTextField(), outstandingLimit = NSTextField(), server = NSTextField(), cycle = NSTextField()
    private var cycles: NSButton?, saves: NSButton?, start: NSButton?, listen: NSButton?, validation = NSPopUpButton()
    private var status = NSTextField()

    private var channel: IOBluetoothL2CAPChannel?
    private var openNotification: IOBluetoothUserNotification?
    private var timer: Timer?
    private var isSender = false
    private var testBegan = Date(), began = Date(), lastTick = Date(), lastBytes = 0
    private var bytes = 0, packets = 0, sequenceErrors = 0, packetErrors = 0, outstanding = 0, cycleCount = 0
    private var sequence: UInt32 = 0
    private var series = TimeSeries(capacity: 3600)
    private var log = ""
    /// Sendepuffer nach Nummer. Er muss bis zur Bestätigung durch das System bestehen bleiben.
    private var buffers: [Int: UnsafeMutableRawPointer] = [:]
    private var bufferNumber = 0
    private var cycleTimer: Timer?

    init() {
        super.init("Throughput Test (L2CAP)", 609, 538, resizable: true, name: "throughtputwindow")
        root.add(tabs, 6, 356, 597, 178, pin: .top)
        for (title, page) in [("Client", clientPage()), ("Server", serverPage())] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = page
            tabs.addTabViewItem(item)
        }
        let box = root.box("", 6, 272, 597, 80, pin: .top)
        let rows: [(String, String, CGFloat, CGFloat, CGFloat)] = [
            ("role", tr("Rolle:"), 12, 52, 80), ("mtu", "L2CAP MTU:", 12, 32, 80), ("outstanding", tr("Ausstehend:"), 12, 12, 80),
            ("time", tr("Zeit (s):"), 165, 52, 70), ("bytes", "Bytes:", 165, 32, 70), ("bitrate", "Bitrate:", 165, 12, 70),
            ("packets", tr("Pakete:"), 325, 52, 90), ("sequence", tr("Folgefehler:"), 325, 32, 90), ("errors", tr("Paketfehler:"), 325, 12, 90), ("cycles", tr("Durchläufe:"), 475, 52, 70),
        ]
        for (key, title, x, y, width) in rows {
            box.label(title, x, y, width, 13, size: 10)
            fields[key] = box.value("-", x + width, y, key == "bytes" || key == "bitrate" ? 85 : 60, 13, size: 10)
        }
        root.add(chart, 6, 26, 597, 240, pin: .fill)
        status = root.label(tr("Auf dem anderen Mac den Server starten, dann hier den Test."), 8, 5, 593, 14, size: 11, pin: .bottom)
    }

    private func clientPage() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 577, height: 132))
        page.label(tr("Testdauer (s, 0 = endlos):"), 12, 104, 170)
        seconds = page.field("30", 186, 101, 60)
        page.label(tr("Paketgröße (0 = MTU):"), 290, 104, 170)
        size = page.field("0", 464, 101, 70)
        page.label(tr("Höchstens ausstehend:"), 12, 76, 170)
        outstandingLimit = page.field("8", 186, 73, 60)
        cycles = page.checkbox(tr("Neu verbinden alle"), 290, 76, 172)
        cycle = page.field("60", 464, 73, 45)
        page.label("s", 514, 76, 20)
        saves = page.checkbox(tr("Bitraten nach dem Test sichern"), 12, 48, 270)
        page.line(12, 38, 550)
        page.label(tr("Serveradresse:"), 12, 11, 105)
        server = page.field("", 120, 8, 150, placeholder: "00-11-22-33-44-55")
        page.label(tr("leer: Geräteauswahl"), 278, 11, 150, color: .secondaryLabelColor)
        start = page.button(tr("Test starten"), 440, 2, 130) { [weak self] in self?.toggleClient() }
        return page
    }

    private func serverPage() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 577, height: 132))
        page.label(tr("Adresse dieses Macs:"), 12, 98, 170, 22, size: 14)
        let own = Demo.isActive ? "aa-bb-cc-00-00-01" : (IOBluetoothHostController.default()?.addressAsString() as String?) ?? "?"
        page.value(own, 186, 98, 380, 22, size: 18)
        page.label(tr("Prüfung:"), 12, 62, 170)
        validation = page.popup([tr("Keine"), tr("Reihenfolge"), tr("Reihenfolge und Inhalt")], 183, 57, 220)
        validation.selectItem(at: 1)
        listen = page.button(tr("Server starten"), 440, 2, 130) { [weak self] in self?.toggleServer() }
        return page
    }

    override func didOpen() { if Demo.isActive { showDemo() } }
    override func didClose() {
        end()
        openNotification?.unregister()
        openNotification = nil
        listen?.title = tr("Server starten")
    }

    // MARK: Client

    private func toggleClient() {
        guard !Demo.isActive else { return }
        if timer != nil || channel != nil { return finish(tr("Test beendet")) }
        cycleCount = 0
        testBegan = Date()
        log = "Time\tkb/s\n"
        let text = server.stringValue.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            guard let selector = IOBluetoothDeviceSelectorController.deviceSelector(), selector.runModal() == Int32(kIOBluetoothUISuccess),
                  let device = (selector.getResults() as? [IOBluetoothDevice])?.first else { return }
            server.stringValue = device.address
        }
        connect()
    }

    private func connect() {
        guard let address = DeviceAddress(server.stringValue), let device = Monitor.device(address.description) else {
            return inform(tr("Ungültige Adresse"), tr("Erwartet werden sechs Bytes, zum Beispiel 00-11-22-33-44-55."))
        }
        isSender = true
        var new: IOBluetoothL2CAPChannel?
        let code = device.openL2CAPChannelAsync(&new, withPSM: Self.psm, delegate: self)
        guard code == kIOReturnSuccess else { return fail(code) }
        channel = new
        start?.title = tr("Stopp")
        status.stringValue = tr("Verbindung wird aufgebaut …")
    }

    private func fail(_ code: IOReturn) {
        ConnectionFailures.shared.add(code, device: server.stringValue)
        end()
        status.stringValue = tr("Keine Verbindung (%@). Läuft der Server auf dem anderen Mac?", String(format: "0x%08X", UInt32(bitPattern: code)))
    }

    private func fill() {
        guard isSender, timer != nil, let channel else { return }
        let limit = min(64, max(1, Int(outstandingLimit.stringValue) ?? 8))
        let mtu = Int(channel.outgoingMTU)
        let wanted = Int(size.stringValue) ?? 0
        let length = max(4, wanted <= 0 ? mtu : min(mtu, wanted))
        while outstanding < limit {
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: length, alignment: 4)
            for index in 4 ..< max(4, length) { buffer.storeBytes(of: UInt8(truncatingIfNeeded: index), toByteOffset: index, as: UInt8.self) }
            buffer.storeBytes(of: sequence.littleEndian, as: UInt32.self)
            bufferNumber += 1
            buffers[bufferNumber] = buffer
            let code = channel.writeAsync(buffer, length: UInt16(length), refcon: UnsafeMutableRawPointer(bitPattern: bufferNumber))
            guard code == kIOReturnSuccess else {
                buffers.removeValue(forKey: bufferNumber)?.deallocate()
                packetErrors += 1
                return
            }
            sequence &+= 1
            outstanding += 1
            packets += 1
            bytes += length
        }
    }

    // MARK: Server

    private func toggleServer() {
        guard !Demo.isActive else { return }
        if openNotification != nil {
            openNotification?.unregister()
            openNotification = nil
            end()
            listen?.title = tr("Server starten")
            status.stringValue = tr("Server beendet")
            return
        }
        openNotification = IOBluetoothL2CAPChannel.register(forChannelOpenNotifications: self, selector: #selector(channelOpened(_:channel:)),
                                                            withPSM: Self.psm, direction: kIOBluetoothUserNotificationChannelDirectionIncoming)
        guard openNotification != nil else { return inform(tr("Der Server startet nicht.")) }
        listen?.title = tr("Server beenden")
        status.stringValue = tr("Der Server wartet auf eine Verbindung.")
    }

    @objc private func channelOpened(_ notification: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        guard self.channel == nil else { _ = channel.close(); return }
        isSender = false
        self.channel = channel
        _ = channel.setDelegate(self)
        begin()
    }

    // MARK: Ablauf

    private func begin() {
        timer?.invalidate()
        began = Date()
        lastTick = began
        (bytes, packets, sequenceErrors, packetErrors, outstanding, lastBytes, sequence) = (0, 0, 0, 0, 0, 0, 0)
        if cycleCount == 0 { series.removeAll() }
        fields["role"]?.stringValue = isSender ? "Client" : "Server"
        fields["mtu"]?.stringValue = channel.map { String($0.outgoingMTU) } ?? "-"
        status.stringValue = tr("Test läuft")
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        fill()
    }

    private func tick() {
        let now = Date()
        let rate = Double(bytes - lastBytes) * 8 / 1000 / max(0.1, now.timeIntervalSince(lastTick))
        lastBytes = bytes
        lastTick = now
        series.append(rate, at: now)
        log += ISO8601DateFormatter().string(from: now) + String(format: "\t%.1f\n", rate)
        let elapsed = now.timeIntervalSince(began)
        for (key, text) in ["time": String(format: "%.0f", elapsed), "bytes": String(bytes), "bitrate": String(format: "%.0f kb/s", rate), "packets": String(packets),
                            "sequence": String(sequenceErrors), "errors": String(packetErrors), "outstanding": String(outstanding), "cycles": String(cycleCount)] {
            fields[key]?.stringValue = text
        }
        chart.now = now
        chart.lines = [.init(name: "", color: .systemBlue, points: series.points)]
        guard isSender else { return }
        if let limit = Double(seconds.stringValue), limit > 0, now.timeIntervalSince(testBegan) >= limit {
            finish(tr("Test beendet"))
        } else if cycles?.isOn == true, let every = Double(cycle.stringValue), every >= 5, elapsed >= every {
            reconnect()
        } else {
            // Falls eine Bestätigung ausgeblieben ist, geht es hier weiter.
            fill()
        }
    }

    /// Ende des ganzen Tests. `end` allein räumt nur die Verbindung auf.
    private func finish(_ text: String) {
        let hasLog = isSender && !series.points.isEmpty
        end()
        status.stringValue = text
        if hasLog, saves?.isOn == true { save(log, as: "Bluetooth Throughput.txt") }
    }

    private func reconnect() {
        let count = cycleCount + 1
        end()
        cycleCount = count
        start?.title = tr("Stopp")
        let timer = Timer(timeInterval: 2, repeats: false) { [weak self] _ in
            self?.cycleTimer = nil
            self?.connect()
        }
        RunLoop.main.add(timer, forMode: .common)
        cycleTimer = timer
        // Damit „Stopp“ auch in der Pause wirkt
        self.timer = timer
    }

    private func end() {
        timer?.invalidate()
        timer = nil
        cycleTimer?.invalidate()
        cycleTimer = nil
        let old = channel
        channel = nil
        _ = old?.setDelegate(nil)
        _ = old?.close()
        // Das System kann die Puffer kurz nach dem Schließen noch lesen.
        let left = Array(buffers.values)
        buffers.removeAll()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { left.forEach { $0.deallocate() } }
        start?.title = tr("Test starten")
    }

    func l2capChannelOpenComplete(_ channel: IOBluetoothL2CAPChannel!, status code: IOReturn) {
        guard self.channel === channel else { return }
        code == kIOReturnSuccess ? begin() : fail(code)
    }

    func l2capChannelClosed(_ channel: IOBluetoothL2CAPChannel!) {
        guard self.channel === channel else { return }
        finish(tr("Die Gegenstelle hat die Verbindung beendet."))
    }

    func l2capChannelWriteComplete(_ channel: IOBluetoothL2CAPChannel!, refcon: UnsafeMutableRawPointer!, status code: IOReturn) {
        guard let buffer = buffers.removeValue(forKey: Int(bitPattern: refcon)) else { return }
        buffer.deallocate()
        outstanding -= 1
        if code != kIOReturnSuccess { packetErrors += 1 } else { fill() }
    }

    func l2capChannelData(_ channel: IOBluetoothL2CAPChannel!, data pointer: UnsafeMutableRawPointer!, length: Int) {
        guard let pointer, !isSender else { return }
        packets += 1
        bytes += length
        let level = validation.indexOfSelectedItem
        guard level > 0 else { return }
        guard length >= 4 else { packetErrors += 1; return }
        let number = UInt32(littleEndian: pointer.loadUnaligned(as: UInt32.self))
        if number != sequence { sequenceErrors += 1 }
        sequence = number &+ 1
        guard level > 1 else { return }
        let data = UnsafeRawBufferPointer(start: pointer, count: length)
        if (4 ..< length).contains(where: { data[$0] != UInt8(truncatingIfNeeded: $0) }) { packetErrors += 1 }
    }

    private func showDemo() {
        let now = Date()
        for second in stride(from: -100.0, through: 0, by: 1) { series.append(1450 + 120 * sin(second / 6) + 50 * sin(second / 2.3), at: now.addingTimeInterval(second)) }
        chart.now = now
        chart.lines = [.init(name: "", color: .systemBlue, points: series.points)]
        server.stringValue = "aa-bb-cc-00-11-55"
        for (key, text) in ["role": "Client", "mtu": "1691", "time": "100", "bytes": "18125000", "bitrate": "1448 kb/s", "packets": "10718", "sequence": "0", "errors": "0", "outstanding": "8", "cycles": "0"] {
            fields[key]?.stringValue = text
        }
    }
}
