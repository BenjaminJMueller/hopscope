import AppKit

/// `--bildschirmfotos ORDNER`: öffnet jedes Fenster mit Beispieldaten, sichert ein
/// Bild davon und beendet die App. Läuft in der CI ohne Zugriff auf Bluetooth.
enum Screenshots {
    static var folder: URL? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--bildschirmfotos"), index + 1 < arguments.count else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    static func run(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Monitor.shared.fillDemo()
        EventLog.shared.add("Studio-Kopfhörer connected, handle: 0xB")
        EventLog.shared.add("Maus disconnected", .warning)
        var jobs: [(String, () -> NSWindow?)] = Windows.Kind.allCases.map { kind in (kind.rawValue, { Windows.open(kind).window }) }
        jobs.append(("inspector", { Windows.openInspectors(); return Windows.inspectors().first?.window }))
        for index in 0 ..< 4 {
            jobs.append(("information\(index)", {
                Windows.openDeviceInformation("aa-bb-cc-00-11-22")
                (Windows.information() as? DeviceInformationWindow)?.showTab(index)
                return Windows.information()?.window
            }))
        }
        for index in 1 ..< 6 {
            jobs.append(("hostController\(index)", {
                let window = Windows.open(.hostController) as? HostControllerWindow
                window?.showTab(index)
                return window?.window
            }))
        }
        next(jobs[...], folder)
    }

    private static func next(_ jobs: ArraySlice<(String, () -> NSWindow?)>, _ folder: URL) {
        guard let (name, open) = jobs.first else { exit(0) }
        let window = open()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let window { save(window, folder.appendingPathComponent(name + ".png")) }
            print("Bild: \(name)")
            next(jobs.dropFirst(), folder)
        }
    }

    /// Zeichnet den Fensterinhalt samt Rahmen ohne Bildschirmaufnahme (keine Freigabe nötig).
    private static func save(_ window: NSWindow, _ url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        // Doppelte Auflösung, damit die Bilder auch auf Retina-Bildschirmen scharf sind
        guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        image.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}
