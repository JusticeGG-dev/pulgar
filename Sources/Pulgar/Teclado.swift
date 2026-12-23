import AppKit
import GestureCore

/// Teclado flotante. No se activa ni pasa a ser la ventana con el foco: se escribe donde estaba el cursor de texto.
@MainActor final class KeyboardPanel: NSPanel {
    static let shared = KeyboardPanel()
    private static let frameKey = "teclado"
    private let store: UserDefaults
    let keyboard = KeyboardView()
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(store: UserDefaults = .standard) {
        self.store = store
        super.init(contentRect: .init(x: 0, y: 0, width: 900, height: 360), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true; animationBehavior = .none
        level = .statusBar // encima del Dock y debajo de los menús
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = keyboard
        keyboard.onClose = { [weak self] in self?.hide() }
        keyboard.onFrame = { [weak self] frame, done in self?.place(frame, done) }
        keyboard.onLayout = { [weak self] in self?.publish() }
    }

    static func screen(for f: NSRect) -> NSRect {
        let best = NSScreen.screens.max { a, b in a.frame.intersection(f).area < b.frame.intersection(f).area }
        return (best.flatMap { $0.frame.intersects(f) ? $0 : nil } ?? NSScreen.main)?.visibleFrame ?? f
    }
    /// La última posición, si sigue cabiendo; si no, abajo y centrado en la pantalla del cursor.
    func startFrame() -> NSRect {
        if let text = store.string(forKey: Self.frameKey) {
            let f = NSRectFromString(text)
            if f.width > 0 { return Keyboard.fit(f, in: Self.screen(for: f)) }
        }
        let mouse = NSEvent.mouseLocation
        let s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .init(x: 0, y: 0, width: 1200, height: 800)
        let w = min(s.width * 0.72, 1200), h = w * 0.42
        return Keyboard.fit(.init(x: s.midX - w / 2, y: s.minY + 20, width: w, height: h), in: s)
    }
    func show() {
        setFrame(startFrame(), display: true)
        keyboard.reset()
        orderFrontRegardless()
        publish()
        log("TECLADO abierto \(NSStringFromRect(frame))")
    }
    func hide() {
        guard isVisible else { return }
        keyboard.release()
        orderOut(nil)
        ignoresMouseEvents = false
        publish()
        log("TECLADO cerrado")
    }
    func toggle() { if isVisible { hide() } else { show() } }

    private func place(_ f: NSRect, _ done: Bool) {
        setFrame(done ? Keyboard.fit(f, in: Self.screen(for: f)) : f, display: true)
        if done { store.set(NSStringFromRect(frame), forKey: Self.frameKey); publish() }
    }
    /// Desplazar con el cursor encima: el teclado se aparta y lo recibe la ventana de debajo.
    func passThrough(_ on: Bool) {
        ignoresMouseEvents = on && isVisible
        if !on { keyboard.refreshHover() }
    }
    /// El motor necesita saber qué hay bajo el cursor. Coordenadas de CGEvent: hacia abajo desde la pantalla principal.
    private func publish() {
        guard isVisible else { Controller.shared.setKeyboard(nil, []); return }
        let top = NSScreen.screens.first?.frame.height ?? 0
        func global(_ r: CGRect) -> CGRect { CGRect(x: frame.minX + r.minX, y: top - frame.maxY + r.minY, width: r.width, height: r.height) }
        Controller.shared.setKeyboard(global(keyboard.bounds), keyboard.spots.map { (global($0.0), $0.1) })
    }
}

private extension CGRect { var area: CGFloat { isNull ? 0 : width * height } }

/// Dibuja las teclas y recibe los clics. Va hacia abajo, como la geometría de `Keyboard`.
final class KeyboardView: NSView {
    private(set) var board = Keyboard()
    private(set) var hovered: Keyboard.Key?
    private var flashed: String?, flashEnd: Timer?
    private var repeating: (key: Keyboard.Key, strokes: [Stroke])?, repeatTimer: Timer?
    private enum Drag { case move, resize }
    private var drag: (kind: Drag, mouse: NSPoint, frame: NSRect)?
    private var barHover: Bar?
    private enum Bar { case close, move, resize }

