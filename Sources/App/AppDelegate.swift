import AppKit
import BluetoothKit
import IOBluetooth
import IOBluetoothUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { NSApp.mainMenu = MainMenu.make(self) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = Screenshots.folder { return Screenshots.run(folder) }
        EventLog.shared.onChange = { entry in
            let window = Windows.existing(.eventLog) as? EventLogWindow
            if let entry { window?.append(entry) } else { window?.reload() }
            if entry?.level == .error, UserDefaults.standard.bool(forKey: EventLogWindow.showKey) { Windows.open(.eventLog) }
        }
        if Demo.isActive { Monitor.shared.fillDemo() }
        Monitor.shared.startNotifications()
        Updates.shared.start()
        if NSApp.windows.filter(\.isVisible).isEmpty { Windows.open(.dashboard) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { Windows.open(.dashboard) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, let window = Windows.open(.packets) as? PacketWindow else { return }
        window.load(url)
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemFeed.shared.stop()
        HCI.shared.finishRestart()
    }

    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: tr("Kein Produkt von Apple und nicht mit Apple verbunden."),
                                         attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor]),
        ])
    }

    @objc func openPacketFile(_ sender: Any?) { (Windows.open(.packets) as? PacketWindow)?.choose() }

    @objc func getDeviceInformation(_ sender: Any?) {
        if let selected = pickDevice(tr("Geräteinformation")) { Windows.openDeviceInformation(selected) }
    }

    /// Bekanntes Gerät auswählen oder eine Adresse eingeben
    private func pickDevice(_ title: String) -> String? {
        let paired = Demo.isActive ? [] : (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let alert = NSAlert()
        alert.messageText = tr("Welches Gerät?")
        alert.informativeText = tr("Ein gekoppeltes Gerät wählen oder die Adresse eines anderen eingeben.")
        let box = NSComboBox(frame: NSRect(x: 0, y: 0, width: 280, height: 26))
        box.addItems(withObjectValues: paired.map { "\($0.title) (\($0.address))" })
        box.placeholderString = "00-11-22-33-44-55"
        if !paired.isEmpty { box.selectItem(at: 0) }
        alert.accessoryView = box
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: tr("Abbrechen"))
        alert.window.initialFirstResponder = box
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        if let index = paired.firstIndex(where: { "\($0.title) (\($0.address))" == box.stringValue }) { return paired[index].address }
        if let address = DeviceAddress(box.stringValue) { return address.description }
        let failure = NSAlert()
        failure.messageText = tr("Ungültige Adresse")
        failure.informativeText = tr("Erwartet werden sechs Bytes, zum Beispiel 00-11-22-33-44-55.")
        failure.runModal()
        return nil
    }

    @objc func clearDiscovery(_ sender: Any?) { (Windows.existing(.discovery) as? DiscoveryWindow)?.clear() }

    @objc func testPairing(_ sender: Any?) { _ = IOBluetoothPairingController().runModal() }
    @objc func testSelector(_ sender: Any?) { _ = IOBluetoothDeviceSelectorController.deviceSelector()?.runModal() }
    @objc func testBrowser(_ sender: Any?) { _ = IOBluetoothServiceBrowserController(IOBluetoothServiceBrowserControllerOptions(0))?.runModal() }

    @objc func showInterfaces(_ sender: Any?) {
        let window = Windows.open(.eventLog)
        window.save(InterfaceProbe.report(), as: "Bluetooth Interfaces.txt")
    }

    @objc func openWebsite(_ sender: Any?) {
        if let url = (Bundle.main.object(forInfoDictionaryKey: "ProjectWebsite") as? String).flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
    }
}

