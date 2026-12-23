import AppKit
import GestureCore
import SwiftUI

/// Maneras de impedir que un movimiento del sensor llegue al cursor.
enum SensorBlock: String {
    case none = "sin bloquear"
    case drop = "descartar el evento"     // lo que hacía la app hasta ahora
    case rewrite = "reescribir la posición"
    case warp = "devolver el cursor"
    case detach = "desacoplar el cursor"

    /// Aplica el bloqueo a un evento de movimiento. Devuelve false para descartarlo.
    func apply(_ event: CGEvent, anchor: CGPoint) -> Bool {
        switch self {
        case .none: return true
        case .drop: return false
        case .rewrite:
            event.type = .mouseMoved
            event.location = anchor
            event.setIntegerValueField(.mouseEventDeltaX, value: 0)
            event.setIntegerValueField(.mouseEventDeltaY, value: 0)
            return true
        case .warp:
            CGWarpMouseCursorPosition(anchor)
            CGAssociateMouseAndMouseCursorPosition(1) // evita la pausa que deja el salto
            return false
        case .detach:
            CGAssociateMouseAndMouseCursorPosition(0)
            return false
        }
    }

    /// Sin esto, desacoplar solo funciona con la app en primer plano.
    static func allowBackgroundCursorControl() {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_NOW), let c = dlsym(h, "_CGSDefaultConnection"), let s = dlsym(h, "CGSSetConnectionProperty") else { return }
        let connection = unsafeBitCast(c, to: Connection.self)()
        _ = unsafeBitCast(s, to: SetProperty.self)(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

private func cursorNow() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }
private func uptime() -> Double { ProcessInfo.processInfo.systemUptime }

/// Prueba guiada: el usuario mueve el ratón y se mide cuánto se mueve el cursor con cada bloqueo.
final class SensorTest: ObservableObject, @unchecked Sendable {
    static let shared = SensorTest()
    struct Phase { var block: SensorBlock, click: Bool }
    static let phases: [Phase] = [.none, .drop, .rewrite, .warp, .detach].map { Phase(block: $0, click: false) }
        + [.drop, .rewrite, .warp, .detach].map { Phase(block: $0, click: true) }

    private struct Stats {
        var events = 0, sensor = 0.0, others = 0, downs = 0
        var path = 0.0, far = 0.0
        var finger = 0, grip = 0, frames = 0
    }
    private let lock = NSLock()
    private var index: Int?
    private var anchor = CGPoint.zero, last = CGPoint.zero
    private var stats = Stats(), report: [String] = []
    private var lastSensor = -10.0, lastOther = -10.0
    private var timer: DispatchSourceTimer?
    private var run = 0 // cambia al abortar, para cancelar lo programado

    @Published var message = "Coge el ratón por los lados, sin tocar la parte de arriba,\ny muévelo en círculos sobre la mesa sin parar."
    @Published var running = false

    var active: Bool { lock.lock(); defer { lock.unlock() }; return index != nil }

    private func say(_ text: String, beep: Bool = true) {
        DispatchQueue.main.async { self.message = text; if beep { NSSound.beep() } }
    }
    private func later(_ seconds: Double, _ run: Int, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if run == self.run { block() } }
    }

    @MainActor func start(seconds: Double = 4, lead: Double = 6) {
        guard !running else { return }
        Controller.shared.setMode(.raton, why: "prueba del sensor")
        SensorBlock.allowBackgroundCursorControl()
        running = true; run += 1; report = []
        let token = run
        log("PRUEBA empieza")
        say("Prepárate: coge el ratón por los lados.\nCuando pite, muévelo en círculos sin tocar arriba.", beep: false)
        for (i, phase) in Self.phases.enumerated() {
            later(lead + Double(i) * seconds, token) { self.begin(i, phase) }
        }
        later(lead + Double(Self.phases.count) * seconds, token) { self.finish("Terminada") }
    }

    private func begin(_ i: Int, _ phase: Phase) {
        lock.lock()
        summarize()
        index = i; anchor = cursorNow(); last = anchor; stats = Stats()
        lock.unlock()
        CGAssociateMouseAndMouseCursorPosition(phase.block == .detach ? 0 : 1)
        log("PRUEBA fase \(i + 1): \(phase.block.rawValue)\(phase.click ? ", con el clic pulsado" : "")")
        let what = phase.click ? "MANTÉN EL CLIC APRETADO y sigue moviendo." : "Mueve el ratón SIN TOCAR la parte de arriba."
        say("\(what)\n\n\(i + 1) de \(Self.phases.count)", beep: i == 0 || phase.click != Self.phases[i - 1].click)
        if timer == nil {
            let t = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
            t.schedule(deadline: .now(), repeating: .milliseconds(4))
            t.setEventHandler { [weak self] in self?.sample() }
            t.resume(); timer = t
        }
    }

