import GestureCore

/// Alimenta el motor con fotogramas a 90 Hz, como el ratón real.
final class Sim {
    typealias P = (Double, Double)
    let engine = GestureEngine()
    var clock = 100.0
    var out: [Action] = []
    var passed: [Bool] = []

    init(_ mode: Mode) { _ = engine.setMode(mode) }

    /// `at(i)` da los contactos del fotograma i; `press` marca cuándo se aprieta y se suelta.
    @discardableResult
    func run(_ n: Int, press: ClosedRange<Int>? = nil, sensor: Bool = false,
             axis: [Int: Double] = [:], size: Double = 1.2, lift: Bool = true,
             _ at: (Int) -> [Int: P] = { _ in [:] }) -> Sim {
        for i in 0...n {
            clock += 1.0 / 90
            if sensor { out += engine.sensorMoved(distance: 2, time: clock).actions }
            let touches = (lift && i == n) ? [:] : at(i)
            out += engine.frame(touches.sorted { $0.key < $1.key }.map {
                Touch(id: $0.key, x: $0.value.0, y: $0.value.1, size: size, axis: axis[$0.key] ?? 9.5) }, time: clock)
            if i == press?.lowerBound { let r = engine.buttonDown(time: clock); passed.append(r.pass); out += r.actions }
            if i == press?.upperBound { let r = engine.buttonUp(time: clock); passed.append(r.pass); out += r.actions }
        }
        return self
    }
    func wait(_ seconds: Double) { clock += seconds }

    var moves: [(dx: Double, dy: Double, drag: MouseButton?, clicks: Int)] {
        out.compactMap { if case let .move(x, y, d, c) = $0 { return (x, y, d, c) }; return nil }
    }
    /// Todo lo que no es movimiento.
    var events: [Action] { out.filter { if case .move = $0 { return false }; if case .scroll = $0 { return false }; return true } }
    var travel: Double { moves.reduce(0) { $0 + ($1.dx * $1.dx + $1.dy * $1.dy).squareRoot() } }
    var scrolled: Double { out.reduce(0) { if case let .scroll(dy) = $1 { return $0 + dy }; return $0 } }
}

/// Trayecto del contacto 1 por puntos (fotograma, x, y), interpolado.
func path(_ points: [(Int, Double, Double)]) -> (Int) -> [Int: Sim.P] {
    { i in
        guard let k = points.lastIndex(where: { $0.0 <= i }) else { return [1: (points[0].1, points[0].2)] }
        guard k + 1 < points.count else { return [1: (points[k].1, points[k].2)] }
        let (a, b) = (points[k], points[k + 1]), f = Double(i - a.0) / Double(b.0 - a.0)
        return [1: (a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f)]
    }
}
func still(_ x: Double, _ y: Double) -> (Int) -> [Int: Sim.P] { { _ in [1: (x, y)] } }
func wob(_ i: Int, _ a: Double) -> Double { a * (Double(i) / 9).truncatingRemainder(dividingBy: 2) - a }
