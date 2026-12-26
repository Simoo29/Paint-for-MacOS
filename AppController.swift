import AppKit
import UniformTypeIdentifiers

/// Un quadratino colorato cliccabile.
final class Swatch: NSButton {
    var color = NSColor.black { didSet { needsDisplay = true } }
    var selected = false { didSet { needsDisplay = true } }

    convenience init(color: NSColor, size: CGFloat, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        self.color = color
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
    }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.insetBy(dx: 2, dy: 2).fill()
        (selected ? NSColor.controlAccentColor : NSColor.gray).setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        border.lineWidth = selected ? 2 : 1
        border.stroke()
    }
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private let canvas = CanvasView(frame: .zero)
    private var toolButtons: [Tool: RibbonButton] = [:]
    private var well1: RibbonButton!
    private var well2: RibbonButton!
    private var editingSecond = false
    private let sizePopup = NSPopUpButton()
    private let status = NSTextField(labelWithString: "")
    private var cursorText = ""
    private var fileURL: URL?
    private let scroll = NSScrollView()
    private let zoomPopup = NSPopUpButton()

    private let sizes: [CGFloat] = [1, 2, 3, 5, 8, 12, 16, 24, 32, 48, 64, 96]
    private let zooms: [CGFloat] = [0.25, 0.5, 1, 2, 4, 8]

    // MARK: Avvio e chiusura

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        confirmDiscard() ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.terminate(nil)
        return false
    }

    // MARK: Interfaccia

    private func buildMenu() {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem()
            let sub = NSMenu(title: title)
            items.forEach(sub.addItem)
            item.submenu = sub
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String, own: Bool = true) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            if own { i.target = self }
            return i
        }
        menu("Paint", [item(tr(.quit), #selector(NSApplication.terminate(_:)), "q", own: false)])
        menu(tr(.file), [item(tr(.`new`), #selector(newImage), "n"),
                      item(tr(.open), #selector(openImage), "o"),
                      item(tr(.save), #selector(saveImage), "s"),
                      item(tr(.saveAs), #selector(saveImageAs), "S")])
        menu(tr(.edit), [item(tr(.undo), #selector(undoAction), "z"),
                          item(tr(.redo), #selector(redoAction), "Z")])
        NSApp.mainMenu = main
    }

    private func stack(_ views: [NSView], vertical: Bool = false, spacing: CGFloat = Metrics.gap) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = vertical ? .vertical : .horizontal
        s.alignment = vertical ? .centerX : .centerY
        s.spacing = spacing
        return s
    }

    /// Un gruppo del nastro: contenuto ad altezza fissa e nome sotto.
    private func group(_ name: String, _ content: NSView) -> NSView {
        let box = NSView()
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 10.5)
        label.textColor = rgb(0x6B7A8A)
        for v in [box, content, label] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        box.addSubview(content)
        box.addSubview(label)
        NSLayoutConstraint.activate([
            box.heightAnchor.constraint(equalToConstant: Metrics.content + 18),
            content.centerYAnchor.constraint(equalTo: box.topAnchor, constant: Metrics.content / 2),
            content.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            label.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            box.widthAnchor.constraint(greaterThanOrEqualTo: content.widthAnchor),
            box.widthAnchor.constraint(greaterThanOrEqualTo: label.widthAnchor)
        ])
        let fit = box.widthAnchor.constraint(equalToConstant: 0)
        fit.priority = .defaultLow
        fit.isActive = true
        return box
    }

    private func separator() -> NSView {
        let line = Panel(color: rgb(0xD5DCE4))
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: Metrics.content + 18).isActive = true
        return line
    }

    private func button(_ name: String, _ tip: String, _ action: @escaping () -> Void) -> RibbonButton {
        let b = RibbonButton(image: symbol(name), tip: tip)
        b.onClick = action
        return b
    }

    private func toolButton(_ tool: Tool) -> RibbonButton {
        let b = button(tool.symbol, tool.title) { [unowned self] in chooseTool(tool) }
        toolButtons[tool] = b
        return b
    }

    private func buildRibbon() -> NSView {
        let history = stack([
            button("arrow.uturn.backward", tr(.undo) + " (⌘Z)") { [unowned self] in canvas.undo() },
            button("arrow.uturn.forward", tr(.redo) + " (⇧⌘Z)") { [unowned self] in canvas.redo() }
        ], vertical: true)

        let tools = stack([
            stack([toolButton(.pencil), toolButton(.brush), toolButton(.eraser)]),
            stack([toolButton(.fill), toolButton(.picker), spacer()])
        ], vertical: true)

        let shapes = stack([toolButton(.line), toolButton(.rectangle), toolButton(.ellipse)])

        for size in sizes {
            let item = NSMenuItem(title: "\(Int(size)) px", action: nil, keyEquivalent: "")
            item.image = sizeIcon(size)
            sizePopup.menu?.addItem(item)
        }
        sizePopup.target = self
        sizePopup.action = #selector(chooseSize(_:))
        sizePopup.widthAnchor.constraint(equalToConstant: 116).isActive = true

        well1 = RibbonButton(image: colorIcon(canvas.color1), title: tr(.color1), tip: tr(.primaryHint))
        well2 = RibbonButton(image: colorIcon(canvas.color2), title: tr(.color2), tip: tr(.secondaryHint))
        well1.onClick = { [unowned self] in activateWell(second: false) }
        well2.onClick = { [unowned self] in activateWell(second: true) }

        let top = [0x000000, 0x7F7F7F, 0x880015, 0xED1C24, 0xFF7F27, 0xFFF200, 0x22B14C, 0x00A2E8, 0x3F48CC, 0xA349A4]
        let bottom = [0xFFFFFF, 0xC3C3C3, 0xB97A57, 0xFFAEC9, 0xFFC90E, 0xEFE4B0, 0xB5E61D, 0x99D9EA, 0x7092BE, 0xC8BFE7]
        let palette = stack([top, bottom].map { row in
            stack(row.map { Swatch(color: rgb($0), size: Metrics.swatch, target: self, action: #selector(choosePalette(_:))) },
                  spacing: 2)
        }, vertical: true, spacing: 2)

        let edit = RibbonButton(image: symbol("paintpalette", size: 22), title: tr(.moreColors), tip: tr(.chooseColor))
        edit.onClick = { [unowned self] in editColor() }

        let info = RibbonButton(image: symbol("info.circle", size: 22), title: tr(.appInfo), tip: tr(.appInfo))
        info.onClick = { [unowned self] in showInfo() }

        let ribbon = stack([
            group(tr(.edit), history), separator(),
            group(tr(.tools), tools), separator(),
            group(tr(.shapes), shapes), separator(),
            group(tr(.size), sizePopup), separator(),
            group(tr(.colors), stack([well1, well2, palette, edit], spacing: 6)), separator(),
            group(tr(.infoGroup), info)
        ], spacing: Metrics.padding)
        ribbon.alignment = .top
        ribbon.edgeInsets = NSEdgeInsets(top: Metrics.padding, left: Metrics.padding,
                                         bottom: 4, right: Metrics.padding)

        well1.selected = true
        chooseTool(.pencil)
        return ribbon
    }

    private func spacer() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: Metrics.button).isActive = true
        v.heightAnchor.constraint(equalToConstant: Metrics.button).isActive = true
        return v
    }

    private func buildWindow() {
        let ribbon = buildRibbon()
        let ribbonBack = Panel(color: rgb(0xF5F6F7))
        let edge = Panel(color: rgb(0xD5DCE4))
        let statusBack = Panel(color: rgb(0xF0F0F0))

        let desk = DeskView(frame: .zero)
        canvas.setFrameOrigin(NSPoint(x: 8, y: 8))
        desk.addSubview(canvas)
        canvas.updateSize()

        scroll.autohidesScrollers = true
        scroll.documentView = desk
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.backgroundColor = rgb(0xC8D3E2)

        status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        status.textColor = rgb(0x2B3A4A)

        zoomPopup.controlSize = .small
        zoomPopup.font = .systemFont(ofSize: 11)
        zoomPopup.addItems(withTitles: zooms.map { "\(Int($0 * 100))%" })
        zoomPopup.selectItem(at: 2)
        zoomPopup.target = self
        zoomPopup.action = #selector(chooseZoom(_:))

        let content = NSView()
        for view in [ribbonBack, ribbon, edge, scroll, statusBack, status, zoomPopup] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            ribbon.topAnchor.constraint(equalTo: content.topAnchor),
            ribbon.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            ribbon.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor),
            ribbonBack.topAnchor.constraint(equalTo: content.topAnchor),
            ribbonBack.bottomAnchor.constraint(equalTo: ribbon.bottomAnchor),
            ribbonBack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            ribbonBack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            edge.topAnchor.constraint(equalTo: ribbon.bottomAnchor),
            edge.heightAnchor.constraint(equalToConstant: 1),
            edge.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            edge.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: edge.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBack.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            statusBack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusBack.heightAnchor.constraint(equalToConstant: 28),
            statusBack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.centerYAnchor.constraint(equalTo: statusBack.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            zoomPopup.centerYAnchor.constraint(equalTo: statusBack.centerYAnchor),
            zoomPopup.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            zoomPopup.widthAnchor.constraint(equalToConstant: 84)
        ])

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = content
        window.contentMinSize = NSSize(width: 1000, height: 500)
        window.delegate = self
        // La finestra occupa tutto lo schermo disponibile.
        if let screen = NSScreen.main { window.setFrame(screen.visibleFrame, display: false) }

        canvas.onPick = { [unowned self] color, secondary in setColor(color, second: secondary) }
        canvas.onMove = { [unowned self] p in
            cursorText = p.map { "\(Int($0.x)), \(Int($0.y)) px" } ?? ""
            updateStatus()
        }
        window.makeKeyAndOrderFront(nil)
        canvas.bitmap = blankSheet()
        updateTitle()
    }

    /// Un foglio bianco grande esattamente quanto l'area visibile.
    private func blankSheet() -> Bitmap {
        window.contentView?.layoutSubtreeIfNeeded()
        let area = scroll.contentSize
        return Bitmap(width: max(1, Int(area.width) - 16), height: max(1, Int(area.height) - 16))
    }

    /// Finché non si è disegnato nulla, il foglio segue la finestra.
    /// Un disegno già iniziato non viene mai tagliato.
    func windowDidResize(_ notification: Notification) {
        guard !canvas.isDirty, fileURL == nil else { return }
        canvas.bitmap = blankSheet()
        updateStatus()
    }

    private func setZoom(_ index: Int) {
        zoomPopup.selectItem(at: index)
        canvas.zoom = zooms[index]
    }

    /// Finestra Info app con tutto centrato.
    private func showInfo() {
        func label(_ text: String, _ font: NSFont) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = font
            l.alignment = .center
            return l
        }
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let ok = NSButton(title: "OK", target: NSApp, action: Selector(("stopModal")))
        ok.keyEquivalent = "\r"
        ok.widthAnchor.constraint(equalToConstant: 100).isActive = true

        let column = stack([
            icon,
            label("Paint for MacOS", .boldSystemFont(ofSize: 17)),
            label(tr(.rights) + " © Builder29", .systemFont(ofSize: 12)),
            label(tr(.version) + " 1.0", .systemFont(ofSize: 12)),
            ok
        ], vertical: true, spacing: 8)
        column.edgeInsets = NSEdgeInsets(top: 20, left: 32, bottom: 20, right: 32)
        column.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            content.widthAnchor.constraint(greaterThanOrEqualToConstant: 320)
        ])

        let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        panel.appearance = window.appearance
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        panel.center()
        NSApp.runModal(for: panel)
        panel.orderOut(nil)
    }

    private func updateStatus() {
        status.stringValue = "\(tr(.canvas)): \(canvas.bitmap.width) × \(canvas.bitmap.height) px     \(cursorText)"
    }

    private func updateTitle() {
        window.title = "\(fileURL?.lastPathComponent ?? tr(.untitled)) - Paint"
        updateStatus()
    }

    // MARK: Strumenti e colori

    private func chooseTool(_ tool: Tool) {
        canvas.tool = tool
        for (t, b) in toolButtons { b.selected = t == tool }
        sizePopup.isEnabled = tool.hasSize
        if let index = sizes.firstIndex(of: canvas.lineWidth) { sizePopup.selectItem(at: index) }
    }

    @objc private func chooseSize(_ sender: NSPopUpButton) { canvas.lineWidth = sizes[sender.indexOfSelectedItem] }
    @objc private func chooseZoom(_ sender: NSPopUpButton) { canvas.zoom = zooms[sender.indexOfSelectedItem] }

    private func setColor(_ color: NSColor, second: Bool) {
        if second {
            canvas.color2 = color
            well2.image = colorIcon(color)
        } else {
            canvas.color1 = color
            well1.image = colorIcon(color)
        }
    }

    private func activateWell(second: Bool) {
        editingSecond = second
        well1.selected = !second
        well2.selected = second
    }

    @objc private func choosePalette(_ sender: Swatch) { setColor(sender.color, second: editingSecond) }

    private func editColor() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = editingSecond ? canvas.color2 : canvas.color1
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        if let color = sender.color.usingColorSpace(.sRGB) { setColor(color, second: editingSecond) }
    }

    @objc private func undoAction() { canvas.undo() }
    @objc private func redoAction() { canvas.redo() }

    // MARK: File

    /// Vero se si può buttare via il disegno attuale.
    private func confirmDiscard() -> Bool {
        if !canvas.isDirty { return true }
        let alert = NSAlert()
        alert.messageText = tr(.saveChanges)
        alert.addButton(withTitle: tr(.save))
        alert.addButton(withTitle: tr(.cancel))
        alert.addButton(withTitle: tr(.dontSave))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save(as: false)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    @objc private func newImage() {
        guard confirmDiscard() else { return }
        setZoom(2)
        canvas.bitmap = blankSheet()
        fileURL = nil
        updateTitle()
    }

    @objc private func openImage() {
        guard confirmDiscard() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .bmp]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let image = NSBitmapImageRep(data: data)?.cgImage,
              image.width <= 8192, image.height <= 8192 else {
            showError(tr(.openError) + " (max 8192 × 8192 px).")
            return
        }
        fileURL = url
        canvas.bitmap = Bitmap(image: image)
        // Le immagini grandi vengono rimpicciolite per farle stare nella finestra.
        window.contentView?.layoutSubtreeIfNeeded()
        let area = scroll.contentSize
        let fits = [2, 1, 0].first {
            CGFloat(image.width) * zooms[$0] <= area.width - 16 && CGFloat(image.height) * zooms[$0] <= area.height - 16
        }
        setZoom(fits ?? 0)
        updateTitle()
    }

    @objc private func saveImage() { _ = save(as: false) }
    @objc private func saveImageAs() { _ = save(as: true) }

    private func save(as choose: Bool) -> Bool {
        var target = fileURL
        if choose || target == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png, .jpeg, .bmp]
            panel.allowsOtherFileTypes = false
            panel.nameFieldStringValue = fileURL?.lastPathComponent ?? tr(.untitled) + ".png"
            guard panel.runModal() == .OK else { return false }
            target = panel.url
        }
        guard let url = target, let image = canvas.bitmap.context.makeImage() else { return false }
        let type: NSBitmapImageRep.FileType
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": type = .jpeg
        case "bmp": type = .bmp
        default: type = .png
        }
        do {
            guard let data = NSBitmapImageRep(cgImage: image).representation(using: type, properties: [:]) else {
                showError(tr(.saveError))
                return false
            }
            try data.write(to: url, options: .atomic)
        } catch {
            showError(error.localizedDescription)
            return false
        }
        fileURL = url
        canvas.isDirty = false
        updateTitle()
        return true
    }

    private func showError(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }
}