    /// Resumen de la fase que acaba. Se llama con el cerrojo cogido.
    private func summarize() {
        guard let i = index else { return }
        let p = Self.phases[i], s = stats
        let line = String(format: "PRUEBA resultado %d | %@%@ | eventos del sensor %d (%.0f pt) | cursor: recorrido %.0f pt, lejos %.0f pt | clics %d | otros %d | fotogramas con dedos %d, con agarre %d, total %d",
                          i + 1, p.block.rawValue, p.click ? " + clic" : "", s.events, s.sensor, s.path, s.far, s.downs, s.others, s.finger, s.grip, s.frames)
        report.append(line); log(line)
    }

    private func sample() {
        lock.lock(); defer { lock.unlock() }
        guard index != nil else { return }
        let p = cursorNow(), d = hypot(p.x - last.x, p.y - last.y)
        guard d > 0 else { return }
        let now = uptime()
        let origin = now - lastSensor < 0.05 ? "SENSOR" : now - lastOther < 0.05 ? "otro dispositivo" : "desconocido"
        log(String(format: "PRUEBA cursor (%.0f,%.0f) movido %.1f pt por %@", p.x, p.y, d, origin))
        stats.path += d; stats.far = max(stats.far, hypot(p.x - anchor.x, p.y - anchor.y)); last = p
    }

    /// Eventos vistos por el tap durante la prueba. Devuelve false para descartarlos.
    func filter(_ type: CGEventType, _ event: CGEvent, fromMagicMouse: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let i = index else { return true }
        let isMove = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type)
        let block = Self.phases[i].block
        guard fromMagicMouse else {
            if isMove {
                lastOther = uptime(); stats.others += 1
                if block == .detach { CGAssociateMouseAndMouseCursorPosition(1) } // el trackpad sigue
            }
            return true
        }
        guard isMove else {
            if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) { stats.downs += 1 }
            return block == .none // los clics no llegan a ningún sitio durante la prueba
        }
        lastSensor = uptime(); stats.events += 1
        stats.sensor += hypot(event.getDoubleValueField(.mouseEventDeltaX), event.getDoubleValueField(.mouseEventDeltaY))
        return block.apply(event, anchor: anchor)
    }

    func touches(_ list: [Touch]) {
        lock.lock(); defer { lock.unlock() }
        guard index != nil, !list.isEmpty else { return }
        stats.frames += 1
        if list.contains(where: { $0.axis >= 12 }) { stats.grip += 1 }
        if list.contains(where: { $0.axis < 12 }) { stats.finger += 1 }
    }

    @MainActor func finish(_ why: String) {
        guard running else { return }
        run += 1
        lock.lock(); summarize(); index = nil; timer?.cancel(); timer = nil; lock.unlock()
        CGAssociateMouseAndMouseCursorPosition(1)
        running = false
        log("PRUEBA \(why.lowercased())"); log.flush()
        say("\(why). Ya puedes soltar el ratón.\nEl resultado queda en el registro.")
    }
}

struct SensorTestView: View {
    @ObservedObject var test = SensorTest.shared
    var close: () -> Void
    var body: some View {
        VStack(spacing: 22) {
            Text("Prueba del sensor").font(.system(size: 24, weight: .bold))
            Text(test.message).font(.system(size: 22)).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 150)
            Text("Dura unos 45 segundos. Durante la prueba los clics del Magic Mouse no hacen nada.\n⌃⌥⌘M la corta.")
                .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button("Empezar") { test.start() }.buttonStyle(BigButtonStyle(selected: true)).disabled(test.running)
                Button("Cerrar") { test.finish("Cortada"); close() }.buttonStyle(BigButtonStyle())
            }
        }
        .padding(28)
        .frame(width: 620)
    }
}

/// Fuera de la prueba: anota cada movimiento del cursor que no haya hecho la app, con su origen.
final class CursorWatch: @unchecked Sendable {
    static let shared = CursorWatch()
    private var timer: DispatchSourceTimer?
    private var last = CGPoint.zero

    func set(active: Bool) { // siempre desde el hilo principal
        if active == (timer != nil) { return }
        guard active else { timer?.cancel(); timer = nil; return }
        last = cursorNow()
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        t.schedule(deadline: .now(), repeating: .milliseconds(8))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let p = cursorNow(), d = hypot(p.x - self.last.x, p.y - self.last.y)
            self.last = p
            if d > 0, let origin = Controller.shared.foreignOrigin(p) {
                log(String(format: "CURSOR (%.0f,%.0f) movido %.1f pt por %@", p.x, p.y, d, origin))
            }
        }
        t.resume(); timer = t
    }
}
