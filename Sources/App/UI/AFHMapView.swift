import AppKit
import BluetoothKit

/// Zeigt die 79 Kanäle: grün benutzt, rot gemieden.
/// `grid`: Kacheln wie in der Gesamtansicht, sonst ein Balken je Kanal.
final class AFHMapView: NSView {
    var map: AFHMap? { didSet { if map != oldValue { needsDisplay = true } } }
    var title = "" { didSet { needsDisplay = true } }
    var showsChannels = false { didSet { needsDisplay = true } }
    var showsTitle = true { didSet { needsDisplay = true } }
    var note = "" { didSet { needsDisplay = true } }
    private let grid: Bool

    init(grid: Bool) {
        self.grid = grid
        super.init(frame: NSRect(x: 0, y: 0, width: 150, height: 120))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(tr("AFH-Kanalkarte"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .regular),
                                                    .foregroundColor: NSColor.labelColor]
        for channel in 0 ..< AFHMap.channelCount {
            let cell: NSRect
            if grid {
                let size = NSSize(width: bounds.width / 9, height: bounds.height / 9)
                cell = NSRect(x: CGFloat(channel % 9) * size.width, y: bounds.maxY - CGFloat(channel / 9 + 1) * size.height,
                              width: size.width, height: size.height).insetBy(dx: 1, dy: 1)
            } else {
                let width = bounds.width / CGFloat(AFHMap.channelCount)
                let bottom: CGFloat = showsChannels ? 12 : 0
                cell = NSRect(x: CGFloat(channel) * width, y: bottom, width: max(0.5, width - 0.5), height: bounds.height - bottom)
            }
            color(channel).setFill()
            cell.fill()
            if grid, showsChannels || map == nil {
                let text = String(channel)
                let size = text.size(withAttributes: small)
                text.draw(at: NSPoint(x: cell.midX - size.width / 2, y: cell.midY - size.height / 2), withAttributes: small)
            } else if !grid, showsChannels, channel % 13 == 0 {
                String(channel).draw(at: NSPoint(x: cell.minX, y: 0), withAttributes: small)
            }
        }
        let text = map == nil ? note : (showsTitle ? title : "")
        guard !text.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 10), .foregroundColor: NSColor.labelColor,
                                                         .backgroundColor: NSColor.textBackgroundColor.withAlphaComponent(0.8)]
        text.draw(with: NSRect(x: 4, y: 0, width: bounds.width - 8, height: bounds.height - 4),
                  options: [.usesLineFragmentOrigin], attributes: attributes)
    }

    private func color(_ channel: Int) -> NSColor {
        guard let map else { return .quaternaryLabelColor }
        return map.isUsed(channel) ? .systemGreen : .systemRed
    }
}
