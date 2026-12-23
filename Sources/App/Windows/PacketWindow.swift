import AppKit
import BluetoothKit
import UniformTypeIdentifiers

/// Paketansicht für Mitschnitte (.pklg von PacketLogger, btsnoop).
final class PacketWindow: ExplorerWindow, NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private struct Row { let index: Int; let proto: String; let title: String; let device: String; let isError: Bool; let media: Int }

    /// Liest Pakete der Reihe nach. Nötig, weil die Bedeutung von früheren Paketen abhängt.
    /// Nur auf `queue` benutzen.
    private final class Reader {
        private let packets: [LoggedPacket]
        private var decoder = HCIDecoder()
        private var next = 0
        private var last: DecodedPacket?
        init(_ packets: [LoggedPacket]) { self.packets = packets }

        func packet(_ index: Int) -> DecodedPacket? {
            if index == next - 1 { return last }
            if index < next { decoder = HCIDecoder(); next = 0 }
            while next <= index, next < packets.count {
                last = autoreleasepool { decoder.decode(packets[next]) }
                next += 1
            }
            return last
        }
    }

    final class Node: NSObject {
        let field: DecodedField
        let children: [Node]
        init(_ field: DecodedField) { self.field = field; children = field.children.map(Node.init) }
    }

    private let queue = DispatchQueue(label: "pakete", qos: .userInitiated)
    private var packets: [LoggedPacket] = []
    private var rows: [Row] = []
    private var visible: [Int] = []
    private var reader: Reader?
    private var generation = 0, filterGeneration = 0, detailGeneration = 0
    private let table = NSTableView(), outline = NSOutlineView()
    private var hex = NSTextView()
    private let search = NSSearchField()
    private var kind = NSPopUpButton(), status = NSTextField(), errorsOnly: NSButton?
    private let chart = ChartView(tr("Audio-Bitrate im Mitschnitt (kb/s)"), range: 0 ... 350)
    private let progress = NSProgressIndicator()
    private var nodes: [Node] = []
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    init() {
        super.init(tr("Pakete"), 1000, 660, resizable: true, name: "Packets")
        root.button(tr("Öffnen …"), 10, 622, 100) { [weak self] in self?.choose() }
        root.button(tr("Mitschneiden …"), 110, 622, 140) { [weak self] in self?.explainCapture() }
        kind = root.popup([tr("Alle Pakete"), "HCI Command", "HCI Event", "ACL", "SCO, ISO", "LMP", tr("Notizen")], 258, 625, 150) { [weak self] in self?.applyFilter() }
        errorsOnly = root.checkbox(tr("Nur Fehler"), 418, 629, 110) { [weak self] in self?.applyFilter() }
        search.placeholderString = tr("Protokoll, Titel oder Adresse")
        search.sendsSearchStringImmediately = false
        search.onAction { [weak self] in self?.applyFilter() }
        root.add(search, 720, 627, 268, 24, pin: .topRight)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        root.add(progress, 540, 631, 16, 16, pin: .topLeft)

        for (id, title, width) in [("number", "#", 55.0), ("time", tr("Zeit"), 90), ("kind", tr("Art"), 95), ("proto", tr("Protokoll"), 80), ("device", tr("Gerät"), 125), ("title", tr("Inhalt"), 420), ("size", "Bytes", 50)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.style = .plain
        table.rowHeight = 17
        table.intercellSpacing = NSSize(width: 4, height: 0)
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.dataSource = self
        table.delegate = self
        for (id, title, width) in [("name", tr("Feld"), 220.0), ("value", tr("Wert"), 270)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            outline.addTableColumn(column)
            if id == "name" { outline.outlineTableColumn = column }
        }
        outline.style = .plain
        outline.rowHeight = 17
        outline.intercellSpacing = NSSize(width: 4, height: 0)
        outline.dataSource = self
        outline.delegate = self

        let bytes = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 170))
        hex = bytes.textArea(0, 0, 400, 170)
        hex.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        // Zeilen nicht umbrechen, sonst passen Bytes und Zeichen nicht mehr untereinander.
        hex.isHorizontallyResizable = true
        hex.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        hex.textContainer?.widthTracksTextView = false
        hex.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        hex.enclosingScrollView?.hasHorizontalScroller = true
        let lower = splitView([scroll(outline), bytes], vertical: true)
        let split = splitView([scroll(table), lower, chart])
        root.add(split, 10, 30, 980, 588, pin: .fill)
        split.layoutSubtreeIfNeeded()
        split.setPosition(290, ofDividerAt: 0)
        split.setPosition(460, ofDividerAt: 1)
        lower.setPosition(520, ofDividerAt: 0)
        status = root.label(tr("Mitschnitt öffnen oder in das Fenster ziehen (.pklg, .btsnoop, .log)"), 12, 7, 976, size: 11, color: .secondaryLabelColor, pin: .bottom)
        let target = DropView(frame: root.bounds) { [weak self] in self?.load($0) }
        target.autoresizingMask = .fill
        root.addSubview(target, positioned: .below, relativeTo: nil)
    }

    private func scroll(_ view: NSView) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 170))
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        return scroll
    }

    override func didOpen() { if Demo.isActive { show(DemoPackets.make(), name: tr("Beispiel")) } }

    // MARK: Laden

    func choose() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.message = tr("Mitschnitt von PacketLogger (.pklg) oder im btsnoop-Format")
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.load(url) }
        }
    }

    func load(_ url: URL) {
        generation += 1
        let current = generation
        progress.startAnimation(nil)
        status.stringValue = tr("Der Mitschnitt wird gelesen …")
        queue.async { [weak self] in
            let result = Result { try PacketLog.read(Data(contentsOf: url, options: .mappedIfSafe)) }
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                switch result {
                case .success(let packets):
                    NSDocumentController.shared.noteNewRecentDocumentURL(url)
                    self.show(packets, name: url.lastPathComponent)
                case .failure(let error):
                    self.progress.stopAnimation(nil)
                    self.status.stringValue = tr("Die Datei ließ sich nicht lesen.")
                    self.inform(tr("Die Datei ließ sich nicht lesen."), error.localizedDescription)
                }
            }
        }
    }

    private func show(_ new: [LoggedPacket], name: String) {
        generation += 1
        let current = generation
        window?.title = tr("Pakete") + ", " + name
        progress.startAnimation(nil)
        let work = { [weak self] in
            let decoder = HCIDecoder()
            var rows: [Row] = []
            rows.reserveCapacity(new.count)
            for (index, packet) in new.enumerated() {
                autoreleasepool {
                    let decoded = decoder.decode(packet)
                    let address = decoded.address ?? decoded.handle.flatMap { decoder.address(forHandle: $0) }
                    let device = address?.description ?? decoded.handle.map { String(format: "Handle 0x%03X", $0) } ?? ""
                    rows.append(Row(index: index, proto: decoded.proto, title: decoded.title, device: device, isError: decoded.isError, media: decoded.mediaPayloadSize ?? 0))
                }
            }
            let line = Self.bitrate(new, rows)
            let finish = {
                guard let self, self.generation == current else { return }
                self.packets = new
                self.rows = rows
                self.reader = Reader(new)
                // Die alten Zeilennummern passen nicht mehr zu den neuen Paketen.
                self.visible = []
                self.table.reloadData()
                self.progress.stopAnimation(nil)
                self.chart.now = new.last?.time ?? Date()
                self.chart.seconds = max(1, (new.last?.time ?? Date()).timeIntervalSince(new.first?.time ?? Date()))
                self.chart.lines = line.isEmpty ? [] : [.init(name: "", color: .systemBlue, points: line)]
                self.chart.note = tr("Der Mitschnitt enthält keine Audiopakete.")
                self.applyFilter()
            }
            Demo.isActive ? finish() : DispatchQueue.main.async(execute: finish)
        }
        // Für Bildschirmfotos muss der Inhalt sofort da sein.
        Demo.isActive ? work() : queue.async(execute: work)
    }

    private static func bitrate(_ packets: [LoggedPacket], _ rows: [Row]) -> [TimeSeries.Point] {
        guard let first = packets.first?.time, let last = packets.last?.time, rows.contains(where: { $0.media > 0 }) else { return [] }
        // Höchstens 600 Abschnitte, mindestens eine Sekunde lang
        let width = max(1, last.timeIntervalSince(first) / 600)
        var sums: [Int: Int] = [:]
        for row in rows where row.media > 0 { sums[Int(packets[row.index].time.timeIntervalSince(first) / width), default: 0] += row.media }
        let count = max(0, Int(min(600, last.timeIntervalSince(first) / width)))
        return (0 ... count).map { .init(time: first.addingTimeInterval((Double($0) + 0.5) * width), value: Double((sums[$0] ?? 0) * 8) / 1000 / width) }
    }

    private func applyFilter() {
        filterGeneration += 1
        let current = filterGeneration
        let needle = search.stringValue.trimmingCharacters(in: .whitespaces)
        let choice = kind.indexOfSelectedItem, errors = errorsOnly?.isOn ?? false
        let rows = rows, packets = packets
        let selected = table.selectedRow >= 0 && table.selectedRow < visible.count ? visible[table.selectedRow] : nil
        let work = { [weak self] in
            let result = rows.filter { row in
                Self.matches(packets[row.index].kind, choice) && (!errors || row.isError)
                    && (needle.isEmpty || row.title.localizedCaseInsensitiveContains(needle) || row.proto.localizedCaseInsensitiveContains(needle) || row.device.localizedCaseInsensitiveContains(needle))
            }.map(\.index)
            let finish = {
                guard let self, self.filterGeneration == current else { return }
                self.visible = result
                self.table.reloadData()
                self.status.stringValue = tr("%d von %d Paketen. Mitschnitte können Schlüssel und PINs enthalten: vor dem Weitergeben prüfen.", result.count, rows.count)
                if let selected, let row = result.firstIndex(of: selected) {
                    self.table.selectRowIndexes([row], byExtendingSelection: false)
                } else if Demo.isActive, !result.isEmpty {
                    self.table.selectRowIndexes([min(3, result.count - 1)], byExtendingSelection: false)
                }
                self.showDetails()
            }
            Demo.isActive ? finish() : DispatchQueue.main.async(execute: finish)
        }
        Demo.isActive ? work() : DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    private static func matches(_ kind: PacketKind, _ choice: Int) -> Bool {
        switch (choice, kind) {
        case (0, _), (1, .command), (2, .event), (3, .aclSent), (3, .aclReceived), (4, .scoSent), (4, .scoReceived), (4, .isoSent), (4, .isoReceived),
             (5, .other(0x0A)), (5, .other(0x0B)), (6, .note): return true
        default: return false
        }
    }

    // MARK: Einzelheiten

    private func showDetails() {
        detailGeneration += 1
        let current = detailGeneration
        guard let reader, table.selectedRow >= 0, table.selectedRow < visible.count else {
            nodes = []
            outline.reloadData()
            hex.string = ""
            return
        }
        let index = visible[table.selectedRow]
        hex.string = Self.dump(packets[index].payload)
        let work = { [weak self] in
            let decoded = reader.packet(index)
            let finish = {
                guard let self, self.detailGeneration == current else { return }
                self.nodes = (decoded?.fields ?? []).map(Node.init)
                self.outline.reloadData()
                self.outline.expandItem(nil, expandChildren: true)
            }
            Demo.isActive ? finish() : DispatchQueue.main.async(execute: finish)
        }
        Demo.isActive ? work() : queue.async(execute: work)
    }

    static func dump(_ bytes: [UInt8]) -> String {
        stride(from: 0, to: bytes.count, by: 16).map { start in
            let part = bytes[start ..< min(start + 16, bytes.count)]
            let text = String(String.UnicodeScalarView(part.map { (32 ..< 127).contains($0) ? Unicode.Scalar($0) : "." }))
            return String(format: "%04X  ", start) + Hex.string(Array(part)).padding(toLength: 48, withPad: " ", startingAt: 0) + " " + text
        }.joined(separator: "\n")
    }

    private func explainCapture() {
        inform(tr("Pakete mitschneiden"), tr("Den laufenden Funkverkehr gibt macOS nur Apples PacketLogger. Er steckt in den „Additional Tools for Xcode“ (kostenlos mit Apple-Account). Dort aufzeichnen, als .pklg sichern und hier öffnen.\n\nFür iPhone und iPad geht das mit dem Bluetooth-Protokollprofil von Apple."))
    }

    // MARK: Tabelle und Baum

    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }
    func tableViewSelectionDidChange(_ notification: Notification) { showDetails() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, row < visible.count else { return nil }
        let item = rows[visible[row]], packet = packets[item.index]
        let text: String
        switch tableColumn.identifier.rawValue {
        case "number": text = String(item.index + 1)
        case "time": text = Self.time.string(from: packet.time)
        case "kind": text = packet.kind.title
        case "proto": text = item.proto
        case "device": text = item.device
        case "size": text = String(packet.payload.count)
        default: text = item.title
        }
        let color: NSColor
        switch packet.kind.isSent {
        case _ where item.isError: color = .systemRed
        case true where tableColumn.identifier.rawValue == "kind": color = .systemBlue
        case false where tableColumn.identifier.rawValue == "kind": color = .systemGreen
        default: color = .labelColor
        }
        return Self.cell(tableView, tableColumn.identifier, text, color)
    }

    private static func cell(_ view: NSTableView, _ id: NSUserInterfaceItemIdentifier, _ text: String, _ color: NSColor = .labelColor) -> NSView {
        let field = view.makeView(withIdentifier: id, owner: nil) as? NSTextField ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = id
            field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            field.lineBreakMode = .byTruncatingTail
            field.allowsExpansionToolTips = true
            return field
        }()
        field.stringValue = text
        field.textColor = color
        return field
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? Node)?.children.count ?? (item == nil ? nodes.count : 0) }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? Node)?.children[index] ?? nodes[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !((item as? Node)?.children.isEmpty ?? true) }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let tableColumn, let node = item as? Node else { return nil }
        return Self.cell(outlineView, tableColumn.identifier, tableColumn.identifier.rawValue == "name" ? node.field.name : node.field.value)
    }
}

