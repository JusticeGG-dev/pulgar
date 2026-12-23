import AppKit
import GestureCore

struct UIState: Equatable {
    var mode = Mode.raton
    var ring: Double?
    var menu: MenuPosition?
    var connected = false
}

/// Lo que enseña el ratón virtual de Ajustes.
struct Live: Equatable {
    var contacts: [ContactInfo] = []
    var width = 51.5, height = 90.6
    var pressed = false
    var mode = Mode.raton
    var detected = ""
}

/// Une el motor con el sistema. Lo llaman el hilo táctil, el del tap y el principal.
final class Controller: @unchecked Sendable {
    static let shared = Controller()
    private let lock = NSRecursiveLock()
    private let engine = GestureEngine()
    private let output = Output()
    private var offset = 0.0           // reloj táctil menos reloj del sistema
    private var lastSensorEvent = -10.0, lastOtherEvent = -10.0, lastPosted = -10.0
    private var touching = false
    private var connected = false
    private var ready = false          // hay tap activo (permiso de Accesibilidad)
    private var published = UIState()
    var onUI: ((UIState) -> Void)?     // se llama en el hilo principal
    var recordTouches = true
    private var onLive: ((Live) -> Void)?   // solo mientras se ve el ratón virtual; hilo principal
    private var liveSent = Live(), liveAt = 0.0
    private var detected = "", detectedAt = -10.0
    private var nativeAs: (button: MouseButton, clicks: Int)?   // Ratón: en qué se convierte el clic en curso
    private var scrollSum = 0.0
    var onGuide: (() -> Void)?         // se llama en el hilo principal
    var onKeyboard: (() -> Void)?      // abrir o cerrar el teclado; hilo principal
    var onPassThrough: ((Bool) -> Void)? // apartar el teclado para desplazar lo de debajo; hilo principal
    private var keyboardFrame: CGRect?, keyboardSpots: [(CGRect, PointerSpot)] = []
    private enum Pass { case off, asked, on }
    private var pass = Pass.off, passHeld = 0.0

    private init() { engine.log = { log($0) } }
    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    private var now: Double { ProcessInfo.processInfo.systemUptime + offset }

    var state: UIState { locked { UIState(mode: engine.mode, ring: engine.ring, menu: engine.menu, connected: connected) } }

    func watch(_ f: ((Live) -> Void)?) { locked { onLive = f; liveSent = Live(); liveAt = 0 } }
    private func see(_ text: String) { detected = text; detectedAt = ProcessInfo.processInfo.systemUptime }
    private func publishLive() {
        guard let onLive else { return }
        let t = ProcessInfo.processInfo.systemUptime
        if t - detectedAt > 1.2 { detected = "" }
        let live = Live(contacts: engine.contacts, width: engine.width, height: engine.height, pressed: engine.buttonPressed,
                        mode: engine.mode, detected: detected)
        // 30 por segundo bastan; los cambios de dedos o de botón salen siempre.
        guard live != liveSent, t - liveAt > 0.033 || live.contacts.count != liveSent.contacts.count
            || live.pressed != liveSent.pressed || live.detected != liveSent.detected else { return }
        liveSent = live; liveAt = t
        DispatchQueue.main.async { onLive(live) }
    }
    private static func name(_ a: SystemAction) -> String {
        switch a {
        case .spaceLeft: "Escritorio anterior"; case .spaceRight: "Escritorio siguiente"
        case .missionControl: "Mission Control"; case .appExpose: "Ventanas de la app"; case .showDesktop: "Ver escritorio"
        case .nextSlide: "Diapositiva siguiente"; case .previousSlide: "Diapositiva anterior"
        case .playPause: "Play / pausa"; case .previousTrack: "Pista anterior"; case .nextTrack: "Pista siguiente"
        case .volumeUp: "Más volumen"; case .volumeDown: "Menos volumen"
        case .seekBack: "Retroceder 5 s"; case .seekForward: "Avanzar 5 s"
        }
    }

    // MARK: Teclado virtual

    /// Sitio del teclado y de sus partes especiales, en coordenadas de CGEvent; nil si está cerrado.
    func setKeyboard(_ frame: CGRect?, _ spots: [(CGRect, PointerSpot)]) { locked { keyboardFrame = frame; keyboardSpots = spots } }
    func spot(at p: CGPoint) -> PointerSpot {
        locked {
            guard let f = keyboardFrame, f.contains(p) else { return .normal }
            return keyboardSpots.first { $0.0.contains(p) }?.1 ?? .key
        }
    }
    /// Sin anotar qué se escribe: el registro nunca lo guarda.
    func intercept(_ f: ((CGEvent) -> Void)?) { locked { output.post = f ?? { $0.post(tap: .cghidEventTap) } } } // solo pruebas
    func type(_ events: [CGEvent]) { locked { events.forEach(output.send) } }

