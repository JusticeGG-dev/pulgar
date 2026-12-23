import CoreGraphics
import Foundation

/// Máquina de gestos. Recibe toques, clic físico y movimiento del sensor, y devuelve acciones.
/// Todos los tiempos van en el mismo reloj, en segundos. No es segura entre hilos.
public final class GestureEngine {
    public var settings = Settings()
    public private(set) var mode = Mode.raton
    public private(set) var ring: Double?          // progreso 0...1 del anillo
    public private(set) var menu: MenuPosition?
    public private(set) var contacts: [ContactInfo] = []
    public private(set) var lastEvent = ""
    public private(set) var buttonPressed = false
    /// Botón del clic en curso, y cuántos clics seguidos lleva.
    public var pressButton: MouseButton? { press?.button }
    public var pressClicks: Int { press?.clicks ?? 0 }
    public var width = 51.5, height = 90.6         // mm
    public var spot = PointerSpot.normal           // qué hay bajo el cursor; lo pone la app
    public var log: ((String) -> Void)?
    public var traceMoves = false                  // anotar cada movimiento del cursor y su dedo

    // Agarre: un dedo tumbado o la palma nacen alargados; además queda una franja mínima.
    // Medido con toques reales: los pulgares nacen con eje <= 9,7 y el agarre con >= 12.
    static let edgeSide = 2.0, edgeBottom = 9.0, gripAxis = 12.0
    static let lateral = 7.0                       // cerca del borde se pide más para mover o tocar
    static let clickSlop = 2.2, gripSlop = 5.0     // mm que puede bascular un dedo al apretar
    // Con el ratón moviéndose, los dedos resbalan: no mueven nada hasta que se para.
    static let deskWindow = 0.2, deskPoints = 3.0, deskHold = 0.25
    static let ringDelay = 0.35, menuStep = 4.5, slide = 8.0, gestureSlide = 5.0, volumeStep = 6.0

    static let tapDragGap = 0.17, tapDragNear = 4.0   // segundo toque de "tocar y arrastrar"
    static let keyHold = 0.3                          // dedo quieto sobre Borrar o una flecha: queda apretada
    static let tapThenPress = 0.3                     // toque y apretón seguidos: doble clic

    private enum Axis { case none, horizontal, vertical }
    private struct Track {
        var start: CGPoint, startT: Double, grip: Bool, edge: Bool, lateral: Bool, clicked: Bool
        var pos: CGPoint, filtered: CGPoint, lastT: Double
        var size: Double
        var speed = 0.0, maxDistance = 0.0
        var slowPos: CGPoint        // posición con retardo: si pos se separa, el dedo se mueve
        var anchor: CGPoint         // desde dónde se mide el arranque
        var armed = false           // el movimiento ya es intencionado
        var lastMoveT: Double
        var slideFrom = CGPoint.zero, axis = Axis.none, slid = false
        var tapDrag = false         // segundo toque de "tocar y mantener"
        var noTap = false           // llegó al agarrar el ratón
        var pair: Int?              // el otro dedo de un gesto de dos
        var moved = false           // se ha deslizado: ya no vale como toque de dos dedos
        var volumeAt = 0.0          // altura del último paso de volumen
        var scrolls = false         // nació en el borde lateral y va en vertical: desplaza
        var round = false           // forma de yema: aunque nazca en el filo puede desplazar
        var frozen = 0.0            // mm recorridos sin contar porque el ratón se movía
        var wasFrozen = false
    }
    private struct Press {
        enum Kind { case waiting, drag, gesture, menu, native, dead }
        var kind = Kind.waiting
        var t0: Double
        var contact: Int?
        var button: MouseButton
        var center: Bool
        var clicks: Int
        var sent = false            // ya se ha emitido el "apretar"
        var held = false            // modo Ratón: clic retenido hasta saber si es menú
        var double = false          // segunda pulsación de un doble clic físico
        var anchors: [Int: CGPoint]
        var sensor = 0.0
        var fired = false           // Multimedia: ya ha saltado, soltar no es play/pausa
        var origin = CGPoint.zero   // menú y gestos: desde dónde se mide el deslizamiento
    }

