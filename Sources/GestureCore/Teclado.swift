import CoreGraphics

/// Dónde está el cursor respecto al teclado virtual: cambia lo que significa tocar.
public enum PointerSpot: Equatable, Sendable {
    case normal      // fuera del teclado: todo como siempre
    case key         // tocar es pulsar; dos toques seguidos son dos pulsaciones, no un arrastre
    case repeatKey   // además, mantener el dedo o el clic deja la tecla apretada
    case handle      // barra para mover y esquina para cambiar de tamaño
}

public enum Modifier: String, CaseIterable, Sendable { case shift, control, option, command }
public enum SpecialKey: String, CaseIterable, Sendable { case delete, enter, tab, escape, left, right, up, down }

/// Una pulsación ya resuelta: texto tal cual o una tecla, con sus modificadores.
public struct Stroke: Equatable, Sendable {
    public enum What: Equatable, Sendable { case text(String), key(SpecialKey) }
    public var what: What, modifiers: Set<Modifier>
    public init(_ what: What, _ modifiers: Set<Modifier> = []) { self.what = what; self.modifiers = modifiers }
}

/// Teclado español en dos capas. Solo estado y geometría: ni dibuja ni escribe.
public struct Keyboard: Equatable, Sendable {
    public enum Layer: Sendable { case letters, symbols }
    public enum KeyAction: Equatable, Sendable {
        case text(String, String)     // normal y con Mayús
        case special(SpecialKey), modifier(Modifier), capsLock, accent, layer
    }
    public struct Key: Equatable, Sendable {
        public let id: String, action: KeyAction, width: Double
        public var repeats: Bool {
            if case let .special(k) = action { return [.delete, .left, .right, .up, .down].contains(k) }
            return false
        }
    }
    public struct Cell: Sendable { public let key: Key, frame: CGRect }

    public private(set) var layer: Layer
    public private(set) var caps = false
    public private(set) var held: Set<Modifier> = []
    public private(set) var accent: String?          // ´ o ¨ a la espera de su vocal
    public init(layer: Layer = .letters) { self.layer = layer }

    // MARK: Distribución

    public static let units = 13.0                    // ancho de cada fila, en teclas
    public var rows: [[Key]] { layer == .letters ? Self.letters : Self.symbols }
    public var keys: [Key] { rows.flatMap { $0 } }

    private static func chars(_ s: String, shifted: [Character: String] = [:]) -> [Key] {
        s.map { Key(id: String($0), action: .text(String($0), shifted[$0] ?? String($0).uppercased()), width: 1) }
    }
    private static func signs(_ s: String) -> [Key] { s.map { Key(id: String($0), action: .text(String($0), String($0)), width: 1) } }
    private static func special(_ k: SpecialKey, _ width: Double) -> Key { Key(id: k.rawValue, action: .special(k), width: width) }
    private static func modifier(_ m: Modifier) -> Key { Key(id: m.rawValue, action: .modifier(m), width: 1.25) }
    private static let capsKey = Key(id: "caps", action: .capsLock, width: 1.75)
    private static let bottom: [Key] = [Key(id: "layer", action: .layer, width: 1.25), modifier(.control), modifier(.option), modifier(.command),
                                        Key(id: "space", action: .text(" ", " "), width: 4),
                                        special(.left, 1), special(.up, 1), special(.down, 1), special(.right, 1)]
    private static let letters: [[Key]] = [
        signs("¿?¡!\"'()@-_/+"),
        [special(.escape, 1.25)] + chars("qwertyuiop") + [special(.delete, 1.75)],
        [special(.tab, 1.25)] + chars("asdfghjklñ") + [special(.enter, 1.75)],
        [modifier(.shift)] + chars("zxcvbnm") + [Key(id: "accent", action: .accent, width: 1)] + chars(",.", shifted: [",": ";", ".": ":"]) + [capsKey],
        bottom,
    ]
    private static let symbols: [[Key]] = [
        signs("1234567890.,-"),
        [special(.escape, 1.25)] + signs("@#€$%&/*+=") + [special(.delete, 1.75)],
        [special(.tab, 1.25)] + signs("()[]{}<>\\|") + [special(.enter, 1.75)],
        [modifier(.shift)] + signs("~^`·ºª«»_") + chars("ç") + [capsKey],
        bottom,
    ]