    /// Lo que se desplaza con el cursor sobre el teclado es para la ventana de debajo.
    private func scroll(_ dy: Double) {
        guard spot(at: output.cursor) != .normal, pass != .on else { output.scroll(dy: dy + passHeld); passHeld = 0; return }
        passHeld += dy
        guard pass == .off else { return }
        pass = .asked
        DispatchQueue.main.async {
            self.onPassThrough?(true)
            // El sistema tarda en enterarse (medido: 11 ms); lo deslizado mientras tanto se guarda y sale después.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { self.locked { if self.pass == .asked { self.pass = .on } } }
        }
    }
    private func endPass() {
        passHeld = 0
        guard pass != .off else { return }
        pass = .off
        DispatchQueue.main.async { self.onPassThrough?(false) }
    }

    private func run(_ actions: [Action]) {
        for action in actions {
            switch action {
            case .down, .up, .perform, .releaseNative, .nativeClick: log("EMITE \(action)".replacingOccurrences(of: "GestureCore.", with: ""))
            default: break
            }
            switch action {
            case let .move(_, _, drag, _): see(drag == nil ? "Mover" : "Arrastrar")
            case let .down(b, clicks): see(b == .right ? "Clic derecho" : clicks > 1 ? "Doble clic" : "Clic")
            case let .scroll(dy): see("Desplazar"); scrollSum += dy
            case let .perform(a): see(Self.name(a))
            default: break
            }
            switch action {
            case let .move(dx, dy, drag, clicks): lastPosted = ProcessInfo.processInfo.systemUptime; output.move(dx: dx, dy: dy, drag: drag, clicks: clicks)
            case let .down(b, clicks): output.button(b, down: true, clicks: clicks)
            case let .up(b, clicks): output.button(b, down: false, clicks: clicks)
            case let .scroll(dy): scroll(dy)
            case let .perform(a): output.perform(a)
            case .releaseNative: output.releaseNative()
            case .nativeClick: output.nativeClick()
            case let .modeChanged(m): log("MODO \(m.rawValue)")
            case .openGuide: DispatchQueue.main.async { self.onGuide?() }
            case .toggleKeyboard: DispatchQueue.main.async { self.onKeyboard?() }
            }
        }
        publish(); publishLive()
    }
    private func publish() {
        let s = state
        guard s != published else { return }
        published = s
        DispatchQueue.main.async { self.onUI?(s) }
    }

    func apply(_ settings: Settings, naturalScroll: Bool) { locked {
        if engine.settings != settings || output.naturalScroll != naturalScroll {
            log("AJUSTES clic derecho \(settings.secondary) \(Int(settings.secondaryWidth * 100)) %, dos dedos \(settings.twoFingerSecondary), borde \(settings.scrollEdge) \(Int(settings.scrollEdgeWidth * 100)) %, natural \(naturalScroll), tocar \(settings.tapToClick), arrastrar \(settings.tapDrag), arriba \(settings.pressUp), abajo \(settings.pressDown)")
        }
        engine.settings = settings; output.naturalScroll = naturalScroll
    } }

    func setMode(_ mode: Mode, why: String) {
        locked {
            guard mode == .raton || ready else { return }
            log("Cambio a \(mode.rawValue) (\(why))")
            output.syncCursor()
            let changed = engine.mode != mode
            run(engine.setMode(mode))
            if changed { publish() }
        }
    }
    func setConnected(_ value: Bool, width: Double = 0, height: Double = 0) {
        locked {
            run(engine.reset()); endPass()
            connected = value; touching = false
            if width > 0, height > 0 { engine.width = width; engine.height = height }
            publish()
        }
    }
    func setReady(_ value: Bool) {
        locked {
            ready = value
            if !value { run(engine.reset() + engine.setMode(.raton)) }
        }
    }

    /// Para el vigilante del cursor: quién lo ha movido, si no ha sido la app.
    func foreignOrigin(_ p: CGPoint) -> String? {
        locked {
            let t = ProcessInfo.processInfo.systemUptime
            if spot(at: p) != .normal { return nil } // por dónde va el cursor sobre las teclas diría lo que se escribe
            if t - lastPosted < 0.03 || hypot(p.x - output.cursor.x, p.y - output.cursor.y) < 1 { return nil }
            return t - lastSensorEvent < 0.05 ? "SENSOR del Magic Mouse" : t - lastOtherEvent < 0.05 ? "otro ratón o trackpad" : "origen desconocido"
        }
    }