    private var tracks: [Int: Track] = [:]
    private var activeID: Int?
    private var press: Press?
    private var tapDragID: Int?
    private var swallowUp = false
    private var lastSensorT = -10.0, lastFrameT = 0.0
    private var deskStart = -10.0, deskSum = 0.0, deskUntil = -10.0
    private var lastClickT = -10.0, clickCount = 0, travelSinceClick = 0.0, lastClickPhysical = false, lastClickButton = MouseButton.left
    private var lastTap: (t: Double, pos: CGPoint)?
    private var out: [Action] = []
    private var grabUntil = -10.0
    private var lifted: [Int: Bool] = [:]     // dedo de una pareja ya levantado: ¿valió como toque?
    private var touchMenu: (id: Int, origin: CGPoint)?   // menú abierto con dos dedos

    public init() {}

    // MARK: Entradas

    public func frame(_ touches: [Touch], time t: Double) -> [Action] {
        lastFrameT = t
        var seen = Set<Int>(), list: [ContactInfo] = []
        for touch in touches {
            seen.insert(touch.id)
            step(touch, t)
            list.append(ContactInfo(touch: touch, active: touch.id == activeID, grip: tracks[touch.id]?.grip ?? false,
                                    scrolling: touch.id == activeID && tracks[touch.id]?.armed == true && tracks[touch.id]?.scrolls == true))
        }
        for (id, track) in tracks.sorted(by: { $0.key < $1.key }) where !seen.contains(id) {
            tracks[id] = nil
            ended(id, track, t)
        }
        updateRing(t)
        updateTouchHold(t)
        contacts = list
        return flush()
    }

    /// `native`: el botón que ha decidido macOS; solo cuenta en Ratón si no se ve ningún dedo.
    public func buttonDown(time t: Double, native: MouseButton = .left) -> (pass: Bool, actions: [Action]) {
        guard press == nil else { return (press!.kind == .native, []) }
        buttonPressed = true; swallowUp = false
        endTapDrag()
        if touchMenu != nil { touchMenu = nil; menu = nil }
        for k in tracks.keys { tracks[k]!.pair = nil; tracks[k]!.tapDrag = false } // apretar anula los gestos de toque
        ring = nil; lifted = [:]
        // Quién aprieta: el que movía el cursor; si no, el contacto más grande fuera de la franja
        // y, a igualdad, el más bajo (el pulgar). La forma no cuenta: al apretar se ensancha.
        let inside = tracks.filter { !$0.value.edge }
        let id = activeID ?? (inside.isEmpty ? tracks : inside).max { a, b in
            abs(a.value.size - b.value.size) > 0.25 ? a.value.size < b.value.size : a.value.pos.y > b.value.pos.y }?.key
        let pos = id.flatMap { tracks[$0]?.pos }
        // Derecho solo si todos los dedos (sin contar los de agarre) están en la zona: con uno
        // apoyado fuera es izquierdo, igual que en macOS.
        let fingers = tracks.values.filter { !$0.grip }.map(\.pos)
        let judged = fingers.isEmpty ? [pos].compactMap { $0 } : fingers
        let secondary = judged.isEmpty ? mode == .raton && native == .right && settings.secondary != .off
            : judged.allSatisfy { settings.inSecondary($0.x, width: width) }
        let holds = spot == .repeatKey || spot == .handle   // teclado: apretar es mantener la tecla o arrastrar
        let button: MouseButton = secondary && !holds ? .right : .left
        let center = CGRect(x: width / 2 - 15, y: 28, width: 30, height: 35)
        var p = Press(t0: t, contact: id, button: button, center: pos.map(center.contains) ?? false,
                      clicks: nextClickCount(t, button), anchors: tracks.mapValues(\.pos))
        for (k, v) in tracks.sorted(by: { $0.key < $1.key }) { log?("  apoyado al apretar: \(describe(k, v, t))") }
        for k in tracks.keys { tracks[k]!.clicked = true }
        disarm()
        note("Clic físico abajo, \(button == .left ? "izquierdo" : "derecho") (macOS: \(native == .left ? "izquierdo" : "derecho")), \(p.clicks) seguidos, dedos \(fingers.count) + agarre \(tracks.count - fingers.count), pulgar \(pos.map { String(format: "(%.0f,%.0f)", $0.x, $0.y) } ?? "?")")
        switch mode {
        case .raton:
            // El segundo clic de un doble clic pasa al momento: si no, abriría el menú al seleccionar.
            if p.center, p.clicks == 1, !holds { p.held = true } else { p.kind = .native }
        case .mando:
            // Doble clic: la palabra se selecciona al instante y al deslizar se extiende. El primero
            // puede ser un toque si el apretón llega enseguida.
            if holds || button == .left && p.clicks >= 2 && (lastClickPhysical || t - lastClickT < Self.tapThenPress) {
                p.double = true; p.sent = true; out.append(.down(button, clicks: p.clicks))
            }
        case .presentacion, .multimedia: break
        }
        press = p
        return (p.kind == .native, flush())
    }

