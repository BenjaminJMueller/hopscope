import AppKit
import BluetoothKit

/// „Event Log“
final class EventLogWindow: ExplorerWindow {
    private var view = NSTextView()
    private var warnings: NSTextField?
    private var errors: NSTextField?

    init() {
        super.init("Event Log", 560, 309, resizable: true, name: "Event Log")
        view = root.textArea(0, 38, 560, 271)
        warnings = root.value("0", 4, 20, 34, 13, size: 10, align: .right, pin: .bottomLeft)
        errors = root.value("0", 4, 5, 34, 13, size: 10, align: .right, pin: .bottomLeft)
        root.label(tr("Warnungen"), 42, 20, 62, 13, size: 10, pin: .bottomLeft)
        root.label(tr("Fehler"), 42, 5, 62, 13, size: 10, pin: .bottomLeft)
        var enabled: NSButton?
        enabled = root.checkbox(tr("Aktiv"), 108, 17, 65, on: true, small: true, pin: .bottomLeft) { EventLog.shared.isEnabled = enabled?.isOn ?? true }
        var mirror: NSButton?
        mirror = root.checkbox(tr("Kopie in /tmp"), 175, 17, 110, small: true, pin: .bottomLeft) { EventLog.shared.mirrorsToFile = mirror?.isOn ?? false }
        mirror?.toolTip = EventLog.mirrorPath
        var show: NSButton?
        show = root.checkbox(tr("Bei Fehlern anzeigen"), 108, 1, 170, small: true, pin: .bottomLeft) {
            UserDefaults.standard.set(show?.isOn ?? false, forKey: Self.showKey)
        }
        show?.isOn = UserDefaults.standard.bool(forKey: Self.showKey)
        root.button(tr("Leeren"), 286, 3, 84, 30, pin: .bottomRight) { EventLog.shared.clear() }
        root.button(tr("Sichern …"), 368, 3, 98, 30, pin: .bottomRight) { [weak self] in self?.save(EventLog.shared.text, as: "Event Log.txt") }
        root.button(tr("Schließen"), 462, 3, 94, 30, pin: .bottomRight) { [weak self] in self?.window?.performClose(nil) }
    }

    static let showKey = "ShowEventLogOnErrors"

    override func didOpen() {
        reload()
    }

    func reload() {
        view.string = EventLog.shared.text
        counts()
        view.scrollToEndOfDocument(nil)
    }

    func append(_ entry: EventLog.Entry) {
        let isAtEnd = view.visibleRect.maxY >= view.bounds.maxY - 30
        let text = (view.string.isEmpty ? "" : "\n") + EventLog.line(entry)
        view.textStorage?.append(NSAttributedString(string: text, attributes: [.font: view.font ?? .systemFont(ofSize: 11), .foregroundColor: NSColor.textColor]))
        counts()
        if isAtEnd { view.scrollToEndOfDocument(nil) }
    }

    private func counts() {
        warnings?.stringValue = String(EventLog.shared.warnings)
        errors?.stringValue = String(EventLog.shared.errors)
    }
}

/// „Bluetooth HCI Decoder“
final class HCIDecoderWindow: ExplorerWindow {
    private var opcode = NSTextField(), group = NSTextField(), command = NSTextField(), opcodeText = NSTextField()
    private var event = NSTextField(), eventText = NSTextField(), status = NSTextField(), statusText = NSTextField()

    init() {
        super.init("Bluetooth HCI Decoder", 585, 311, name: "Bluetooth HCI Decoder")
        let top = root.box("OpCode", 17, 211, 551, 93)
        top.label("OpCode:", 14, 40, 86)
        opcode = top.field("0x1405", 102, 37, 64) { [weak self] in self?.decodeOpcode() }
        top.label(tr("Gruppe:"), 172, 40, 54)
        group = top.field("", 226, 37, 52) { [weak self] in self?.decodeParts() }
        top.label(tr("Befehl:"), 283, 40, 74)
        command = top.field("", 358, 37, 60) { [weak self] in self?.decodeParts() }
        top.label(tr("Beschreibung:"), 14, 11, 96)
        opcodeText = top.value("", 112, 11, 420)
        top.button(tr("Bytes tauschen"), 424, 33, 122) { [weak self] in self?.swap() }

        let middle = root.box(tr("Ereignis"), 17, 114, 551, 93)
        middle.label("Event Code:", 14, 40, 86)
        event = middle.field("0x0E", 102, 37, 64) { [weak self] in self?.decodeEvent() }
        middle.label(tr("Beschreibung:"), 14, 11, 96)
        eventText = middle.value("", 112, 11, 420)

        let bottom = root.box("Status", 17, 17, 551, 93)
        bottom.label("Status Code:", 14, 40, 86)
        status = bottom.field("0x08", 102, 37, 64) { [weak self] in self?.decodeStatus() }
        bottom.label(tr("Beschreibung:"), 14, 11, 96)
        statusText = bottom.value("", 112, 11, 420)
        decodeOpcode()
        decodeEvent()
        decodeStatus()
    }

