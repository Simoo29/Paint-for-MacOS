import AppKit

enum Tool: Int, CaseIterable {
    case pencil, brush, eraser, fill, picker, line, rectangle, ellipse

    var title: String {
        tr([Key.pencil, .brush, .eraser, .fill, .picker, .line, .rectangle, .ellipse][rawValue])
    }
    var symbol: String {
        ["pencil", "paintbrush.pointed", "eraser", "drop.fill", "eyedropper", "line.diagonal", "rectangle", "circle"][rawValue]
    }

    var hasSize: Bool { self != .fill && self != .picker }
}

final class CanvasView: NSView {
    var bitmap = Bitmap(width: 1152, height: 648) { didSet { resetHistory() } }
    var tool = Tool.pencil { didSet { refreshCursor() } }
    var color1 = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    var color2 = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    /// Ogni strumento ricorda la sua dimensione.
    private var widths: [Tool: CGFloat] = [.pencil: 1, .brush: 8, .eraser: 16, .line: 3, .rectangle: 3, .ellipse: 3]
    var lineWidth: CGFloat {
        get { widths[tool] ?? 1 }
        set { widths[tool] = newValue; refreshCursor() }
    }
    var zoom: CGFloat = 1 { didSet { updateSize(); refreshCursor() } }
    var isDirty = false

    var onPick: ((NSColor, Bool) -> Void)?
    var onMove: ((CGPoint?) -> Void)?

    private var undoStack: [Data] = []
    private var redoStack: [Data] = []
    private var before: Data?
    private var start = CGPoint.zero
    private var last = CGPoint.zero
    private var secondary = false

    override var isFlipped: Bool { true }

    func updateSize() {
        setFrameSize(NSSize(width: CGFloat(bitmap.width) * zoom, height: CGFloat(bitmap.height) * zoom))
        superview?.setFrameSize(NSSize(width: frame.width + 16, height: frame.height + 16))
        needsDisplay = true
    }

