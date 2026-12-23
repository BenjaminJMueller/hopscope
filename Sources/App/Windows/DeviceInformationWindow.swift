import AppKit
import BluetoothKit
import IOBluetooth

/// „Bluetooth™ Device Information“
final class DeviceInformationWindow: ExplorerWindow {
    private let address: String
    private let device: IOBluetoothDevice?
    private var name = NSTextField(), status = NSTextField(), features = NSTextField()
    private var values: [String: NSTextField] = [:]
    private let grid = FeatureGrid()
    private let classView = ClassOfDeviceView(editable: false)
    private var services = NSTextView()
    private var states: [String: NSButton] = [:]
    private var marks: [String: NSTextField] = [:]
    private var summary: [String: NSTextField] = [:]
    private var icon = NSImageView()
    private var pairing: IOBluetoothDevicePair?
    private let tabs = NSTabView()

    init(address: String) {
        self.address = address
        device = Monitor.device(address)
        super.init("Bluetooth Device Information", 701, 624, resizable: true, name: nil)
        root.add(tabs, 13, 40, 675, 578, pin: .fill)
        status = root.label("", 17, 18, 560, pin: .bottom)
        root.button(tr("Aktualisieren"), 560, 8, 127, pin: .bottomRight) { [weak self] in self?.query() }
        addTab("General", general())
        addTab("Class Of Device", classView)
        addTab("Services", servicePage())
        addTab("Summary", summaryPage())
    }

    private func addTab(_ title: String, _ view: NSView) {
        // Umhüllung, damit die Seite beim Vergrößern oben links stehen bleibt
        let size = NSSize(width: 655, height: 532)
        let holder = NSView(frame: NSRect(origin: .zero, size: size))
        view.setFrameOrigin(NSPoint(x: 0, y: size.height - view.frame.height))
        view.autoresizingMask = title == "Services" ? .fill : .topLeft
        holder.addSubview(view)
        let item = NSTabViewItem(identifier: title)
        item.label = title
        item.view = holder
        tabs.addTabViewItem(item)
    }

    func showTab(_ index: Int) { tabs.selectTabViewItem(at: index) }