    /// Wie in PacketLogger hexadezimal, mit oder ohne 0x.
    private func number(_ field: NSTextField) -> UInt16? {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        return UInt16(text.hasPrefix("0x") ? String(text.dropFirst(2)) : text, radix: 16)
    }

    private func decodeOpcode() {
        guard let value = number(opcode) else { return opcodeText.stringValue = tr("Hexadezimale Zahl erwartet") }
        group.stringValue = String(format: "0x%02X", HCINames.group(value))
        command.stringValue = String(format: "0x%03X", HCINames.commandField(value))
        opcodeText.stringValue = HCINames.command(value) ?? tr("Unbekannter Befehl")
    }

    private func decodeParts() {
        guard let first = number(group), let second = number(command), first <= 0x3F, second <= 0x3FF else {
            return opcodeText.stringValue = tr("Gruppe bis 0x3F, Befehl bis 0x3FF")
        }
        opcode.stringValue = String(format: "0x%04X", HCINames.opcode(group: UInt8(first), command: second))
        decodeOpcode()
    }

    private func swap() {
        guard let value = number(opcode) else { return }
        opcode.stringValue = String(format: "0x%04X", value.byteSwapped)
        decodeOpcode()
    }

    private func decodeEvent() {
        guard let value = number(event), value <= 0xFF else { return eventText.stringValue = tr("Hexadezimale Zahl bis 0xFF erwartet") }
        eventText.stringValue = HCINames.event(UInt8(value)) ?? tr("Unbekanntes Ereignis")
    }

    private func decodeStatus() {
        guard let value = number(status), value <= 0xFF else { return statusText.stringValue = tr("Hexadezimale Zahl bis 0xFF erwartet") }
        statusText.stringValue = AssignedNumbers.hciError(UInt8(value))
    }
}

/// „RSSI Sweep“: misst die verbundenen Geräte mehrfach.
/// Heutige Controller lassen das nicht zu. Das Fenster misst deshalb das Signal der
/// verbundenen Geräte über mehrere Durchgänge.
final class RSSISweepWindow: ExplorerWindow {
    private let chart = ChartView("Raw RSSI (dBm)", range: -100 ... -20)
    private var status = NSTextField(), maximum = NSTextField(), average = NSTextField(), count = NSTextField()
    private var startStop: NSButton?
    private var samples: [String: [Int]] = [:]
    private var log: [String] = []
    private var done = 0
    private var isRunning = false

    init() {
        super.init("RSSI Sweep", 566, 350, resizable: true, name: "RSSI Sweep")
        root.button(tr("Protokoll sichern …"), 14, 315, 160, pin: .topLeft) { [weak self] in
            self.map { $0.save($0.log.joined(separator: "\n"), as: "RSSI Sweep.txt") }
        }
        let restore = root.button("Force Restore", 262, 315, 124, pin: .topRight) {}
        restore.disable(tr("Nicht nötig: die Messung verändert den Controller nicht."))
        root.button(tr("Leeren"), 386, 315, 93, pin: .topRight) { [weak self] in self?.clear() }
        startStop = root.button("Start", 476, 315, 80, pin: .topRight) { [weak self] in self?.toggle() }
        root.add(chart, 20, 58, 528, 252, pin: .fill)
        maximum = root.value("", 22, 34, 175, pin: .bottomLeft)
        average = root.value("", 203, 34, 175, pin: .bottomLeft)
        root.label(tr("Durchgänge"), 420, 37, 90, 13, size: 11, align: .right, pin: .bottomRight)
        count = root.field("10", 514, 33, 36, pin: .bottomRight)
        status = root.label(tr("Misst das Funksignal der verbundenen Geräte."), 20, 8, 528, size: 11, color: .secondaryLabelColor, pin: .bottom)
        status.toolTip = tr("Ein Durchlauf über einzelne Kanäle bräuchte einen Testmodus, den heutige Controller nicht freigeben.")
    }