    public func buttonUp(time t: Double) -> (pass: Bool, actions: [Action]) {
        if swallowUp { swallowUp = false; buttonPressed = false; return (false, []) }
        guard let p = press else { buttonPressed = false; return (mode == .raton, []) }
        let ringShown = ring != nil, position = menu
        press = nil; buttonPressed = false; ring = nil; menu = nil
        disarm()
        note(String(format: "Clic físico arriba, %.0f ms, %@", (t - p.t0) * 1000, "\(p.kind)"))
        var pass = false
        switch p.kind {
        case .native:
            pass = true
            if p.sensor > 6 { lastClickT = -10 } else { click(t, p.clicks, p.button, physical: true) }
        case .dead: break
        case .gesture where mode == .multimedia:
            if !p.fired { out.append(.perform(.playPause)) }
        case .gesture: // resbaló sin llegar a ser un gesto: era un clic
            click(t, p.clicks, p.button, physical: true)
            out.append(.down(p.button, clicks: p.clicks)); out.append(.up(p.button, clicks: p.clicks))
        case .drag:
            out.append(.up(p.button, clicks: p.clicks))
            lastClickT = -10
        case .menu:
            apply(position)
        case .waiting:
            if ringShown { note("Anillo a medias: nada") }
            else if p.held { click(t, p.clicks, p.button, physical: true); out.append(.nativeClick) }
            else if mode == .multimedia { out.append(.perform(.playPause)) }
            else if mode == .mando {
                click(t, p.clicks, p.button, physical: true)
                if !p.sent { out.append(.down(p.button, clicks: p.clicks)) }
                out.append(.up(p.button, clicks: p.clicks))
            }
        }
        return (pass, flush())
    }

    public func sensorMoved(distance: Double, time t: Double) -> (pass: Bool, actions: [Action]) {
        lastSensorT = t
        if t - deskStart > Self.deskWindow { deskStart = t; deskSum = 0 }
        deskSum += distance
        if deskSum >= Self.deskPoints {
            if t >= deskUntil, mode != .raton { log?("Ratón moviéndose: los dedos no mueven nada") }
            deskUntil = t + Self.deskHold
        }
        guard mode == .raton else { return (false, []) }
        travelSinceClick += distance
        press?.sensor += distance
        // Arrastre normal sobre la mesa: se devuelve el clic en cuanto el ratón se mueve.
        if let p = press, p.held, p.kind == .waiting, p.sensor > 6 { releaseHeld() }
        return (press?.held != true, flush())
    }

    public func setMode(_ new: Mode) -> [Action] {
        cancel()
        if new != mode { change(to: new) } else { disarm() }
        return flush().filter { if case .modeChanged = $0 { return false }; return true }
    }

    /// Desconexión del ratón: nada puede quedar pulsado.
    public func reset() -> [Action] {
        cancel()
        swallowUp = false; buttonPressed = false
        tracks = [:]; activeID = nil; contacts = []; lastTap = nil; lifted = [:]
        return flush()
    }