/// Menüleiste mit allen Einträgen und Tastenkürzeln
enum MainMenu {
    /// Menüeintrag mit Closure. `target` allein genügt nicht: Menüeinträge halten ihr Ziel nur schwach.
    private final class Item: NSMenuItem {
        private let target_: ActionTarget
        init(_ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags, _ run: @escaping () -> Void) {
            target_ = ActionTarget(run)
            super.init(title: title, action: #selector(ActionTarget.fire(_:)), keyEquivalent: key)
            keyEquivalentModifierMask = modifiers
            target = target_
        }

        @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func plain(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }

    private static func window(_ title: String, _ kind: Windows.Kind, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        Item(title, key, modifiers) { Windows.open(kind) }
    }

    static func make(_ delegate: AppDelegate) -> NSMenu {
        let shift: NSEvent.ModifierFlags = [.command, .shift], option: NSEvent.ModifierFlags = [.command, .option], all: NSEvent.ModifierFlags = [.command, .shift, .option]
        func line() -> NSMenuItem { .separator() }
        let services = NSMenu(title: tr("Dienste"))
        let servicesItem = NSMenuItem(title: tr("Dienste"), action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        NSApp.servicesMenu = services

        let name = (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? ProcessInfo.processInfo.processName
        let app = menu(name, [
            plain(tr("Über %@", name), #selector(AppDelegate.showAbout(_:)), target: delegate),
            plain(tr("Nach Updates suchen …"), #selector(Updates.check(_:)), target: Updates.shared),
            plain(tr("Updates automatisch suchen"), #selector(Updates.toggleAutomatic(_:)), target: Updates.shared), line(), servicesItem, line(),
            plain(tr("%@ ausblenden", name), #selector(NSApplication.hide(_:)), "h"),
            plain(tr("Andere ausblenden"), #selector(NSApplication.hideOtherApplications(_:)), "h", option),
            plain(tr("Alle einblenden"), #selector(NSApplication.unhideAllApplications(_:))), line(),
            plain(tr("%@ beenden", name), #selector(NSApplication.terminate(_:)), "q"),
        ])
        let file = menu(tr("Ablage"), [
            plain(tr("Mitschnitt öffnen …"), #selector(AppDelegate.openPacketFile(_:)), "o", target: delegate), line(),
            plain(tr("Schließen"), #selector(NSWindow.performClose(_:)), "w"),
        ])
        let edit = menu(tr("Bearbeiten"), [
            plain(tr("Widerrufen"), Selector(("undo:")), "z"), plain(tr("Wiederholen"), Selector(("redo:")), "z", shift), line(),
            plain(tr("Ausschneiden"), #selector(NSText.cut(_:)), "x"), plain(tr("Kopieren"), #selector(NSText.copy(_:)), "c"),
            plain(tr("Einsetzen"), #selector(NSText.paste(_:)), "v"), plain(tr("Löschen"), #selector(NSText.delete(_:))),
            plain(tr("Alles auswählen"), #selector(NSText.selectAll(_:)), "a"),
        ])
        let devices = menu(tr("Geräte"), [
            window("Status", .status, "s", all), window(tr("Verbindungen"), .connectionList), window(tr("Verbindungsabbrüche"), .hidMonitor, "c", all),
            window(tr("Verbindungsqualität"), .quality, "r", shift), plain(tr("Geräteinformation …"), #selector(AppDelegate.getDeviceInformation(_:)), "i", shift, target: delegate), line(),
            window(tr("Gerätesuche"), .discovery, "d"), plain(tr("Liste der Gerätesuche leeren"), #selector(AppDelegate.clearDiscovery(_:)), target: delegate), line(),
            window(tr("Low-Energy-Geräte"), .lowEnergy, "l", shift), line(), window(tr("Geräte in der Nähe"), .nearby, "b", shift),
        ])
        let panels = menu(tr("Bluetooth-Dialoge testen"), [
            // ⌘1 bis ⌘3 sind schon vergeben, deshalb zusätzlich ⌃.
            plain(tr("Kopplung …"), #selector(AppDelegate.testPairing(_:)), "1", [.command, .control], target: delegate),
            plain(tr("Geräteauswahl …"), #selector(AppDelegate.testSelector(_:)), "2", [.command, .control], target: delegate),
            plain(tr("Diensteauswahl …"), #selector(AppDelegate.testBrowser(_:)), "3", [.command, .control], target: delegate),
        ])
        let tools = menu(tr("Werkzeuge"), [
            window(tr("Pakete"), .packets, "p", shift), line(),
            window(tr("AFH-Monitor (gesamt)"), .afhComposite, "m", shift), window(tr("AFH-Monitor (je Gerät)"), .afhMultiple, "m", option),
            window("Bluetooth-Status", .status, "1"), window(tr("Bluetooth-Durchsatz"), .throughput, "2"), window(tr("WLAN- und Coex-Status"), .wifi, "3"),
            window(tr("Verbindungsdiagramme"), .linkCharacteristics, "4"), Item(tr("Geräte-Inspektoren"), "5", .command) { Windows.openInspectors() }, line(),
            window("RSSI Sweeper", .rssiSweep, "w", shift), window(tr("Durchsatztest"), .throughputTest, "t"), window(tr("Bekannte Geräte"), .deviceCache, "r"),
            window(tr("Bluetooth-Controller dieses Macs"), .hostController, "l"), window(tr("Software und Geräte zurücksetzen"), .modifySoftware, "u", shift),
            window(tr("Controller-Optionen …"), .controllerOptions, "s", shift), window(tr("Audio-Optionen …"), .audioOptions, "a", shift),
            window(tr("Audio-Diagramme …"), .audioGraphs, "a", all), line(),
            window("HCI Decoder", .hciDecoder, "d", shift), window(tr("Controller auswählen"), .controllerSelector, "k"), panels,
        ])
        let utilities = menu(tr("Dienstprogramme"), [window("Dashboard", .dashboard, "0"), window("Event Log", .eventLog, "0", shift)])
        let windows = menu(tr("Fenster"), [
            plain(tr("Im Dock ablegen"), #selector(NSWindow.performMiniaturize(_:)), "m"), plain(tr("Zoomen"), #selector(NSWindow.performZoom(_:))), line(),
            plain(tr("Alle nach vorne bringen"), #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.windowsMenu = windows.submenu
        let help = menu(tr("Hilfe"), [
            plain(tr("Projektseite öffnen"), #selector(AppDelegate.openWebsite(_:)), target: delegate),
            window(tr("Verbindungstest"), .connectionTest),
            plain(tr("Liste der Schnittstellen sichern …"), #selector(AppDelegate.showInterfaces(_:)), target: delegate),
        ])
        NSApp.helpMenu = help.submenu
        let main = NSMenu()
        [app, file, edit, devices, tools, utilities, windows, help].forEach(main.addItem)
        return main
    }
}