    override func didClose() { if isRunning { toggle() } }

    private func toggle() {
        isRunning.toggle()
        startStop?.title = isRunning ? tr("Stopp") : "Start"
        guard isRunning else { return Monitor.shared.stop(self) }
        clear()
        Monitor.shared.observe(self) { [weak self] in self?.measure() }
    }

    private func clear() {
        samples.removeAll()
        log.removeAll()
        done = 0
        chart.lines = []
        maximum.stringValue = ""
        average.stringValue = ""
    }

    private func measure() {
        let target = min(1000, max(1, Int(count.stringValue) ?? 10))
        chart.now = Date()
        chart.lines = Monitor.shared.lines(.rawRSSI)
        chart.note = Notes.chart(.rawRSSI)
        done += 1
        for link in Monitor.shared.links {
            guard let rssi = link.rawRSSI else { continue }
            samples[link.address, default: []].append(rssi)
            log.append("\(done)\t\(link.address)\t\(rssi) dBm")
        }
        let all = samples.values.flatMap { $0 }
        if let best = all.max() {
            maximum.stringValue = tr("Höchster Wert: %d dBm", best)
            average.stringValue = tr("Mittelwert: %.1f dBm", Double(all.reduce(0, +)) / Double(all.count))
        }
        status.stringValue = all.isEmpty ? Notes.chart(.rawRSSI) : tr("Durchgang %d von %d", done, target)
        // Nicht im Rückruf abmelden: Monitor geht gerade seine Beobachter durch.
        if done >= target { DispatchQueue.main.async { [weak self] in self.map { if $0.isRunning { $0.toggle() } } } }
    }
}

/// „Controller Options“
final class ControllerOptionsWindow: ExplorerWindow {
    init() {
        super.init("Controller Options", 524, 431, name: "special_window")
        let daemon = root.box(tr("Bluetooth-Dienst"), 17, 337, 490, 84)
        for (title, y) in [(tr("Verbindungen nie ablehnen"), 34.0), (tr("Keine SDP-Abfragen bei verbundenen Eingabegeräten"), 12)] {
            daemon.checkbox(title, 16, y, 450).disable(Notes.gone)
        }
        let timer = root.box(tr("Ruhezustand des Controllers"), 17, 239, 490, 96)
        timer.label(tr("Controller schläft nach"), 12, 46, 160)
        timer.field("", 176, 43, 62).disable(Notes.gone)
        timer.label(tr("ms ohne Aktivität"), 246, 46, 130)
        timer.button(tr("Setzen"), 385, 38, 95) {}.disable(Notes.gone)
        timer.button(tr("Löschen"), 385, 6, 95) {}.disable(Notes.gone)
        timer.label(tr("Apple hat die Einstellung im NVRAM entfernt."), 12, 16, 360, size: 11, color: .secondaryLabelColor)

        let module = root.box(tr("Bluetooth-Modul"), 17, 58, 490, 176)
        let rows: [(String, String, CGFloat, (() -> Void)?)] = [
            (tr("USB-Modul neu anmelden"), tr("Neu anmelden"), 110, nil),
            (tr("Modul aus- und wieder einschalten"), "BTRS", 78, { [weak self] in self?.power(cycle: true) }),
            (tr("Bluetooth einschalten"), "BTPU", 46, { [weak self] in self?.set(true) }),
            (tr("Bluetooth ausschalten"), "BTPD", 14, { [weak self] in self?.power(cycle: false) }),
        ]
        for (title, button, y, run) in rows {
            module.label(title, 16, y + 8, 270)
            let control = module.button(button, 300, y, 130) { run?() }
            if run == nil { control.disable(tr("Das Modul hängt bei heutigen Macs nicht mehr am USB.")) }
        }
        root.button(tr("Schließen"), 404, 13, 106) { [weak self] in self?.window?.performClose(nil) }
    }