    /// Puntos de pantalla por mm según la velocidad del dedo (mm/s).
    public static func gain(speed: Double, _ s: Settings) -> Double {
        let k = min(max((speed - 30) / 150, 0), 1)
        return s.slow + max(s.fast - s.slow, 0) * pow(k, 1.1)
    }

    // MARK: Interno

    private func describe(_ id: Int, _ tr: Track, _ t: Double) -> String {
        String(format: "[id %d, nace (%.0f,%.0f), ahora (%.0f,%.0f), %.2f s, presión %.1f%@]", id, tr.start.x, tr.start.y, tr.pos.x, tr.pos.y, t - tr.startT, tr.size, tr.grip ? ", agarre" : "")
    }
    private func flush() -> [Action] { defer { out = [] }; return out }
    private func note(_ s: String) { lastEvent = s; log?(s) }
    private func disarm() { for k in tracks.keys { tracks[k]!.armed = false; tracks[k]!.anchor = tracks[k]!.pos } }
    private func change(to new: Mode) {
        mode = new; activeID = nil; disarm()
        note("Modo \(new.rawValue)")
        out.append(.modeChanged(new))
    }
    private func cancel() {
        endTapDrag()
        if let p = press {
            if p.sent || p.kind == .drag { out.append(.up(p.button, clicks: p.clicks)) }
            if p.kind != .native { swallowUp = true }
        }
        press = nil; ring = nil; menu = nil; touchMenu = nil
    }
    private func nextClickCount(_ t: Double, _ button: MouseButton) -> Int {
        t - lastClickT < settings.doubleClick && travelSinceClick < 6 && button == lastClickButton ? clickCount + 1 : 1
    }
    private func click(_ t: Double, _ count: Int, _ button: MouseButton, physical: Bool) {
        lastClickButton = button; clickCount = count; lastClickT = t; travelSinceClick = 0; lastClickPhysical = physical
    }

    private func move(_ d: CGPoint, speed: Double, drag: MouseButton?, clicks: Int) {
        let g = Self.gain(speed: speed, settings) * settings.pointerSpeed
        let dx = d.x * g, dy = -d.y * g
        travelSinceClick += hypot(dx, dy)
        if traceMoves, let id = activeID {
            log?(String(format: "CURSOR movido %.1f pt por el dedo id %d%@", hypot(dx, dy), id, tracks[id]?.grip == true ? " (agarre)" : ""))
        }
        out.append(.move(dx: dx, dy: dy, drag: drag, clicks: clicks))
    }