    private func general() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 655, height: 532))
        name = page.label(tr("unbekannt"), 14, 500, 627, 22, size: 15, bold: true)
        let version = page.box("", 6, 401, 643, 92)
        for (key, title, x, y) in [("address", tr("Adresse:"), 12.0, 58.0), ("manufacturer", tr("Hersteller:"), 12, 36),
                                   ("core", "Core Spec Version:", 341, 58), ("lmp", "LMP Version:", 341, 36), ("sub", "LMP Subversion:", 341, 14)] {
            version.label(title, x, y, x < 100 ? 90 : 135, align: .right)
            values[key] = version.value(tr("unbekannt"), x + (x < 100 ? 96 : 141), y, x < 100 ? 235 : 150)
        }
        let box = page.box("", 6, 70, 643, 327)
        box.label("Features Data:", 10, 296, 100)
        features = box.value("n/a", 114, 296, 500)
        box.label("Feature Flags:", 10, 274, 100)
        box.add(grid, 6, 14, 625, 250)
        let actions = page.box("", 6, 9, 643, 55)
        let buttons: [(String, String, () -> Void)] = [
            ("connected", tr("Verbunden"), { [weak self] in self?.toggleConnection() }), ("configured", tr("Eingerichtet"), {}),
            ("favorite", tr("Favorit"), { [weak self] in self?.toggleFavorite() }), ("paired", tr("Gekoppelt"), { [weak self] in self?.togglePairing() }),
        ]
        for (index, entry) in buttons.enumerated() {
            let button = actions.checkbox(entry.1, 60 + CGFloat(index) * 135, 17, 130) { entry.2() }
            states[entry.0] = button
        }
        states["configured"]?.disable(tr("Das richtet macOS heute selbst ein."))
        return page
    }

    private func servicePage() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 655, height: 532))
        page.label(tr("Diensteinträge (SDP) des Geräts als Text"), 14, 507, 621, pin: .top)
        services = page.textArea(17, 17, 621, 482)
        return page
    }

    private static let chip = [("edr2", "Enhanced Data Rate (2Mb):", 25), ("edr3", "Enhanced Data Rate (3Mb):", 26), ("ssp", "Secure Simple Pairing:", 51),
                               ("eir", "Extended Inquiry Response:", 48), ("sco", "SCO Links:", 11), ("esco", "eSCO Links:", 31)]
    private static let profiles: [(String, UInt16)] = [
        ("Headset:", 0x1108), ("Handsfree (HFP):", 0x111E), ("Handsfree Audio Gateway:", 0x111F), ("A2DP Source:", 0x110A), ("A2DP Sink:", 0x110B),
        ("AVRCP Target:", 0x110C), ("AVRCP Controller:", 0x110E), ("File Transfer (FTP):", 0x1106), ("Object Push (OPP):", 0x1105),
        ("Human Interface Device (HID):", 0x1124), ("Personal Area Network (PAN):", 0x1115), ("Dial Up Networking (DUN):", 0x1103),
        ("Serial Port (SPP):", 0x1101), ("Device Identification (DID):", 0x1200),
    ]

    private func summaryPage() -> NSView {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 655, height: 532))
        icon = page.add(NSImageView(), 30, 410, 80, 100)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = .secondaryLabelColor
        summary["name"] = page.label("", 154, 476, 458, 26, size: 18, bold: true)
        page.label("Bluetooth Core Spec:", 154, 454, 145, align: .right)
        summary["core"] = page.value("-", 305, 454, 280)
        page.label(tr("Hersteller:"), 154, 434, 145, align: .right)
        summary["manufacturer"] = page.value("-", 305, 434, 340)
        page.label("Chip Features", 36, 398, 270, 19, size: 14, bold: true, align: .center)
        page.label("Supported Profiles", 325, 398, 287, 19, size: 14, bold: true, align: .center)
        page.line(36, 390, 281)
        page.line(325, 390, 287)
        for (index, entry) in Self.chip.enumerated() {
            let y = 364 - CGFloat(index) * 23
            page.label(entry.1, 28, y, 237, align: .right)
            marks[entry.0] = page.label("-", 278, y, 30, align: .center)
        }
        for (index, entry) in Self.profiles.enumerated() {
            let y = 364 - CGFloat(index) * 23
            page.label(entry.0, 325, y, 250, align: .right)
            marks[String(entry.1)] = page.label("-", 586, y, 30, align: .center)
        }
        page.label(tr("Ein Teil der Angaben stammt aus dem Zwischenspeicher von macOS."), 8, 4, 500, size: 11, color: .secondaryLabelColor)
        return page
    }

    override func didOpen() {
        refresh()
        // Der Hersteller steht oft nur in system_profiler, und das antwortet erst nach einem Moment.
        if device != nil { SystemFeed.shared.refresh { [weak self] in self?.refresh() } }
        if device?.isConnected() == true || (device?.services as? [Any])?.isEmpty ?? false { query() }
    }

    // MARK: Anzeigen

    private func setMark(_ key: String, _ on: Bool?) {
        marks[key]?.stringValue = on.map { $0 ? "✓" : "✗" } ?? "-"
        marks[key]?.textColor = on == true ? .systemGreen : on == false ? .systemRed : .secondaryLabelColor
        marks[key]?.setAccessibilityLabel(on.map(yesNo) ?? tr("unbekannt"))
    }

    private func refresh() {
        guard let device else { return showDemo() }
        let title = device.title
        name.stringValue = title
        window?.title = "\(title), Bluetooth Device Information"
        summary["name"]?.stringValue = title
        values["address"]?.stringValue = address
        let handle = device.activeHandle
        show(version: handle.flatMap { HCI.shared.remoteVersion($0) } ?? device.cachedVersion)
        show(features: handle.flatMap { HCI.shared.remoteFeatures($0) })
        classView.value = UInt32(device.classOfDevice)
        setIcon(Int(device.classOfDevice >> 8 & 0x1F))
        states["connected"]?.isOn = device.isConnected()
        states["favorite"]?.isOn = device.isFavorite()
        states["paired"]?.isOn = device.isPaired()
        states["configured"]?.isOn = device.hiddenBool("isConfigured") ?? false
        let records = (device.services as? [IOBluetoothSDPServiceRecord]) ?? []
        services.string = records.isEmpty ? tr("Keine Diensteinträge bekannt. „Aktualisieren“ fragt das Gerät danach.") : ServiceText.text(records)
        for (_, uuid) in Self.profiles {
            setMark(String(uuid), records.isEmpty ? nil : device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: uuid)) != nil)
        }
    }

    private func show(version: HCI.RemoteVersion?) {
        let manufacturer = version.flatMap { manufacturerName($0.manufacturer, lmp: $0.lmp) } ?? device?.vendorName
        values["manufacturer"]?.stringValue = manufacturer ?? tr("unbekannt")
        summary["manufacturer"]?.stringValue = manufacturer ?? "-"
        guard let version else { return }
        values["core"]?.stringValue = AssignedNumbers.lmpVersion(version.lmp) ?? tr("unbekannt")
        values["lmp"]?.stringValue = String(format: "0x%X", version.lmp)
        values["sub"]?.stringValue = String(format: "0x%04X", version.subversion)
        summary["core"]?.stringValue = AssignedNumbers.lmpVersion(version.lmp) ?? "-"
    }

    private func show(features bytes: [UInt8]?) {
        grid.bytes = bytes
        features.stringValue = bytes.map { Hex.string($0) } ?? tr("nur bei bestehender Verbindung")
        for (key, _, bit) in Self.chip { setMark(key, bytes.map { LMPFeatures.isSet(bit, in: $0) }) }
    }

    private func setIcon(_ major: Int) {
        let symbols = [1: "laptopcomputer", 2: "iphone", 3: "network", 4: "headphones", 5: "computermouse", 6: "printer", 7: "applewatch", 9: "heart"]
        icon.image = NSImage(systemSymbolName: symbols[major] ?? "questionmark.circle", accessibilityDescription: nil)
    }

    private func showDemo() {
        name.stringValue = "Studio-Kopfhörer"
        summary["name"]?.stringValue = name.stringValue
        values["address"]?.stringValue = address
        show(version: .init(lmp: 12, manufacturer: 0x004C, subversion: 0x4306))
        show(features: [0xBF, 0xFE, 0xCF, 0xFE, 0xDB, 0xFF, 0x7B, 0x87])
        classView.value = 0x240418
        setIcon(4)
        states["connected"]?.isOn = true
        states["paired"]?.isOn = true
        services.string = "Service 1: Audio Sink\n    L2CAP PSM: 0x0019\n    0x0001 ServiceClassIDList:\n        sequence {\n            uuid Audio Sink (0x110B)\n        }"
        for (_, uuid) in Self.profiles { setMark(String(uuid), [0x111E, 0x110B, 0x110C, 0x110E, 0x1200].contains(uuid)) }
    }

    // MARK: Abfragen und Ändern

    private func query() {
        guard let device else { return }
        status.stringValue = tr("Die App fragt das Gerät ab …")
        let code = device.performSDPQuery(self)
        if code != kIOReturnSuccess { finished(code) }
    }

    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status code: IOReturn) { finished(code) }

    private func finished(_ code: IOReturn) {
        ConnectionFailures.shared.add(code, device: address)
        status.stringValue = code == kIOReturnSuccess ? tr("Zuletzt abgefragt: %@", DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))
            : tr("Das Gerät antwortet nicht (%@). Ist es eingeschaltet und in der Nähe?", String(format: "0x%08X", UInt32(bitPattern: code)))
        refresh()
    }

    private func toggleConnection() {
        guard let device else { return }
        if device.isConnected() {
            refresh()
            confirm(tr("„%@“ trennen?", device.title), tr("Das Gerät bleibt gekoppelt."), action: tr("Trennen")) { [weak self] in
                _ = device.closeConnection()
                self?.refresh()
            }
        } else {
            status.stringValue = tr("Verbindung wird aufgebaut …")
            let code = device.openConnection(self)
            if code != kIOReturnSuccess { finished(code) }
        }
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status code: IOReturn) { finished(code) }

    private func toggleFavorite() {
        guard let device else { return }
        _ = device.isFavorite() ? device.removeFromFavorites() : device.addToFavorites()
        refresh()
    }

    private func togglePairing() {
        guard let device else { return }
        if device.isPaired() {
            refresh()
            confirm(tr("Kopplung mit „%@“ aufheben?", device.title), tr("Danach lässt sich das Gerät erst nach erneutem Koppeln wieder benutzen."), action: tr("Kopplung aufheben")) { [weak self] in
                if !device.hiddenCall("remove") { self?.inform(tr("Das geht nur noch in den Systemeinstellungen unter Bluetooth.")) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.refresh() }
            }
        } else {
            // Die Rückfragen beim Koppeln (Zahlenvergleich) zeigt macOS selbst.
            pairing = IOBluetoothDevicePair(device: device)
            pairing?.delegate = self
            status.stringValue = tr("Kopplung läuft …")
            if let code = pairing?.start(), code != kIOReturnSuccess { finished(code) }
        }
    }
}

extension DeviceInformationWindow: IOBluetoothDevicePairDelegate {
    func devicePairingFinished(_ sender: Any!, error: IOReturn) {
        finished(error)
        pairing = nil
    }

    func devicePairingUserConfirmationRequest(_ sender: Any!, numericValue: BluetoothNumericValue) {
        guard let window, let pair = sender as? IOBluetoothDevicePair else { return }
        let alert = NSAlert()
        alert.messageText = tr("Zeigt das Gerät diese Zahl?")
        alert.informativeText = String(format: "%06d", numericValue)
        alert.addButton(withTitle: tr("Ja, koppeln"))
        alert.addButton(withTitle: tr("Nein"))
        alert.beginSheetModal(for: window) { pair.replyUserConfirmation($0 == .alertFirstButtonReturn) }
    }

    func devicePairingUserPasskeyNotification(_ sender: Any!, passkey: BluetoothPasskey) {
        inform(tr("Bitte auf dem Gerät eingeben:"), String(format: "%06d", passkey))
    }
}