    private func resetHistory() {
        undoStack = []
        redoStack = []
        before = nil
        isDirty = false
        updateSize()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = bitmap.context.makeImage() else { return }
        NSGraphicsContext.current?.imageInterpolation = NSImageInterpolation.none
        NSImage(cgImage: image, size: bounds.size).draw(
            in: bounds, from: .zero, operation: .copy, fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.none.rawValue])
    }

    // MARK: Annulla e ripeti

    /// Al massimo 50 passi, meno per le immagini molto grandi (circa 300 MB).
    private var historyLimit: Int { max(5, min(50, 300_000_000 / bitmap.byteCount)) }

    func undo() {
        guard before == nil, let previous = undoStack.popLast() else { return }
        redoStack.append(bitmap.snapshot())
        bitmap.restore(previous)
        isDirty = true
        needsDisplay = true
    }

    func redo() {
        guard before == nil, let next = redoStack.popLast() else { return }
        undoStack.append(bitmap.snapshot())
        bitmap.restore(next)
        isDirty = true
        needsDisplay = true
    }

    // MARK: Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: floor(p.x / zoom), y: floor(p.y / zoom))
    }

    override func mouseDown(with event: NSEvent) { begin(event, secondary: event.modifierFlags.contains(.control)) }
    override func rightMouseDown(with event: NSEvent) { begin(event, secondary: true) }
    override func mouseDragged(with event: NSEvent) { drag(event) }
    override func rightMouseDragged(with event: NSEvent) { drag(event) }
    override func mouseUp(with event: NSEvent) { end() }
    override func rightMouseUp(with event: NSEvent) { end() }

    private func begin(_ event: NSEvent, secondary: Bool) {
        if before != nil { return }
        self.secondary = secondary
        start = point(event)
        last = start
        let x = Int(start.x), y = Int(start.y)

        if tool == .picker {
            if bitmap.contains(x: x, y: y) { onPick?(bitmap.color(x: x, y: y), secondary) }
            return
        }

        before = bitmap.snapshot()
        if tool == .fill {
            bitmap.floodFill(x: x, y: y, with: secondary ? color2 : color1)
        } else if tool == .pencil || tool == .brush || tool == .eraser {
            stroke(from: start, to: start)
        }
        needsDisplay = true
    }

    private func drag(_ event: NSEvent) {
        autoscroll(with: event)
        var p = point(event)
        onMove?(p)
        guard let snapshot = before else { return }

        switch tool {
        case .pencil, .brush, .eraser:
            stroke(from: last, to: p)
        case .line, .rectangle, .ellipse:
            bitmap.restore(snapshot)
            // Con Maiusc: quadrati, cerchi e linee a 45 gradi.
            if event.modifierFlags.contains(.shift) { p = constrain(p) }
            shape(to: p)
        case .fill, .picker:
            break
        }
        last = p
        needsDisplay = true
    }

    private func end() {
        guard let snapshot = before else { return }
        before = nil
        if snapshot != bitmap.snapshot() {
            undoStack.append(snapshot)
            if undoStack.count > historyLimit { undoStack.removeFirst(undoStack.count - historyLimit) }
            redoStack = []
            isDirty = true
        }
    }

    // MARK: Disegno

    private func constrain(_ p: CGPoint) -> CGPoint {
        let dx = p.x - start.x, dy = p.y - start.y
        if tool == .line {
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let length = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (cos(angle) * 1.4142).clamped * length,
                           y: start.y + (sin(angle) * 1.4142).clamped * length)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }

    /// Allinea il punto alla griglia dei pixel, per linee nitide.
    private func aligned(_ p: CGPoint, width: CGFloat) -> CGPoint {
        let offset: CGFloat = Int(width) % 2 == 1 ? 0.5 : 0
        return CGPoint(x: p.x + offset, y: p.y + offset)
    }

    private func stroke(from a: CGPoint, to b: CGPoint) {
        let erasing = tool == .eraser
        let width = lineWidth
        let color = erasing ? color2 : (secondary ? color2 : color1)
        let c = bitmap.context
        let p = aligned(a, width: width), q = aligned(b, width: width)
        c.setShouldAntialias(tool == .brush)
        defer { c.setShouldAntialias(false) }

        if p == q {
            let dot = CGRect(x: p.x - width / 2, y: p.y - width / 2, width: width, height: width)
            c.setFillColor(color.cgColor)
            if erasing || width <= 1 { c.fill(dot) } else { c.fillEllipse(in: dot) }
            return
        }
        c.setStrokeColor(color.cgColor)
        c.setLineWidth(width)
        c.setLineCap(erasing ? .square : .round)
        c.strokeLineSegments(between: [p, q])
    }

    private func shape(to end: CGPoint) {
        let c = bitmap.context
        let p = aligned(start, width: lineWidth), q = aligned(end, width: lineWidth)
        c.setStrokeColor((secondary ? color2 : color1).cgColor)
        c.setLineWidth(lineWidth)
        c.setLineCap(.round)
        c.setLineJoin(.miter)
        let rect = CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(q.x - p.x), height: abs(q.y - p.y))
        switch tool {
        case .line: c.strokeLineSegments(between: [p, q])
        case .rectangle: c.stroke(rect)
        case .ellipse: c.strokeEllipse(in: rect)
        default: break
        }
    }

    // MARK: Coordinate nella barra di stato

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self))
    }

    override func mouseMoved(with event: NSEvent) { onMove?(point(event)) }
    override func mouseExited(with event: NSEvent) { onMove?(nil) }

    override func resetCursorRects() { addCursorRect(visibleRect, cursor: cursor) }

    private func refreshCursor() { window?.invalidateCursorRects(for: self) }

    /// Per pennello, matita e gomma il puntatore mostra la dimensione reale.
    private var cursor: NSCursor {
        let side = min(lineWidth * zoom, 256)
        guard tool == .pencil || tool == .brush || tool == .eraser, side >= 6 else { return .crosshair }
        let square = tool == .eraser
        let image = NSImage(size: NSSize(width: side + 4, height: side + 4), flipped: false) { rect in
            for (inset, color) in [(CGFloat(1.5), NSColor.white), (CGFloat(2.5), NSColor.black)] {
                let r = rect.insetBy(dx: inset, dy: inset)
                color.setStroke()
                (square ? NSBezierPath(rect: r) : NSBezierPath(ovalIn: r)).stroke()
            }
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: (side + 4) / 2, y: (side + 4) / 2))
    }
}

private extension CGFloat {
    var clamped: CGFloat { Swift.max(-1, Swift.min(1, self)) }
}

/// Lo sfondo grigio-azzurro attorno al foglio.
final class DeskView: NSView {
    override var isFlipped: Bool { true }
}