    private func step(_ touch: Touch, _ t: Double) {
        let id = touch.id, p = CGPoint(x: touch.x, y: touch.y)
        guard var track = tracks[id] else {
            let edge = p.x < Self.edgeSide || p.x > width - Self.edgeSide || p.y < Self.edgeBottom
            var new = Track(start: p, startT: t, grip: edge || touch.axis >= Self.gripAxis, edge: edge,
                            lateral: p.x < Self.lateral || p.x > width - Self.lateral, clicked: press != nil,
                            pos: p, filtered: p, lastT: t, size: touch.size, slowPos: p, anchor: p, lastMoveT: t,
                            round: touch.axis < Self.gripAxis)
            if press != nil { press!.anchors[id] = p }
            if mode == .mando, press == nil, !new.grip, settings.tapToClick, settings.tapDrag, spot == .normal || spot == .handle,
               let tap = lastTap, t - tap.t < Self.tapDragGap, hypot(p.x - tap.pos.x, p.y - tap.pos.y) < Self.tapDragNear {
                new.tapDrag = true
            }
            tracks[id] = new
            meet(id, t)
            return
        }
        // La forma se decide al nacer: un pulgar que aprieta también se ensancha, pero después.
        if !track.armed, press == nil, t - track.startT < 0.06, touch.axis >= Self.gripAxis { track.grip = true; track.round = false; track.tapDrag = false }
        let dt = max(t - track.lastT, 0.002)
        let raw = CGPoint(x: p.x - track.filtered.x, y: p.y - track.filtered.y)
        track.speed = track.speed * 0.6 + hypot(raw.x, raw.y) / dt * 0.4
        let a = min(1, 0.35 + track.speed / 120) // suaviza el temblor solo cuando va despacio
        let d = CGPoint(x: raw.x * a, y: raw.y * a)
        track.pos = p; track.lastT = t; track.size = touch.size
        track.filtered.x += d.x; track.filtered.y += d.y
        track.maxDistance = max(track.maxDistance, hypot(p.x - track.start.x, p.y - track.start.y))
        let k1 = min(1, dt / 0.25)
        track.slowPos.x += (p.x - track.slowPos.x) * k1; track.slowPos.y += (p.y - track.slowPos.y) * k1
        if hypot(p.x - track.slowPos.x, p.y - track.slowPos.y) > 0.25 { track.lastMoveT = t }
        defer { tracks[id] = track }

        if mode != .raton, t < deskUntil { freeze(id, &track, p); return }
        if press != nil { pressedStep(id, &track, d, dt, t); return }
        if touchMenu != nil { navigateByTouch(id, p); return }
        if let other = track.pair {
            if track.maxDistance < 2.5 { return }     // quietos: toque o menú, el cursor no se mueve
            track.pair = nil; track.moved = true
            tracks[other]?.pair = nil; tracks[other]?.moved = true
        }
        // Sobre Borrar, una flecha o la barra del teclado, un dedo recién apoyado y quieto aprieta.
        if spot == .repeatKey || spot == .handle, mode == .mando, settings.tapToClick, tapDragID == nil, !track.armed, !track.grip,
           !track.noTap, !track.clicked, !track.moved, track.maxDistance < 1.5, t - track.startT > Self.keyHold, t - lastSensorT > 0.3 {
            track.tapDrag = true
        }
        if track.tapDrag { tapDragStep(id, &track, d, t); return }

        // Parado: hay que volver a arrancar, y el temblor de un dedo apoyado no se acumula.
        if track.armed, t - track.lastMoveT > 0.25 { track.armed = false; track.anchor = p }
        if !track.armed {
            let k2 = min(1, dt / 1.5)
            track.anchor.x += (p.x - track.anchor.x) * k2; track.anchor.y += (p.y - track.anchor.y) * k2
            let onDesk = t - lastSensorT < 0.15 // con el ratón moviéndose en la mesa, más exigente
            let need = onDesk || track.lateral ? 3.0 : 0.8
            let ownerBusy = activeID.map { $0 != id && t - (tracks[$0]?.lastMoveT ?? -1) < 0.3 } ?? false
            let secondary = track.lateral && tracks.contains { $0.key != id && !$0.value.grip && !$0.value.lateral }
            // Un trazo decidido por el filo desplaza; un dedo de agarre resbala mucho más despacio.
            if track.grip, track.round, mode == .mando, !ownerBusy, track.speed > 45, inScrollEdge(track.start),
               abs(p.y - track.anchor.y) > 3, abs(p.y - track.anchor.y) > 2 * abs(p.x - track.anchor.x) {
                track.armed = true; track.scrolls = true; activeID = id
            }
            if !track.grip, !ownerBusy, !secondary, hypot(p.x - track.anchor.x, p.y - track.anchor.y) > need {
                track.armed = true; track.slideFrom = track.anchor; track.axis = .none; activeID = id
                track.scrolls = mode == .mando && inScrollEdge(track.start) && abs(p.y - track.anchor.y) > abs(p.x - track.anchor.x)
            }
        }
        guard track.armed, id == activeID else { return }
        switch mode {
        case .raton: break
        case .mando:
            if track.scrolls { scroll(d.y, speed: track.speed) } else { move(d, speed: track.speed, drag: nil, clicks: 0) }
        case .presentacion, .multimedia: swipe(&track)
        }
    }

    /// El ratón se está moviendo: nada de lo que haga este dedo cuenta, ni al pararse el ratón.
    private func freeze(_ id: Int, _ track: inout Track, _ p: CGPoint) {
        track.frozen += hypot(p.x - track.filtered.x, p.y - track.filtered.y); track.wasFrozen = true
        track.armed = false; track.anchor = p; track.filtered = p; track.moved = true
        if id != tapDragID { track.tapDrag = false }
        press?.anchors[id] = p
        if press?.contact == id { press?.origin = p }
        if touchMenu?.id == id { touchMenu?.origin = p }
    }

