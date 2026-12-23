import AppKit

/// Führt eine Closure als Target/Action aus. Das Control hält das Ziel am Leben.
final class ActionTarget: NSObject {
    private let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire(_ sender: Any?) { run() }
}

private var actionKey: UInt8 = 0

extension NSControl {
    func onAction(_ run: @escaping () -> Void) {
        let target = ActionTarget(run)
        objc_setAssociatedObject(self, &actionKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        self.target = target
        action = #selector(ActionTarget.fire(_:))
    }
}

extension NSView.AutoresizingMask {
    static let topLeft: NSView.AutoresizingMask = [.maxXMargin, .minYMargin]
    static let topRight: NSView.AutoresizingMask = [.minXMargin, .minYMargin]
    static let bottomLeft: NSView.AutoresizingMask = [.maxXMargin, .maxYMargin]
    static let bottomRight: NSView.AutoresizingMask = [.minXMargin, .maxYMargin]
    static let fill: NSView.AutoresizingMask = [.width, .height]
    static let top: NSView.AutoresizingMask = [.width, .minYMargin]
    static let bottom: NSView.AutoresizingMask = [.width, .maxYMargin]
}

/// Bausteine mit festen Rahmen, Ursprung unten links.
extension NSView {
    @discardableResult
    func add<T: NSView>(_ view: T, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                        pin: NSView.AutoresizingMask = .topLeft) -> T {
        view.frame = NSRect(x: x, y: y, width: width, height: height)
        view.autoresizingMask = pin
        addSubview(view)
        return view
    }

    @discardableResult
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = 17,
               size: CGFloat = NSFont.systemFontSize, bold: Bool = false, align: NSTextAlignment = .left,
               color: NSColor = .labelColor, wraps: Bool = false,
               pin: NSView.AutoresizingMask = .topLeft) -> NSTextField {
        let field = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        field.alignment = align
        field.textColor = color
        if !wraps {
            field.lineBreakMode = .byTruncatingTail
            field.allowsExpansionToolTips = true
        }
        return add(field, x, y, width, height, pin: pin)
    }

    /// Wert, der sich ändert: gleich breite Ziffern, auswählbar.
    @discardableResult
    func value(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = 17,
               size: CGFloat = NSFont.systemFontSize, align: NSTextAlignment = .left,
               pin: NSView.AutoresizingMask = .topLeft) -> NSTextField {
        let field = label(text, x, y, width, height, size: size, align: align, pin: pin)
        field.font = .monospacedDigitSystemFont(ofSize: size, weight: .regular)
        field.isSelectable = true
        return field
    }

    @discardableResult
    func button(_ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat = 32,
                pin: NSView.AutoresizingMask = .topLeft, _ run: @escaping () -> Void) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        if height < 28 {
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        }
        button.onAction(run)
        return add(button, x, y, width, height, pin: pin)
    }

    @discardableResult
    func checkbox(_ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, on: Bool = false, small: Bool = false,
                  pin: NSView.AutoresizingMask = .topLeft, _ run: @escaping () -> Void = {}) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        button.state = on ? .on : .off
        if small {
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        }
        button.onAction(run)
        return add(button, x, y, width, 18, pin: pin)
    }

    @discardableResult
    func popup(_ items: [String], _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
               pin: NSView.AutoresizingMask = .topLeft, _ run: @escaping () -> Void = {}) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        // addItems entfernt Doppelte, Menüeinträge dürfen aber gleich heißen (z. B. „Reserved“)
        for item in items { popup.menu?.addItem(NSMenuItem(title: item, action: nil, keyEquivalent: "")) }
        popup.onAction(run)
        return add(popup, x, y, width, 26, pin: pin)
    }

    @discardableResult
    func field(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, placeholder: String = "",
               pin: NSView.AutoresizingMask = .topLeft, _ run: @escaping () -> Void = {}) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        field.usesSingleLineMode = true
        field.cell?.sendsActionOnEndEditing = true
        field.onAction(run)
        return add(field, x, y, width, 22, pin: pin)
    }

    @discardableResult
    func slider(_ minimum: Double, _ maximum: Double, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                _ run: @escaping () -> Void) -> NSSlider {
        let slider = NSSlider(value: minimum, minValue: minimum, maxValue: maximum, target: nil, action: nil)
        slider.onAction(run)
        return add(slider, x, y, width, 24)
    }

    /// Gruppe mit Titel. Gibt die Fläche zurück, in die die Elemente gehören.
    @discardableResult
    func box(_ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
             pin: NSView.AutoresizingMask = .topLeft) -> NSView {
        let box = NSBox()
        box.title = title
        box.titlePosition = title.isEmpty ? .noTitle : .atTop
        box.contentViewMargins = .zero
        add(box, x, y, width, height, pin: pin)
        let content = NSView(frame: box.contentView?.bounds ?? .zero)
        box.contentView = content
        return content
    }

    @discardableResult
    func line(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, pin: NSView.AutoresizingMask = .topLeft) -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return add(box, x, y, width, 5, pin: pin)
    }

    /// Mehrzeiliger, nicht bearbeitbarer Text mit Rollbalken.
    func textArea(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, monospaced: Bool = true,
                  pin: NSView.AutoresizingMask = .fill) -> NSTextView {
        let scroll = NSTextView.scrollableTextView()
        add(scroll, x, y, width, height, pin: pin)
        scroll.borderType = .bezelBorder
        guard let text = scroll.documentView as? NSTextView else { return NSTextView() }
        text.isEditable = false
        text.isRichText = false
        text.usesFindBar = true
        text.font = monospaced ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: 11)
        text.textContainerInset = NSSize(width: 4, height: 4)
        return text
    }
}

extension NSButton {
    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }

    /// Element, dessen Funktion es auf heutigem macOS nicht mehr gibt.
    func disable(_ reason: String) {
        isEnabled = false
        toolTip = reason
    }
}

/// Senkrecht gestapelte Diagramme mit beweglichen Trennlinien.
func splitView(_ views: [NSView], vertical: Bool = false) -> NSSplitView {
    let split = NSSplitView()
    split.isVertical = vertical
    split.dividerStyle = .paneSplitter
    for view in views { split.addArrangedSubview(view) }
    return split
}

extension NSSplitView {
    /// Teilt den Platz gleichmäßig auf. Muss nach dem Setzen des Rahmens laufen.
    func distribute() {
        layoutSubtreeIfNeeded()
        let count = arrangedSubviews.count
        guard count > 1 else { return }
        let length = isVertical ? bounds.width : bounds.height
        let pane = (length - dividerThickness * CGFloat(count - 1)) / CGFloat(count)
        for index in 0 ..< count - 1 {
            setPosition(pane * CGFloat(index + 1) + dividerThickness * CGFloat(index), ofDividerAt: index)
        }
        for case let nested as NSSplitView in arrangedSubviews { nested.distribute() }
    }
}