    private func power(cycle: Bool) {
        confirm(cycle ? tr("Bluetooth neu starten?") : tr("Bluetooth ausschalten?"),
                tr("Alle Verbindungen brechen ab. Mit Bluetooth-Tastatur oder -Maus lässt sich der Mac danach nicht bedienen, bis Bluetooth wieder an ist."),
                action: cycle ? tr("Neu starten") : tr("Ausschalten")) { [weak self] in
            guard cycle else { self?.set(false); return }
            HCI.shared.restart { error in
                if let error { self?.inform(tr("Das hat nicht geklappt."), "\(error)") }
            }
        }
    }

    private func set(_ on: Bool) {
        do { try HCI.shared.setPower(on) } catch { inform(tr("Das hat nicht geklappt."), "\(error)") }
    }
}

private extension NSTextField {
    func disable(_ reason: String) { isEnabled = false; toolTip = reason }
}

/// „Host Controller Selector“
final class ControllerSelectorWindow: ExplorerWindow {
    private var popup = NSPopUpButton()

    init() {
        super.init("Host Controller Selector", 444, 176, name: "HCIControllerSelector")
        root.label(tr("Zeigt, welcher Bluetooth-Controller aktiv ist."), 17, 122, 410, 34, wraps: true)
        root.label(tr("Host Controller:"), 17, 88, 200)
        popup = root.popup([tr("Keiner")], 17, 56, 410)
        root.button(tr("Liste aktualisieren"), 14, 12, 150) { [weak self] in self?.refresh() }
        root.button(tr("Schließen"), 225, 12, 102) { [weak self] in self?.window?.performClose(nil) }
        root.button(tr("Aktivieren"), 325, 12, 105) {}.disable(tr("macOS benutzt nur noch den eingebauten Controller. Umschalten auf USB-Adapter geht nicht mehr."))
    }

    override func didOpen() { refresh() }

    private func refresh() {
        SystemFeed.shared.refresh { [weak self] in
            let c = SystemFeed.shared.profile?.controller ?? [:]
            guard let self else { return }
            self.popup.removeAllItems()
            guard !c.isEmpty else { return self.popup.addItem(withTitle: Demo.isActive ? "BCM_4388 (PCIe) [ACTIVE]" : tr("Keiner")) }
            self.popup.addItem(withTitle: "\(c["controller_chipset"] ?? "?") (\(c["controller_transport"] ?? "?")), \(c["controller_vendorID"] ?? "") [ACTIVE]")
        }
    }
}

/// „Audio Options“. Heutiges macOS wertet diese Voreinstellungen nicht mehr aus: den Hintergrundprozess
/// BluetoothAudioAgent gibt es nicht mehr, den Codec wählt bluetoothd selbst. Das Fenster zeigt deshalb nur
/// noch an und kann früher gesetzte Werte entfernen.
final class AudioOptionsWindow: ExplorerWindow {
    private static let domain = "com.apple.BluetoothAudioAgent"
    private static let packetsKey = "Stream - Max Outstanding Packets (editable)"
    private static var reason: String { tr("macOS beachtet diese Einstellung nicht mehr und wählt den Codec selbst.") }
    private var boxes: [(key: String, box: NSButton)] = []
    private var sliders: [(key: String, slider: NSSlider, field: NSTextField, fallback: Int)] = []
    private var packets = NSTextField()
    private var active: NSTextField?
    private var resetButton: NSButton?