    func frame(_ touches: [Touch], time: Double) {
        SensorTest.shared.touches(touches)
        locked {
            offset = time - ProcessInfo.processInfo.systemUptime
            if !touching, !touches.isEmpty, !engine.buttonPressed { output.syncCursor() }
            touching = !touches.isEmpty
            engine.spot = spot(at: output.cursor)
            // Sobre el teclado no se anotan los dedos: con su recorrido se podría saber qué se escribe.
            let record = recordTouches && (engine.spot == .normal || engine.mode == .raton)
            if record, !touches.isEmpty {
                log(String(format: "F %.3f b%d", time, engine.buttonPressed ? 1 : 0)
                    + touches.map { String(format: " %d:%.1f,%.1f,%.2f,%.1f", $0.id, $0.x, $0.y, $0.size, $0.axis) }.joined())
            }
            engine.traceMoves = record
            run(engine.frame(touches, time: time))
            if pass != .off, !engine.contacts.contains(where: \.scrolling) { endPass() }
            if touches.isEmpty, scrollSum != 0 {
                log(String(format: "DESPLAZADO dedo %.0f, contenido %@ (natural %@)", scrollSum, (scrollSum > 0) == output.naturalScroll ? "sube" : "baja", "\(output.naturalScroll)"))
                scrollSum = 0
            }
        }
    }

    /// Eventos del sistema vistos por el tap. Devuelve false para descartarlos.
    func filter(_ type: CGEventType, _ event: CGEvent, fromMagicMouse: Bool) -> Bool {
        locked {
            let isMove = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type)
            guard fromMagicMouse else {
                if engine.mode != .raton, [1, 3, 25].contains(type.rawValue) { log("Botón de OTRO dispositivo (tipo \(type.rawValue))") }
                if isMove { output.cursor = event.location; lastOtherEvent = ProcessInfo.processInfo.systemUptime }
                return true
            }
            if engine.mode != .raton, !isMove, [1, 2, 3, 4, 25, 26].contains(type.rawValue) { log("Evento nativo de botón \(type.rawValue) del Magic Mouse") }
            // Sin lectura táctil no se bloquea nada: el ratón tiene que seguir funcionando.
            guard connected else { return true }
            switch type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                let native: MouseButton = type == .rightMouseDown ? .right : .left
                engine.spot = spot(at: engine.mode == .raton ? event.location : output.cursor)
                let r = engine.buttonDown(time: now, native: native)
                nativeAs = nil
                if engine.mode == .raton, type != .otherMouseDown, let b = engine.pressButton {
                    // En Ratón el clic lo da macOS, pero izquierdo o derecho lo deciden los Ajustes.
                    let clicks = b == native ? max(engine.pressClicks, Int(event.getIntegerValueField(.mouseEventClickState))) : engine.pressClicks
                    nativeAs = (b, clicks)
                    Output.retarget(event, to: b, clicks: clicks)
                    see(b == .right ? "Clic derecho" : clicks > 1 ? "Doble clic" : "Clic")
                    log("SALE \(b == .right ? "derecho" : "izquierdo") x\(clicks)\(b == native ? "" : " (cambiado)")")
                }
                if engine.mode == .raton { output.heldDown = event.copy(); output.heldUp = nil }
                run(r.actions)
                return r.pass
            case .leftMouseUp, .rightMouseUp, .otherMouseUp:
                if let n = nativeAs { Output.retarget(event, to: n.button, clicks: n.clicks); nativeAs = nil }
                if engine.mode == .raton { output.heldUp = event.copy() }
                let r = engine.buttonUp(time: now)
                run(r.actions)
                return r.pass
            default:
                if isMove {
                    lastSensorEvent = ProcessInfo.processInfo.systemUptime
                    let d = hypot(event.getDoubleValueField(.mouseEventDeltaX), event.getDoubleValueField(.mouseEventDeltaY))
                    // Cada evento, con su hora en el reloj táctil: así se puede repetir el uso tal como fue.
                    if engine.mode != .raton, recordTouches { log(String(format: "S %.3f %.1f", now, d)) }
                    let r = engine.sensorMoved(distance: d, time: now)
                    run(r.actions)
                    if let n = nativeAs { Output.retarget(event, to: n.button, clicks: n.clicks) }
                    return r.pass
                }
                return engine.mode == .raton // scroll y gestos nativos
            }
        }
    }
}