    var type: ([Stroke]) -> Void = { strokes in
        let layout = KeyLayout.current()
        for s in strokes { Controller.shared.type(Typing.events(s, layout)) }
    }
    var stillPressed = { NSEvent.pressedMouseButtons != 0 }
    var onClose: () -> Void = {}, onLayout: () -> Void = {}
    var onFrame: (NSRect, Bool) -> Void = { _, _ in }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    // MARK: Geometría

    private var barHeight: CGFloat { max(40, bounds.height * 0.11) }
    var keyArea: CGRect { CGRect(x: 8, y: barHeight, width: bounds.width - 16, height: bounds.height - barHeight - 8) }
    private var closeRect: CGRect { CGRect(x: 0, y: 0, width: 76, height: barHeight) }
    private var resizeRect: CGRect { CGRect(x: bounds.width - 76, y: 0, width: 76, height: barHeight) }
    private var moveRect: CGRect { CGRect(x: 76, y: 0, width: bounds.width - 152, height: barHeight) }
    var spots: [(CGRect, PointerSpot)] {
        [(moveRect, .handle), (resizeRect, .handle)] + board.cells(in: keyArea).filter(\.key.repeats).map { ($0.frame, .repeatKey) }
    }
    func frame(of id: String) -> CGRect? { board.cells(in: keyArea).first { $0.key.id == id }?.frame }
    private func bar(at p: CGPoint) -> Bar? { closeRect.contains(p) ? .close : resizeRect.contains(p) ? .resize : moveRect.contains(p) ? .move : nil }

    // MARK: Ratón

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    private func hover(_ p: CGPoint?) {
        let key = p.flatMap { board.key(at: $0, in: keyArea) }, b = p.flatMap(bar)
        if key != hovered || b != barHover { hovered = key; barHover = b; needsDisplay = true }
    }
    func refreshHover() {
        guard let window else { return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover(bounds.contains(p) ? p : nil)
    }
    override func mouseMoved(with e: NSEvent) { hover(convert(e.locationInWindow, from: nil)) }
    override func mouseEntered(with e: NSEvent) { hover(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with _: NSEvent) { if drag == nil { hover(nil) } }
    override func rightMouseDown(with e: NSEvent) { mouseDown(with: e) }       // el clic físico en la zona derecha también pulsa
    override func rightMouseDragged(with e: NSEvent) { mouseDragged(with: e) }
    override func rightMouseUp(with e: NSEvent) { mouseUp(with: e) }
    override func scrollWheel(with _: NSEvent) {}

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        hover(p)
        switch bar(at: p) {
        case .close: onClose(); return
        case .move, .resize:
            if let window { drag = (bar(at: p) == .move ? .move : .resize, NSEvent.mouseLocation, window.frame) }
            return
        case nil: break
        }
        if let key = board.key(at: p, in: keyArea) { press(key) }
    }
    override func mouseDragged(with e: NSEvent) {
        if let drag { onFrame(target(drag, NSEvent.mouseLocation), false); return }
        hover(convert(e.locationInWindow, from: nil))
        if let r = repeating, hovered != r.key { release() } // salirse de la tecla la suelta
    }
    override func mouseUp(with _: NSEvent) {
        release()
        if let d = drag { drag = nil; onFrame(target(d, NSEvent.mouseLocation), true); refreshHover() }
    }
    private func target(_ d: (kind: Drag, mouse: NSPoint, frame: NSRect), _ now: NSPoint) -> NSRect {
        let dx = now.x - d.mouse.x, dy = now.y - d.mouse.y
        switch d.kind {
        case .move: return d.frame.offsetBy(dx: dx, dy: dy)
        case .resize: // esquina de arriba a la derecha: la de abajo a la izquierda no se mueve
            return .init(x: d.frame.minX, y: d.frame.minY, width: max(d.frame.width + dx, Keyboard.minimum.width),
                         height: max(d.frame.height + dy, Keyboard.minimum.height))
        }
    }

    // MARK: Teclas

    func press(_ key: Keyboard.Key) {
        let layer = board.layer, strokes = board.press(key)
        flash(key.id)
        if !strokes.isEmpty { type(strokes) }
        if key.repeats, !strokes.isEmpty {
            release()
            repeating = (key, strokes)
            schedule(min(max(NSEvent.keyRepeatDelay, 0.35), 0.6))
        }
        if board.layer != layer { refreshHover(); onLayout() }
        needsDisplay = true
    }
    private func schedule(_ delay: Double) {
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let r = self.repeating else { return }
                guard self.stillPressed() else { self.release(); return } // por si se pierde el "soltar"
                self.type(r.strokes); self.flash(r.key.id)
                self.schedule(min(max(NSEvent.keyRepeatInterval, 0.08), 0.15)) // con el pulgar cuesta parar a tiempo
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }
    func release() { repeatTimer?.invalidate(); repeatTimer = nil; repeating = nil }
    func reset() { release(); board = Keyboard(); drag = nil; hovered = nil; barHover = nil; flashed = nil; needsDisplay = true; refreshHover() }
    private func flash(_ id: String) {
        flashed = id; needsDisplay = true; flashEnd?.invalidate()
        let timer = Timer(timeInterval: 0.12, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.flashed = nil; self?.needsDisplay = true } }
        RunLoop.main.add(timer, forMode: .common)
        flashEnd = timer
    }