/// Nimmt eine Datei an, die auf das Fenster gezogen wird.
private final class DropView: NSView {
    private let open: (URL) -> Void

    init(frame: NSRect, _ open: @escaping (URL) -> Void) {
        self.open = open
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = NSURL(from: sender.draggingPasteboard) as URL? else { return false }
        open(url)
        return true
    }
}

/// Kleiner erfundener Mitschnitt für Bildschirmfotos
enum DemoPackets {
    static func make() -> [LoggedPacket] {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var list: [LoggedPacket] = []
        func add(_ offset: Double, _ kind: PacketKind, _ bytes: [UInt8]) { list.append(.init(id: list.count, time: start.addingTimeInterval(offset), kind: kind, payload: bytes)) }
        let address: [UInt8] = [0x22, 0x11, 0x00, 0xCC, 0xBB, 0xAA]
        add(0, .command, [0x05, 0x04, 0x0D] + address + [0x18, 0xCC, 0x02, 0x00, 0x00, 0x00, 0x01])
        add(0.002, .event, [0x0F, 0x04, 0x00, 0x01, 0x05, 0x04])
        add(0.41, .event, [0x03, 0x0B, 0x00, 0x0B, 0x00] + address + [0x01, 0x00])
        add(0.42, .aclSent, [0x0B, 0x20, 0x0C, 0x00, 0x08, 0x00, 0x01, 0x00, 0x02, 0x01, 0x04, 0x00, 0x19, 0x00, 0x40, 0x00])
        add(0.45, .aclReceived, [0x0B, 0x20, 0x10, 0x00, 0x0C, 0x00, 0x01, 0x00, 0x03, 0x01, 0x08, 0x00, 0x41, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00])
        // Zweiter AVDTP-Kanal: darüber läuft der Ton
        add(0.46, .aclSent, [0x0B, 0x20, 0x0C, 0x00, 0x08, 0x00, 0x01, 0x00, 0x02, 0x02, 0x04, 0x00, 0x19, 0x00, 0x42, 0x00])
        add(0.47, .aclReceived, [0x0B, 0x20, 0x10, 0x00, 0x0C, 0x00, 0x01, 0x00, 0x03, 0x02, 0x08, 0x00, 0x43, 0x00, 0x42, 0x00, 0x00, 0x00, 0x00, 0x00])
        add(0.50, .command, [0x05, 0x14, 0x02, 0x0B, 0x00])
        add(0.51, .event, [0x0E, 0x07, 0x01, 0x05, 0x14, 0x00, 0x0B, 0x00, 0xFE])
        add(0.60, .event, [0x05, 0x04, 0x00, 0x0C, 0x00, 0x08])
        for number in 0 ..< 1400 {
            let size = 640 + Int(40 * sin(Double(number) / 60))
            let media: [UInt8] = [0x80, 0x60, UInt8(number >> 8), UInt8(number & 0xFF)] + [UInt8](repeating: 0, count: 8) + (0 ..< size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ number) }
            func word(_ value: Int) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
            add(1 + Double(number) * 0.0213, .aclSent, [0x0B, 0x20] + word(media.count + 4) + word(media.count) + [0x43, 0x00] + media)
        }
        return list
    }
}