    private func swipe(_ track: inout Track) {
        let dx = track.pos.x - track.slideFrom.x, dy = track.pos.y - track.slideFrom.y
        if track.axis == .none, hypot(dx, dy) > 2 {
            track.axis = abs(dx) > abs(dy) ? .horizontal : .vertical
            track.volumeAt = track.slideFrom.y
        }
        switch track.axis {
        case .horizontal where !track.slid && abs(dx) > Self.slide: // una vez por deslizamiento
            track.slid = true
            let a: SystemAction
            switch mode {
            case .presentacion: a = dx > 0 ? .nextSlide : .previousSlide
            case .multimedia: a = dx > 0 ? .nextTrack : .previousTrack
            default: return // solo presentación y multimedia deslizan así
            }
            note("\(a)")
            out.append(.perform(a))
        case .vertical where mode == .multimedia: // un paso cada pocos milímetros
            while abs(track.pos.y - track.volumeAt) >= Self.volumeStep {
                let up = track.pos.y > track.volumeAt
                track.volumeAt += up ? Self.volumeStep : -Self.volumeStep
                out.append(.perform(up ? .volumeUp : .volumeDown))
            }
        default: break
        }
    }

    private func inScrollEdge(_ p: CGPoint) -> Bool {
        settings.inScrollEdge(p.x, width: width)
    }
    private func scroll(_ dy: Double, speed: Double) {
        let k = min(max((speed - 20) / 150, 0), 1)
        out.append(.scroll(dy: dy * (4 + 16 * k) * settings.scrollSpeed))
    }

    // Movimiento con el botón físico apretado.
    private func pressedStep(_ id: Int, _ track: inout Track, _ d: CGPoint, _ dt: Double, _ t: Double) {
        let p = track.pos
        switch press!.kind {
        case .waiting:
            guard var from = press!.anchors[id] else { return }
            if t - press!.t0 < 0.06 { from = p } // el primer instante es la báscula del propio clic
            else { // el ancla sigue despacio: apretar mucho rato sin querer moverse no acumula
                let k = min(1, dt / 1.5)
                from.x += (p.x - from.x) * k; from.y += (p.y - from.y) * k
            }
            press!.anchors[id] = from
            if hypot(p.x - from.x, p.y - from.y) > (track.grip ? Self.gripSlop : Self.clickSlop) { pressMoved(id, from) }
        case .drag:
            if press!.contact == nil || tracks[press!.contact!] == nil { press!.contact = id } // pulgar recolocado
            guard id == press!.contact else { return }
            activeID = id
            move(d, speed: track.speed, drag: press!.button, clicks: press!.clicks)
        case .gesture:
            guard id == press!.contact else { return }
            let dx = p.x - press!.origin.x, dy = p.y - press!.origin.y
            guard max(abs(dx), abs(dy)) > Self.gestureSlide else { return }
            if mode == .multimedia { // cada tramo hacia un lado, otro salto
                guard abs(dx) > abs(dy) else { press!.kind = .dead; return }
                note(dx > 0 ? "Avanzar 5 s" : "Retroceder 5 s")
                out.append(.perform(dx > 0 ? .seekForward : .seekBack))
                press!.origin = p; press!.fired = true
                return
            }
            // Igual que en el trackpad: deslizar a la derecha trae el escritorio de la izquierda.
            let a: SystemAction = abs(dx) > abs(dy) ? (dx > 0 ? .spaceLeft : .spaceRight) : (dy > 0 ? settings.pressUp : settings.pressDown).action
            note("\(a)")
            out.append(.perform(a))
            press!.kind = .dead
        case .menu:
            navigate(id, p)
        case .native, .dead: break
        }
    }

    private func pressMoved(_ id: Int, _ from: CGPoint) { // el dedo se ha movido antes de abrir el menú
        ring = nil
        switch mode {
        case .mando:
            press!.contact = id
            if press!.double {
                press!.kind = .drag; activeID = id
                note("Arrastre por palabras, con \(tracks[id].map { describe(id, $0, lastFrameT) } ?? "id \(id)")")
            } else { press!.kind = .gesture; press!.origin = from }
        case .raton: releaseHeld()
        case .multimedia: press!.contact = id; press!.kind = .gesture; press!.origin = from
        case .presentacion: press!.kind = .dead
        }
    }

