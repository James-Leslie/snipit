import AppKit

/// A capsule button for the editor toolbar: an optional symbol, an optional title, and a
/// quiet hint showing its keyboard shortcut.
final class ToolbarButton: NSView {
    enum Style {
        /// Clear until hovered; tinted in the annotation colour while `isOn`.
        case plain
        /// Filled with the label colour, for the one main action.
        case prominent
    }

    static let height: CGFloat = 32

    var isOn = false { didSet { refresh() } }
    var isEnabled = true { didSet { refresh() } }

    /// What the button does, shown in a label when the pointer rests on it.
    let label: String
    /// Called as the pointer enters (true) and leaves or clicks (false).
    var onHover: ((Bool) -> Void)?

    private let style: Style
    private let action: () -> Void
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private var isHovered = false {
        didSet {
            refresh()
            if isHovered != oldValue { onHover?(isHovered) }
        }
    }
    private var isPressed = false { didSet { refresh() } }

    init(symbol: String? = nil, title: String? = nil, hint: String? = nil, style: Style = .plain,
         label: String, action: @escaping () -> Void) {
        self.style = style
        self.action = action
        self.label = label
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.cornerCurve = .continuous
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            stack.addArrangedSubview(iconView)
        }
        if let title {
            titleLabel.stringValue = title
            titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
            stack.addArrangedSubview(titleLabel)
        }
        if let hint {
            hintLabel.stringValue = hint
            hintLabel.font = .systemFont(ofSize: 11, weight: .medium)
            stack.addArrangedSubview(hintLabel)
        }

        addSubview(stack)
        let inset: CGFloat = (title == nil && hint == nil) ? 9 : 12
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.height),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Swaps the symbol for a moment, e.g. a tick after saving.
    func flash(symbol: String, for duration: TimeInterval = 1.4) {
        let original = iconView.image
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            self?.iconView.image = original
        }
    }

    // MARK: Appearance

    override var wantsUpdateLayer: Bool { true }

    private func refresh() {
        needsDisplay = true
    }

    override func updateLayer() {
        let content: NSColor
        let background: NSColor
        switch style {
        case .plain:
            if isOn {
                content = Annotation.color
                background = Annotation.color.withAlphaComponent(isPressed ? 0.26 : 0.16)
            } else {
                content = .labelColor
                background = .labelColor.withAlphaComponent(isPressed ? 0.16 : (isHovered ? 0.08 : 0))
            }
        case .prominent:
            content = .windowBackgroundColor
            background = .labelColor.withAlphaComponent(isPressed ? 0.7 : (isHovered ? 0.85 : 1))
        }

        layer?.backgroundColor = (isEnabled ? background : .clear).cgColor
        iconView.contentTintColor = content
        titleLabel.textColor = content
        hintLabel.textColor = content.withAlphaComponent(0.5)
        alphaValue = isEnabled ? 1 : 0.3
    }

    // MARK: Mouse

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        onHover?(false)
        guard isEnabled else { return }
        isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        isPressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled, isPressed else { return }
        isPressed = false
        action()
    }
}
