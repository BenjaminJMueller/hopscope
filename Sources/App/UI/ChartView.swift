import AppKit
import BluetoothKit

/// Verlaufsdiagramm mit einer Linie je Gerät.
final class ChartView: NSView {
    struct Line { let name: String; let color: NSColor; let points: [TimeSeries.Point] }

    static let palette: [NSColor] = [.systemBlue, .systemRed, .systemGreen, .systemOrange, .systemPurple, .systemTeal, .systemPink, .systemBrown]
    static func color(_ index: Int) -> NSColor { palette[index % palette.count] }

    let title: String
    /// Mindestbereich der Achse. Werte außerhalb erweitern ihn.
    var range: ClosedRange<Double>
    var seconds: TimeInterval = 120
    var note = "" { didSet { if note != oldValue { needsDisplay = true } } }
    var lines: [Line] = [] { didSet { needsDisplay = true } }
    var now = Date()

    init(_ title: String, range: ClosedRange<Double>) {
        self.title = title
        self.range = range
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(title)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// „Schöne“ Schrittweite (1, 2 oder 5 mal Zehnerpotenz) für höchstens `count` Gitterlinien.
    static func step(_ span: Double, count: Int) -> Double {
        guard span > 0, count > 0 else { return 1 }
        let raw = span / Double(count)
        let power = pow(10, floor(log10(raw)))
        for factor in [1.0, 2, 5] where factor * power >= raw { return factor * power }
        return 10 * power
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()

        let small: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular),
                                                    .foregroundColor: NSColor.secondaryLabelColor]
        let heading: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.labelColor]
        let headingSize = title.size(withAttributes: heading)
        title.draw(at: NSPoint(x: bounds.midX - headingSize.width / 2, y: bounds.maxY - headingSize.height - 3), withAttributes: heading)

        // Lange Gerätenamen brechen in weitere Zeilen um. Die Fläche wird dafür niedriger.
        let named = lines.filter { line in !line.name.isEmpty && line.points.contains { $0.value != nil } }
        let widths = named.map { ceil($0.name.size(withAttributes: small).width) }
        let legend = LegendLayout.place(widths.map(Double.init), in: Double(bounds.width - 58))
        let extra = CGFloat(max(0, (legend.last?.row ?? 0))) * 12
        let plot = NSRect(x: 42, y: 18, width: bounds.width - 52, height: bounds.height - 38 - extra)
        guard plot.width > 20, plot.height > 20 else { return }

        let start = now.addingTimeInterval(-seconds)
        let values = lines.flatMap { $0.points.filter { $0.time >= start }.compactMap(\.value) }
        var low = min(range.lowerBound, values.min() ?? range.lowerBound)
        var high = max(range.upperBound, values.max() ?? range.upperBound)
        let step = Self.step(high - low, count: max(2, Int(plot.height / 22)))
        low = floor(low / step) * step
        high = ceil(high / step) * step
        func y(_ value: Double) -> CGFloat { plot.minY + plot.height * CGFloat((value - low) / (high - low)) }
        func x(_ time: Date) -> CGFloat { plot.minX + plot.width * CGFloat(time.timeIntervalSince(start) / seconds) }

        let grid = NSBezierPath()
        grid.lineWidth = 0.5
        for index in 0 ... Int(((high - low) / step).rounded()) {
            let value = low + Double(index) * step
            grid.move(to: NSPoint(x: plot.minX, y: y(value)))
            grid.line(to: NSPoint(x: plot.maxX, y: y(value)))
            let text = step < 1 ? String(format: "%.1f", value) : String(format: "%.0f", value)
            let size = text.size(withAttributes: small)
            text.draw(at: NSPoint(x: plot.minX - size.width - 4, y: max(plot.minY - 2, y(value) - size.height / 2)), withAttributes: small)
        }
        let columns = 6
        for index in 0 ... columns {
            let position = plot.minX + plot.width * CGFloat(index) / CGFloat(columns)
            grid.move(to: NSPoint(x: position, y: plot.minY))
            grid.line(to: NSPoint(x: position, y: plot.maxY))
            let offset = seconds * Double(index - columns) / Double(columns)
            let text = index == columns ? "0 s" : String(format: seconds < 12 ? "%.1f s" : "%.0f s", offset)
            let size = text.size(withAttributes: small)
            let left = min(position - size.width / 2, bounds.maxX - size.width - 3) + (index == 0 ? 8 : 0)
            text.draw(at: NSPoint(x: left, y: plot.minY - size.height - 2), withAttributes: small)
        }
        NSColor.gridColor.setStroke()
        grid.stroke()

        NSGraphicsContext.saveGraphicsState()
        plot.insetBy(dx: 0, dy: -1).clip()
        for line in lines { draw(line, x: x, y: y) }
        NSGraphicsContext.restoreGraphicsState()

        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        for (line, place) in zip(named, legend) {
            let left = plot.minX + 6 + CGFloat(place.x), top = plot.maxY + extra - CGFloat(place.row) * 12
            line.color.setFill()
            NSRect(x: left, y: top - 9, width: 8, height: 3).fill()
            line.name.draw(in: NSRect(x: left + 11, y: top - 13, width: CGFloat(place.width) + 1, height: 12),
                           withAttributes: small.merging([.paragraphStyle: truncating]) { $1 })
        }
        if values.isEmpty, !note.isEmpty {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let text = NSAttributedString(string: note, attributes: [.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: style,
                                                                     .foregroundColor: NSColor.secondaryLabelColor])
            let area = plot.insetBy(dx: 8, dy: 0)
            let height = min(area.height, text.boundingRect(with: area.size, options: .usesLineFragmentOrigin).height)
            text.draw(with: NSRect(x: area.minX, y: area.midY - height / 2, width: area.width, height: height), options: .usesLineFragmentOrigin)
        }
    }

    private func draw(_ line: Line, x: (Date) -> CGFloat, y: (Double) -> CGFloat) {
        let path = NSBezierPath()
        path.lineWidth = 1.5
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        var isDrawing = false
        for point in line.points {
            guard let value = point.value else { isDrawing = false; continue }
            let position = NSPoint(x: x(point.time), y: y(value))
            // Ein einzelner Messwert zwischen Lücken bleibt durch die runden Enden als Punkt sichtbar.
            if isDrawing { path.line(to: position) } else { path.move(to: position); path.line(to: position) }
            isDrawing = true
        }
        line.color.setStroke()
        path.stroke()
    }
}