    private func releaseHeld() { // devuelve el clic retenido y deja el resto al sistema
        ring = nil
        press!.held = false; press!.kind = .native
        out.append(.releaseNative)
    }

    private func updateRing(_ t: Double) {
        guard let p = press, p.kind == .waiting, p.center || mode != .raton, !p.double, let c = p.contact, let track = tracks[c],
              t - p.t0 > Self.ringDelay else { return }
        let progress = (t - p.t0 - Self.ringDelay) / max(settings.hold - Self.ringDelay, 0.05)
        if progress < 1 { ring = progress; return }
        ring = nil; menu = MenuPosition(mode)
        if p.sent { out.append(.up(p.button, clicks: p.clicks)); press!.sent = false }
        press!.kind = .menu; press!.origin = track.pos
        note("Menú abierto")
    }

    private func navigate(_ id: Int, _ p: CGPoint) {
        if id != press!.contact {
            if let c = press!.contact, tracks[c] != nil { return }
            press!.contact = id; press!.origin = p; return
        }
        let dx = p.x - press!.origin.x, dy = p.y - press!.origin.y
        if step(menuBy: dx, dy) { press!.origin = p }
    }
    private func step(menuBy dx: Double, _ dy: Double) -> Bool {
        guard max(abs(dx), abs(dy)) >= Self.menuStep else { return false }
        if abs(dx) > abs(dy) { menu!.move(dx: dx > 0 ? 1 : -1, dy: 0) } else { menu!.move(dx: 0, dy: dy > 0 ? 1 : -1) }
        note("Menú: \(String(describing: menu!.item))")
        return true
    }
    private func apply(_ position: MenuPosition?) {
        switch position?.item {
        case let .mode(m) where m != mode: change(to: m)
        case .guide: out.append(.openGuide)
        case .keyboard: out.append(.toggleKeyboard)
        default: break
        }
    }

    // MARK: Dos dedos y agarre

    /// Al nacer un contacto: ¿es un agarre (muchos a la vez) o el segundo dedo de un gesto?
    private func meet(_ id: Int, _ t: Double) {
        let recent = tracks.filter { $0.key != id && t - $0.value.startT < 0.2 }
        if recent.count >= 2 || t < grabUntil {
            grabUntil = max(grabUntil, t + 0.3)
            for k in Array(recent.keys) + [id] { tracks[k]!.noTap = true; tracks[k]!.pair = nil }
            return
        }
        guard mode != .raton, press == nil, let new = tracks[id], !new.grip, !new.lateral else { return }
        let candidates = tracks.filter { k, v in
            k != id && !v.grip && !v.lateral && !v.noTap && !v.clicked && v.pair == nil && t - v.startT < 0.1
        }
        guard candidates.count == 1, let (other, partner) = candidates.first else { return }
        let apart = hypot(new.pos.x - partner.pos.x, new.pos.y - partner.pos.y)
        guard apart > 8, apart < 40 else { return }
        tracks[id]!.pair = other; tracks[other]!.pair = id
        tracks[other]!.tapDrag = false; tracks[id]!.tapDrag = false
    }

    private func updateTouchHold(_ t: Double) {
        guard press == nil, touchMenu == nil, mode != .raton else { return }
        let pairs = tracks.filter { $0.value.pair.map { tracks[$0] != nil } ?? false }
        guard let (id, track) = pairs.min(by: { $0.key < $1.key }), t - lastSensorT > 0.3 else {
            if ring != nil { ring = nil }
            return
        }
        let age = t - track.startT
        guard age > Self.ringDelay else { return }
        let progress = (age - Self.ringDelay) / max(settings.hold - Self.ringDelay, 0.05)
        if progress < 1 { ring = progress; return }
        ring = nil; menu = MenuPosition(mode)
        touchMenu = (id, track.pos)
        note("Menú abierto con dos dedos")
    }
    private func navigateByTouch(_ id: Int, _ p: CGPoint) {
        guard let current = touchMenu else { return }
        if id != current.id {
            if tracks[current.id] == nil { touchMenu = (id, p) } // se levantó ese dedo: sigue el otro
            return
        }
        if step(menuBy: p.x - current.origin.x, p.y - current.origin.y) { touchMenu = (id, p) }
    }

