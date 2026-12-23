import AppKit
import GestureCore

let ownMark: Int64 = 0x50554C47 // "PULG": marca de los eventos que emite la app

/// Traduce las acciones del motor a eventos del sistema. Se usa siempre bajo el cerrojo del Controller.
final class Output {
    private let source = CGEventSource(stateID: .hidSystemState)
    var cursor = CGPoint.zero
    var heldDown: CGEvent?, heldUp: CGEvent? // modo Ratón: clic retenido
    var post: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) } // las pruebas lo cambian para no tocar el sistema
    private var scrollRest = 0.0
    var naturalScroll = true

    init() { source?.localEventsSuppressionInterval = 0; syncCursor() }
    func syncCursor() { cursor = CGEvent(source: nil)?.location ?? cursor }

    /// Modo Ratón: convierte un clic o arrastre nativo en izquierdo o derecho.
    static func retarget(_ event: CGEvent, to button: MouseButton, clicks: Int) {
        let right = button == .right
        switch event.type {
        case .leftMouseDown, .rightMouseDown: event.type = right ? .rightMouseDown : .leftMouseDown
        case .leftMouseUp, .rightMouseUp: event.type = right ? .rightMouseUp : .leftMouseUp
        case .leftMouseDragged, .rightMouseDragged: event.type = right ? .rightMouseDragged : .leftMouseDragged
        default: return
        }
        event.setIntegerValueField(.mouseEventButtonNumber, value: right ? 1 : 0)
        if clicks > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
    }

    func send(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: ownMark)
        post(event)
    }
    private func mouse(_ type: CGEventType, _ button: CGMouseButton, clicks: Int, dx: Double = 0, dy: Double = 0) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: cursor, mouseButton: button) else { return }
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        e.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        if clicks > 0 { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        e.flags = CGEventSource.flagsState(.hidSystemState) // ⇧-clic y similares siguen funcionando
        send(e)
    }
    func move(dx: Double, dy: Double, drag: MouseButton?, clicks: Int) {
        var p = CGPoint(x: cursor.x + dx, y: cursor.y + dy)
        var n: UInt32 = 0, display: CGDirectDisplayID = 0
        CGGetDisplaysWithPoint(p, 1, &display, &n)
        if n == 0 { // fuera de toda pantalla: pegado al borde de la actual
            CGGetDisplaysWithPoint(cursor, 1, &display, &n)
            let b = CGDisplayBounds(n > 0 ? display : CGMainDisplayID())
            p.x = min(max(p.x, b.minX), b.maxX - 1); p.y = min(max(p.y, b.minY), b.maxY - 1)
        }
        cursor = p
        switch drag {
        case nil: mouse(.mouseMoved, .left, clicks: 0, dx: dx, dy: dy)
        case .left: mouse(.leftMouseDragged, .left, clicks: clicks, dx: dx, dy: dy)
        case .right: mouse(.rightMouseDragged, .right, clicks: clicks, dx: dx, dy: dy)
        }
    }
    func button(_ button: MouseButton, down: Bool, clicks: Int) {
        if button == .left { mouse(down ? .leftMouseDown : .leftMouseUp, .left, clicks: clicks) }
        else { mouse(down ? .rightMouseDown : .rightMouseUp, .right, clicks: clicks) }
    }
    func releaseNative() {
        if let e = heldDown { send(e) }
        heldDown = nil
    }
    func nativeClick() {
        releaseNative()
        if let e = heldUp { send(e) }
        heldUp = nil
    }
    func scroll(dy: Double) {
        // Los eventos emitidos no pasan por el ajuste de "desplazamiento natural": se aplica aquí.
        scrollRest += naturalScroll ? -dy : dy
        let whole = scrollRest.rounded(.towardZero)
        guard whole != 0 else { return }
        scrollRest -= whole
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: Int32(whole), wheel2: 0, wheel3: 0) else { return }
        send(e)
    }
    private func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
            e.flags = flags.union([.maskNumericPad, .maskSecondaryFn]) // como una flecha real
            send(e)
        }
    }
    func perform(_ action: SystemAction) {
        let left: CGKeyCode = 123, right: CGKeyCode = 124, up: CGKeyCode = 126, f11: CGKeyCode = 103
        switch action {
        case .spaceLeft: key(left, .maskControl)
        case .spaceRight: key(right, .maskControl)
        case .nextSlide: key(right, [])
        case .previousSlide: key(left, [])
        case .missionControl: if !Dock.send("com.apple.expose.awake") { key(up, .maskControl) }
        case .showDesktop: if !Dock.send("com.apple.showdesktop.awake") { key(f11, []) }
        case .appExpose: if !Dock.send("com.apple.expose.front.awake") { key(125, .maskControl) } // ⌃↓
        case .seekBack: Seek.run(-5) { self.key(left, []) }
        case .seekForward: Seek.run(5) { self.key(right, []) }
        case .playPause: media(16)      // NX_KEYTYPE_PLAY
        case .nextTrack: media(17)      // NX_KEYTYPE_NEXT
        case .previousTrack: media(18)  // NX_KEYTYPE_PREVIOUS
        case .volumeUp: media(0)        // NX_KEYTYPE_SOUND_UP
        case .volumeDown: media(1)      // NX_KEYTYPE_SOUND_DOWN
        }
    }
    /// Teclas multimedia del teclado: van como eventos de sistema, no como teclas normales.
    private func media(_ key: Int) {
        for (state, flags) in [(0xA, 0xA00), (0xB, 0xB00)] { // apretar y soltar
            guard let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(flags)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | (state << 8), data2: -1)?.cgEvent else { return }
            send(e)
        }
    }
}

/// Aviso directo al Dock (API privada): no depende de los atajos configurados.
enum Dock {
    private typealias Send = @convention(c) (CFString, Int32) -> Void
    private static let function: Send? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification")
        .map { unsafeBitCast($0, to: Send.self) }
    static var available: Bool { function != nil }
    static func send(_ name: String) -> Bool {
        guard let function else { return false }
        function(name as CFString, 0)
        return true
    }
}
