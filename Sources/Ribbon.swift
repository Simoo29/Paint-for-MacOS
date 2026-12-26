import AppKit

/// Tutte le misure dell'interfaccia stanno qui.
enum Metrics {
    static let button: CGFloat = 32      // pulsante piccolo
    static let big: CGFloat = 64         // larghezza pulsante grande
    static let gap: CGFloat = 4
    static let content: CGFloat = button * 2 + gap
    static let swatch: CGFloat = 22
    static let padding: CGFloat = 8
    static let radius: CGFloat = 5
}

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func symbol(_ name: String, size: CGFloat = 16, color: NSColor = rgb(0x2B3A4A)) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "square", accessibilityDescription: nil)!
    return base.withSymbolConfiguration(config) ?? base
}

/// Il pulsante del nastro: evidenziato al passaggio del mouse e quando è scelto.
final class RibbonButton: NSView {
    var image: NSImage { didSet { needsDisplay = true } }
    var selected = false { didSet { needsDisplay = true } }
    var onClick: () -> Void = {}
    private let title: String?
    private var hover = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    /// Senza titolo è un pulsante piccolo, con il titolo è alto quanto il gruppo.
    init(image: NSImage, title: String? = nil, tip: String) {
        self.image = image
        self.title = title
        super.init(frame: .zero)
        toolTip = tip
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(tip)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: title == nil ? Metrics.button : Metrics.big).isActive = true
        heightAnchor.constraint(equalToConstant: title == nil ? Metrics.button : Metrics.content).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("non usato") }

    override func draw(_ dirtyRect: NSRect) {
        if selected || hover || pressed {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                    xRadius: Metrics.radius, yRadius: Metrics.radius)
            rgb(pressed ? 0xB8D8F5 : selected ? 0xCCE4FA : 0xE5F1FC).setFill()
            path.fill()
            rgb(selected ? 0x4A90D9 : 0xA8CCEE).setStroke()
            path.stroke()
        }
        let size = image.size
        let centerY = title == nil ? bounds.midY : bounds.maxY - 22
        image.draw(in: NSRect(x: (bounds.midX - size.width / 2).rounded(),
                              y: (centerY - size.height / 2).rounded(),
                              width: size.width, height: size.height))
        guard let title = title else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        // Le parole lunghe di alcune lingue usano un carattere più piccolo.
        var size10: CGFloat = 10.5
        let words = title.split(separator: " ").map(String.init)
        while size10 > 7, words.contains(where: {
            ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size10)]).width > bounds.width - 6
        }) { size10 -= 0.5 }
        (title as NSString).draw(in: NSRect(x: 2, y: 4, width: bounds.width - 4, height: 26),
            withAttributes: [.font: NSFont.systemFont(ofSize: size10), .paragraphStyle: style,
                             .foregroundColor: rgb(0x2B3A4A)])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        pressed = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }
    override func accessibilityPerformPress() -> Bool { onClick(); return true }
}

/// Uno sfondo a tinta unita.
final class Panel: NSView {
    private let color: NSColor
    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("non usato") }
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
    }
}

/// Quadrato colorato per i pulsanti Colore 1 e Colore 2.
func colorIcon(_ color: NSColor) -> NSImage {
    NSImage(size: NSSize(width: 28, height: 28), flipped: false) { rect in
        rgb(0x8A99A8).setFill()
        rect.fill()
        NSColor.white.setFill()
        rect.insetBy(dx: 1, dy: 1).fill()
        color.setFill()
        rect.insetBy(dx: 3, dy: 3).fill()
        return true
    }
}

/// Anteprima dello spessore nel menu Dimensioni.
func sizeIcon(_ size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: 34, height: 18), flipped: false) { rect in
        NSColor.black.setFill()
        let height = min(size, 16)
        NSRect(x: 0, y: rect.midY - height / 2, width: rect.width, height: height).fill()
        return true
    }
    image.isTemplate = true
    return image
}
