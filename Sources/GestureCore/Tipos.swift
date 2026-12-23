import Foundation

public enum Mode: String, CaseIterable, Sendable {
    case raton = "Ratón", mando = "Mando", presentacion = "Presentación", multimedia = "Multimedia"
}

/// Un contacto sobre la superficie, en milímetros desde la esquina inferior izquierda.
public struct Touch: Equatable, Sendable {
    public var id: Int
    public var x, y: Double
    public var size: Double  // presión aproximada del contacto
    public var axis: Double  // eje mayor de la elipse: alto = dedo tumbado o palma
    public init(id: Int, x: Double, y: Double, size: Double = 1.2, axis: Double = 9.5) {
        self.id = id; self.x = x; self.y = y; self.size = size; self.axis = axis
    }
}

public enum MouseButton: Equatable, Sendable { case left, right }

public enum SystemAction: String, Equatable, Sendable {
    case spaceLeft, spaceRight, missionControl, showDesktop, nextSlide, previousSlide
    case playPause, previousTrack, nextTrack, volumeUp, volumeDown
    case appExpose, seekBack, seekForward
}

/// Lo que la app debe hacer. El motor nunca toca el sistema.
public enum Action: Equatable, Sendable {
    case move(dx: Double, dy: Double, drag: MouseButton?, clicks: Int) // puntos de pantalla, y hacia abajo
    case down(MouseButton, clicks: Int)
    case up(MouseButton, clicks: Int)
    case scroll(dy: Double)   // puntos; positivo = el dedo sube
    case perform(SystemAction)
    case modeChanged(Mode)
    case openGuide
    case toggleKeyboard
    case releaseNative        // modo Ratón: emitir el "apretar" retenido
    case nativeClick          // modo Ratón: emitir el clic retenido completo
}

/// Lo que se puede asignar a apretar y deslizar arriba o abajo en Mando.
public enum PressSwipe: String, CaseIterable, Sendable {
    case missionControl, appExpose, showDesktop
    var action: SystemAction {
        switch self { case .missionControl: .missionControl; case .appExpose: .appExpose; case .showDesktop: .showDesktop }
    }
}

public enum Side: String, CaseIterable, Sendable {
    case right, left, both, off
    /// Tramos del ancho (0...1) que ocupa una zona de este lado. Los dos lados nunca se pisan.
    public func zones(_ part: Double) -> [ClosedRange<Double>] {
        let half = min(part, 0.5)
        switch self {
        case .right: return [(1 - part)...1]
        case .left: return [0...part]
        case .both: return [0...half, (1 - half)...1]
        case .off: return []
        }
    }
}

public struct Settings: Equatable, Sendable {
    public var slow = 6.0, fast = 160.0   // puntos de pantalla por mm de pulgar
    public var hold = 0.7                 // segundos para abrir el menú
    public var secondary = Side.right
    public var secondaryWidth = 0.3       // fracción del ancho que ocupa la zona secundaria
    public var twoFingerSecondary = true  // toque con dos dedos (además, "desactivado" lo apaga)
    public var pressUp = PressSwipe.missionControl, pressDown = PressSwipe.showDesktop
    public var scrollEdge = Side.right      // zona para deslizar; no depende del lado del clic derecho
    public var scrollEdgeWidth = 0.2        // fracción del ancho desde donde se desplaza
    public var pointerSpeed = 1.0, scrollSpeed = 1.0
    public var tapToClick = true, tapDrag = true
    public var doubleClick = 0.5          // segundos
    public init() {}

    /// ¿Cae esta posición en la zona de clic derecho? ¿Y en la de desplazar?
    public func inSecondary(_ x: Double, width: Double) -> Bool { Self.inside(x, width, secondary, secondaryWidth) }
    public func inScrollEdge(_ x: Double, width: Double) -> Bool { Self.inside(x, width, scrollEdge, scrollEdgeWidth) }
    private static func inside(_ x: Double, _ width: Double, _ side: Side, _ part: Double) -> Bool {
        side.zones(part).contains { $0.lowerBound == 0 ? x < width * $0.upperBound : x > width * $0.lowerBound }
    }
}

public enum MenuItem: Equatable, Sendable { case mode(Mode), guide, keyboard }

public struct MenuPosition: Equatable, Sendable {
    public static let rows: [[MenuItem]] = [ // de arriba abajo
        [.mode(.multimedia)],
        [.mode(.raton), .mode(.mando), .guide],
        [.mode(.presentacion), .keyboard],
    ]
    public var row = 1, column = 0
    public var item: MenuItem? { Self.rows[row].indices.contains(column) ? Self.rows[row][column] : nil }
    public init(_ mode: Mode) {
        for (r, items) in Self.rows.enumerated() { if let c = items.firstIndex(of: .mode(mode)) { row = r; column = c } }
    }
    public mutating func move(dx: Int, dy: Int) { // dy positivo: hacia arriba
        if dy != 0 {
            let r = min(max(row - dy, 0), Self.rows.count - 1)
            if r != row { row = r; column = (Self.rows[r].count - 1) / 2 } // al cambiar de fila se cae en su centro
        } else { column = min(max(column + dx, 0), Self.rows[row].count - 1) }
    }
}

public struct ContactInfo: Equatable, Sendable {
    public var touch: Touch
    public var active, grip, scrolling: Bool
    public init(touch: Touch, active: Bool, grip: Bool, scrolling: Bool) {
        self.touch = touch; self.active = active; self.grip = grip; self.scrolling = scrolling
    }
}