    // MARK: Dibujo

    private static let icons: [String: (String, String)] = [
        "delete": ("delete.left", "borrar"), "enter": ("return", "intro"), "tab": ("arrow.right.to.line", "tab"), "escape": ("escape", "esc"),
        "shift": ("shift", "mayús"), "caps": ("capslock", "bloq mayús"), "control": ("control", "control"), "option": ("option", "opción"), "command": ("command", "cmd"),
        "left": ("arrow.left", ""), "right": ("arrow.right", ""), "up": ("arrow.up", ""), "down": ("arrow.down", ""), "space": ("", "espacio"),
    ]
    private func icon(_ name: String, _ size: CGFloat, _ color: NSColor, at c: CGPoint) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [color]))
        guard let i = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        i.draw(in: CGRect(x: c.x - i.size.width / 2, y: c.y - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver,
               fraction: 1, respectFlipped: true, hints: nil)
    }
    private func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, at c: CGPoint) {
        let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        let b = t.size()
        t.draw(at: CGPoint(x: c.x - b.width / 2, y: c.y - b.height / 2))
    }
    override func draw(_: NSRect) {
        NSColor(white: 0.1, alpha: 0.95).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 20, yRadius: 20).fill()
        drawBar()
        let rowHeight = keyArea.height / CGFloat(board.rows.count)
        for cell in board.cells(in: keyArea) { draw(cell, rowHeight) }
    }
    private func drawBar() {
        func back(_ r: CGRect, _ b: Bar) {
            guard barHover == b else { return }
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 5, dy: 4), xRadius: 10, yRadius: 10).fill()
        }
        back(closeRect, .close); back(moveRect, .move); back(resizeRect, .resize)
        icon("xmark", 17, .white, at: .init(x: closeRect.midX, y: closeRect.midY))
        icon("arrow.down.left.and.arrow.up.right", 17, .white, at: .init(x: resizeRect.midX, y: resizeRect.midY))
        NSColor.white.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: .init(x: moveRect.midX - 45, y: moveRect.midY - 3, width: 90, height: 6), xRadius: 3, yRadius: 3).fill()
    }
    private func draw(_ cell: Keyboard.Cell, _ rowHeight: CGFloat) {
        let key = cell.key, over = hovered == key, hit = flashed == key.id, on = board.isOn(key)
        let r = cell.frame.insetBy(dx: over ? 1 : 3, dy: over ? 1 : 3)
        var isChar = false
        if case .text = key.action, key.id != "space" { isChar = true }
        if key.action == .accent { isChar = true }
        let fill: NSColor = hit ? .white : over ? .controlAccentColor : on ? .systemOrange : .white.withAlphaComponent(isChar ? 0.17 : 0.09)
        fill.setFill()
        let shape = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
        shape.fill()
        if over || on { // apuntada: borde blanco; fija: naranja, también con el cursor encima
            (over && on ? NSColor.systemOrange : .white).setStroke(); shape.lineWidth = over ? 3 : 1.5; shape.stroke()
        }
        let ink: NSColor = hit || (on && !over) ? .black : .white
        let c = CGPoint(x: r.midX, y: r.midY), unit = min(rowHeight, keyArea.width / Keyboard.units)
        guard let (symbol, name) = Self.icons[key.id] else {
            let size = unit * (over ? 0.52 : 0.44)
            if key.action == .accent { // el signo suelto es minúsculo y va pegado arriba
                text(board.label(key), size * 1.7, .semibold, ink, at: .init(x: c.x, y: c.y + size * 0.3))
                text("tilde", max(unit * 0.17, 9), .medium, ink.withAlphaComponent(0.85), at: .init(x: c.x, y: c.y + unit * 0.25))
            } else { text(board.label(key), size, .medium, ink, at: c) }
            return
        }
        if symbol.isEmpty { text(name, unit * 0.22, .regular, ink.withAlphaComponent(0.8), at: c); return }
        icon(symbol, unit * 0.3, ink, at: .init(x: c.x, y: name.isEmpty ? c.y : c.y - unit * 0.12))
        if !name.isEmpty { text(name, max(unit * 0.17, 9), .medium, ink.withAlphaComponent(0.85), at: .init(x: c.x, y: c.y + unit * 0.25)) }
    }
}