    /// Celdas contiguas (y hacia abajo): entre dos teclas no queda hueco donde perder un toque.
    public func cells(in area: CGRect) -> [Cell] {
        let h = area.height / CGFloat(rows.count), u = area.width / Self.units
        return rows.enumerated().flatMap { r, row -> [Cell] in
            var x = 0.0
            return row.map { key in
                defer { x += key.width }
                return Cell(key: key, frame: CGRect(x: area.minX + x * u, y: area.minY + CGFloat(r) * h, width: key.width * u, height: h))
            }
        }
    }
    public func key(at p: CGPoint, in area: CGRect) -> Key? { cells(in: area).first { $0.frame.contains(p) }?.key }

    public static let minimum = CGSize(width: 620, height: 280)
    /// Tamaño y sitio válidos para la ventana: entera dentro de la pantalla.
    public static func fit(_ f: CGRect, in screen: CGRect) -> CGRect {
        let w = min(max(f.width, minimum.width), screen.width), h = min(max(f.height, minimum.height), screen.height)
        return CGRect(x: min(max(f.minX, screen.minX), screen.maxX - w), y: min(max(f.minY, screen.minY), screen.maxY - h), width: w, height: h)
    }

    // MARK: Estado

    private var upper: Bool { caps || held.contains(.shift) }

    public func isOn(_ key: Key) -> Bool {
        switch key.action {
        case let .modifier(m): held.contains(m)
        case .capsLock: caps
        case .accent: accent != nil
        default: false
        }
    }
    public func label(_ key: Key) -> String {
        switch key.action {
        case let .text(a, b): isLetter(a) ? (upper ? b : a) : (held.contains(.shift) ? b : a)
        case .accent: accent ?? (held.contains(.shift) ? "¨" : "´")
        case .layer: layer == .letters ? "123" : "abc"
        default: key.id
        }
    }
    private func isLetter(_ s: String) -> Bool { s.first?.isLetter == true && s != "º" && s != "ª" }

    public mutating func press(_ key: Key) -> [Stroke] {
        switch key.action {
        case let .modifier(m): if held.remove(m) == nil { held.insert(m) }
        case .capsLock: caps.toggle()
        case .layer: layer = layer == .letters ? .symbols : .letters
        case .accent:
            let new = held.contains(.shift) ? "¨" : "´"
            accent = accent == new ? nil : new
            held.remove(.shift)
        case let .special(k):
            defer { held = []; accent = nil }
            if k == .delete, accent != nil { return [] } // solo quita la tilde pendiente
            return [Stroke(.key(k), held)]
        case let .text(a, _):
            defer { held = []; accent = nil }
            if !held.isDisjoint(with: [.command, .control, .option]) { return [Stroke(.text(a), held)] } // atajo
            let s = label(key)
            guard let accent else { return [Stroke(.text(s))] }
            if s == " " { return [Stroke(.text(accent))] }
            if let joined = Self.accented[accent + s] { return [Stroke(.text(joined))] }
            return [Stroke(.text(accent)), Stroke(.text(s))]
        }
        return []
    }
    private static let accented: [String: String] = {
        var map: [String: String] = [:]
        for (mark, plain, marked) in [("´", "aeiouAEIOU", "áéíóúÁÉÍÓÚ"), ("¨", "aeiouAEIOU", "äëïöüÄËÏÖÜ")] {
            for (p, m) in zip(plain, marked) { map[mark + String(p)] = String(m) }
        }
        return map
    }()
}
