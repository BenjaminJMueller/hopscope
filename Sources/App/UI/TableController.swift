import AppKit

/// Tabelle mit reinen Textzeilen. Die Auswahl hängt am Schlüssel der Zeile und
/// bleibt deshalb erhalten, wenn sich Werte ändern.
final class TableController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    struct Column { let id: String; let title: String; let width: CGFloat }
    struct Row: Equatable {
        var key: String
        var cells: [String]
        var color: NSColor?
        init(_ key: String, _ cells: [String], color: NSColor? = nil) {
            self.key = key; self.cells = cells; self.color = color
        }
    }

    let table = NSTableView()
    let scroll = NSScrollView()
    private let columns: [Column]
    private(set) var rows: [Row] = []
    private var sortColumn: Int?
    private var ascending = true
    private var isReloading = false
    var onSelect: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    init(_ columns: [Column], sortable: Bool = false, multiple: Bool = false) {
        self.columns = columns
        super.init()
        for column in columns {
            let c = NSTableColumn(identifier: .init(column.id))
            c.title = column.title
            c.width = column.width
            c.minWidth = 16
            if sortable { c.sortDescriptorPrototype = NSSortDescriptor(key: column.id, ascending: true) }
            table.addTableColumn(c)
        }
        table.style = .plain
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 17
        // Ohne eigene Angabe hält macOS 17 Punkte Abstand, dann passen die Spalten nicht ins Fenster.
        table.intercellSpacing = NSSize(width: 3, height: 0)
        table.allowsMultipleSelection = multiple
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
    }

    var selectedKey: String? { selectedKeys.first }
    var selectedKeys: [String] { table.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0].key : nil } }

    func set(_ new: [Row]) {
        let sorted = sort(new)
        guard sorted != rows else { return }
        let selection = Set(selectedKeys)
        isReloading = true
        rows = sorted
        table.reloadData()
        table.selectRowIndexes(IndexSet(rows.indices.filter { selection.contains(rows[$0].key) }), byExtendingSelection: false)
        isReloading = false
        if Set(selectedKeys) != selection { onSelect?() }
    }

    func select(_ key: String) {
        guard let index = rows.firstIndex(where: { $0.key == key }) else { return }
        table.selectRowIndexes([index], byExtendingSelection: false)
    }

    private func sort(_ rows: [Row]) -> [Row] {
        guard let column = sortColumn else { return rows }
        return rows.sorted { a, b in
            let left = column < a.cells.count ? a.cells[column] : ""
            let right = column < b.cells.count ? b.cells[column] : ""
            if left == right { return a.key < b.key }
            let order: ComparisonResult
            if let x = Double(left), let y = Double(right) {
                order = x < y ? .orderedAscending : .orderedDescending
            } else {
                order = left.localizedStandardCompare(right)
            }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    @objc private func doubleClicked() { if table.clickedRow >= 0 { onDoubleClick?() } }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, rows.indices.contains(row),
              let index = columns.firstIndex(where: { $0.id == tableColumn.identifier.rawValue }) else { return nil }
        let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTableCellView ?? makeCell(tableColumn.identifier)
        let item = rows[row]
        cell.textField?.stringValue = index < item.cells.count ? item.cells[index] : ""
        cell.textField?.textColor = item.color ?? .labelColor
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let text = NSTextField(labelWithString: "")
        text.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        text.lineBreakMode = .byTruncatingTail
        text.allowsExpansionToolTips = true
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { if !isReloading { onSelect?() } }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let first = tableView.sortDescriptors.first else { return }
        sortColumn = columns.firstIndex { $0.id == first.key }
        ascending = first.ascending
        set(rows)
    }
}