    init() {
        super.init("Audio Options", 500, 540, name: "audio_options_window")
        root.label(tr("macOS wählt Codec und Bitrate heute selbst und beachtet diese früheren Einstellungen nicht mehr. Deshalb sind sie grau."),
                   20, 502, 460, 32, size: 11, color: .secondaryLabelColor, wraps: true)
        root.label(tr("Gerade aktiv:"), 20, 481, 90, 16, size: 12, bold: true)
        active = root.value("-", 112, 481, 370, 16, size: 12)
        let headset = root.box(tr("Freisprechen"), 17, 420, 466, 57)
        add(headset, tr("Freisprechprofil (HFP) aus, nur Headset"), "Disable HFP", 16, 10, 400)

        let codecs = root.box("Codecs", 17, 131, 466, 284)
        add(codecs, tr("aptX erzwingen"), "Enable AptX codec", 16, 234, 170)
        add(codecs, tr("aptX aus"), "Disable AptX codec", 16, 212, 170)
        add(codecs, tr("AAC aus"), "Disable AAC codec", 200, 234, 130)
        add(codecs, tr("AAC ein"), "Enable AAC codec", 200, 212, 130)
        add(codecs, "AAC CBR", "AAC CBR", 350, 234, 100)
        codecs.label("AAC Bitrate", 16, 184, 100)
        addSlider(codecs, "AAC Bitrate", 128, 320, 256, y: 180)
        let bitpool = codecs.box("SBC", 13, 8, 438, 160)
        addSlider(bitpool, "Apple Initial Bitpool (editable)", 2, 64, 35, y: 98, title: tr("Aktuell/Start:"))
        addSlider(bitpool, "Apple Bitpool Min (editable)", 2, 64, 2, y: 58, title: "Minimum:")
        addSlider(bitpool, "Apple Bitpool Max (editable)", 2, 64, 64, y: 18, title: "Maximum:")

        let stream = root.box(tr("Datenstrom"), 17, 50, 466, 77)
        stream.label(tr("Höchstens"), 16, 22, 80)
        packets = stream.field("15", 98, 19, 40)
        packets.disable(Self.reason)
        stream.label(tr("Pakete puffern"), 146, 22, 120)
        stream.button(tr("Setzen"), 275, 14, 90) {}.disable(Self.reason)

        resetButton = root.button(tr("Zurücksetzen"), 14, 13, 140) { [weak self] in self?.reset() }
        root.button(tr("Diagramme"), 156, 13, 120) { Windows.open(.audioGraphs) }
        root.button(tr("Schließen"), 384, 13, 106) { [weak self] in self?.window?.performClose(nil) }
    }

    private func add(_ view: NSView, _ title: String, _ key: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
        let box = view.checkbox(title, x, y, width)
        box.disable(Self.reason)
        boxes.append((key, box))
    }

    private func addSlider(_ view: NSView, _ key: String, _ low: Double, _ high: Double, _ fallback: Int, y: CGFloat, title: String? = nil) {
        if let title { view.label(title, 16, y + 4, 110) }
        let field = view.value("", 380, y + 4, 50)
        let slider = view.slider(low, high, 130, y, 240) {}
        slider.isEnabled = false
        slider.toolTip = Self.reason
        sliders.append((key, slider, field, fallback))
    }

    override func didOpen() {
        load()
        Monitor.shared.observe(self) { [weak self] in
            let audio = Monitor.shared.links.compactMap(\.audio).first
            self?.active?.stringValue = audio.map { [$0.codec ?? "-", $0.bitrateKbps.map { "\($0) kb/s" }].compactMap { $0 }.joined(separator: ", ") } ?? Notes.noAudio
        }
    }

    override func didClose() { Monitor.shared.stop(self) }

    private var keys: [String] { boxes.map(\.key) + sliders.map(\.key) + [Self.packetsKey] }
    private func read(_ key: String) -> Any? { Demo.isActive ? nil : CFPreferencesCopyAppValue(key as CFString, Self.domain as CFString) }

    private func load() {
        for (key, box) in boxes { box.isOn = read(key) as? Bool ?? false }
        for (key, slider, field, fallback) in sliders {
            slider.integerValue = read(key) as? Int ?? fallback
            field.stringValue = String(slider.integerValue)
        }
        packets.stringValue = String(read(Self.packetsKey) as? Int ?? 15)
        let hasValues = keys.contains { read($0) != nil }
        resetButton?.isEnabled = hasValues
        resetButton?.toolTip = hasValues ? tr("Entfernt früher gesetzte Werte.") : tr("Es sind keine Werte gesetzt.")
    }

    private func reset() {
        confirm(tr("Audio-Einstellungen zurücksetzen?"), tr("Die App entfernt nur die Werte aus diesem Fenster."), action: tr("Zurücksetzen")) { [weak self] in
            guard let self else { return }
            for key in self.keys { CFPreferencesSetAppValue(key as CFString, nil, Self.domain as CFString) }
            if !CFPreferencesAppSynchronize(Self.domain as CFString) { EventLog.shared.add(tr("Die Werte ließen sich nicht entfernen."), .error) }
            self.load()
        }
    }
}
