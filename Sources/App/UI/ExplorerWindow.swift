import AppKit

/// Grundlage aller Fenster: feste Maße, gemerkte Position, Start und Ende von
/// Messungen beim Öffnen und Schließen.
class ExplorerWindow: NSWindowController, NSWindowDelegate {
    let root: NSView

    init(_ title: String, _ width: CGFloat, _ height: CGFloat, resizable: Bool = false, panel: Bool = false, name: String? = nil) {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window: NSWindow
        if panel {
            style.remove(.miniaturizable)
            style.insert(.utilityWindow)
            let utility = NSPanel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
            utility.hidesOnDeactivate = false
            utility.isFloatingPanel = false
            window = utility
        } else {
            window = NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        }
        window.title = title
        window.isReleasedWhenClosed = false
        root = NSView(frame: frame)
        window.contentView = root
        window.contentMinSize = NSSize(width: min(width, max(250, width * 0.6)), height: min(height, max(100, height * 0.6)))
        super.init(window: window)
        window.delegate = self
        window.center()
        if let name, !Demo.isActive {
            window.setFrameAutosaveName(name)
            // Feste Fenster behalten ihre Größe auch dann, wenn eine ältere Version andere Maße hatte.
            if !resizable { window.setContentSize(frame.size) }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private(set) var isActive = false

    func open() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        guard !isActive else { return }
        isActive = true
        didOpen()
    }

    func windowWillClose(_ notification: Notification) {
        guard isActive else { return }
        isActive = false
        didClose()
    }

    /// Zum Überschreiben: Messung starten bzw. beenden.
    func didOpen() {}
    func didClose() {}

    /// Rückfrage vor einem Schritt, der etwas am System ändert.
    func confirm(_ text: String, _ detail: String, action: String, _ run: @escaping () -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = text
        alert.informativeText = detail
        alert.addButton(withTitle: action).hasDestructiveAction = true
        alert.addButton(withTitle: tr("Abbrechen"))
        alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { run() } }
    }

    func inform(_ text: String, _ detail: String = "") {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail
        // Eine Rückfrage kann noch offen sein. Erst danach erscheint die Meldung.
        DispatchQueue.main.async { alert.beginSheetModal(for: window) }
    }

    func save(_ text: String, as name: String) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do { try text.write(to: url, atomically: true, encoding: .utf8) } catch {
                self?.inform(tr("Speichern fehlgeschlagen."), error.localizedDescription)
            }
        }
    }
}