    /// Levantar un dedo de una pareja. El clic secundario sale cuando ya no queda ninguno.
    private func endedPair(_ id: Int, _ other: Int, _ track: Track, _ t: Double) {
        let good = t - track.startT < 0.35 && track.maxDistance < 2.5 && !track.noTap && !track.clicked && t - lastSensorT > 0.3
        if tracks[other] != nil { lifted[id] = good; return }
        let both = good && (lifted[other] ?? good)
        lifted = [:]
        guard both, mode == .mando, settings.tapToClick, settings.twoFingerSecondary, settings.secondary != .off else { return }
        note("Toque con dos dedos: clic derecho \(describe(id, track, t))")
        out.append(.down(.right, clicks: 1)); out.append(.up(.right, clicks: 1))
    }

    // Tocar y, al volver a apoyar enseguida en el mismo sitio, deslizar (o esperar quieto): aprieta
    // el botón hasta levantar el dedo. Sirve para arrastrar ventanas, iconos o texto. Si se levanta
    // sin moverse es un doble clic. Medido: al arrastrar, el dedo vuelve en 0,06-0,15 s a menos de
    // 3 mm; al tocar y luego mover el cursor tarda 0,18 s o más.
    private func tapDragStep(_ id: Int, _ track: inout Track, _ d: CGPoint, _ t: Double) {
        if tapDragID == id { move(d, speed: track.speed, drag: .left, clicks: 1); return }
        let age = t - track.startT, moved = track.maxDistance > 1.5
        guard moved || age >= 0.25 else { return }
        tapDragID = id; activeID = id
        note("Tocar y mantener: arrastre \(describe(id, track, t))")
        out.append(.down(.left, clicks: 1))
        if moved { move(d, speed: track.speed, drag: .left, clicks: 1) }
    }
    private func endTapDrag() {
        guard tapDragID != nil else { return }
        tapDragID = nil; lastClickT = -10; lastTap = nil
        out.append(.up(.left, clicks: 1))
    }

    private func ended(_ id: Int, _ track: Track, _ t: Double) {
        if id == activeID { activeID = nil }
        if track.wasFrozen, traceMoves {
            log?(String(format: "SENSOR congeló el dedo id %d: %.1f mm sin contar, %.2f s apoyado%@", id, track.frozen, t - track.startT,
                        t - track.startT < 0.25 && track.maxDistance < 2 && !track.grip ? ", era un toque y se ignora" : ""))
        }
        if id == tapDragID { endTapDrag(); return }
        if touchMenu != nil {
            if !tracks.values.contains(where: { !$0.grip }) { // se levantaron todos: aplicar
                let position = menu
                touchMenu = nil; menu = nil
                apply(position)
            }
            return
        }
        if let other = track.pair { endedPair(id, other, track, t); return }
        if tracks.values.allSatisfy({ $0.pair == nil }) { ring = press == nil ? nil : ring }
        let duration = t - track.startT
        guard mode != .raton, mode != .presentacion, settings.tapToClick, duration < 0.25, duration > 0.02,
              track.maxDistance < 2, press == nil, !track.clicked, !track.grip, !track.noTap, !track.moved else { return }
        if t - lastSensorT < 0.3 || (track.lateral && track.size < 0.8) { note("Toque ignorado \(describe(id, track, t))"); return }
        if mode == .multimedia { note("Toque: play/pausa"); out.append(.perform(.playPause)); return }
        note("Toque: clic \(describe(id, track, t))")
        let count = nextClickCount(t, .left)
        click(t, count, .left, physical: false)
        lastTap = (t, track.pos)
        out.append(.down(.left, clicks: count)); out.append(.up(.left, clicks: count))
    }
}