/// Dibuja el teclado en varios estados a un PNG, sin ponerlo en pantalla.
@MainActor func captureKeyboard(to path: String) {
    func view(_ size: NSSize, _ ids: [String], over: String?) -> NSBitmapImageRep {
        let v = KeyboardView(frame: .init(origin: .zero, size: size)); v.type = { _ in }
        for id in ids { v.press(v.board.keys.first { $0.id == id }!) }
        v.preview(over: over)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep
    }
    let shots = [view(.init(width: 1058, height: 444), [], over: "ñ"), view(.init(width: 1058, height: 444), ["shift", "command", "accent"], over: "h"),
                 view(.init(width: 1058, height: 444), ["layer", "caps"], over: "delete"), view(Keyboard.minimum, [], over: "e")]
    let height = shots.reduce(CGFloat(10)) { $0 + $1.size.height + 10 }
    let all = NSImage(size: .init(width: 1078, height: height))
    all.lockFocus()
    NSColor.systemTeal.setFill(); NSRect(origin: .zero, size: all.size).fill()
    var y = height
    for s in shots { y -= s.size.height + 10; s.draw(in: .init(x: 10, y: y, width: s.size.width, height: s.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil) }
    all.unlockFocus()
    if let t = all.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)) }
}
extension KeyboardView {
    fileprivate func preview(over id: String?) { flashEnd?.invalidate(); flashed = nil; hovered = board.keys.first { $0.id == id } }
}

/// Teclado en pantalla sin leer el ratón ni escribir en ningún sitio: anota en un fichero lo que mandaría y quién tiene el foco.
@MainActor func demoKeyboard(log path: String) -> Never {
    let app = NSApplication.shared, store = UserDefaults(suiteName: "io.github.justicegg-dev.pulgar.demo-teclado")!
    let panel = KeyboardPanel(store: store)
    var lines: [String] = []
    func note(_ s: String) {
        lines.append("\(s) | delante: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") | demo activa: \(NSApp.isActive), con foco: \(panel.isKeyWindow)")
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
    panel.keyboard.type = { note("\($0)") }
    panel.keyboard.onClose = { note("cerrar"); exit(0) }
    DispatchQueue.main.async {
        note("antes de abrir"); panel.show(); note("abierto \(panel.frame)")
    }
    app.run(); exit(0)
}
