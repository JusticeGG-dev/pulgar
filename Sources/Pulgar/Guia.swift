import GestureCore
import SwiftUI

/// Una mano enseñando el gesto sobre el ratón, en bucle. Azul lleno: dedo apoyado; ratón
/// relleno con «CLIC»: botón apretado.
struct Glyph: View {
    enum Kind { case tap, double, hold, tapDrag, left, right, up, down, horizontal, edge, doubleDrag, move }
    var kind: Kind
    var fingers = 1
    var click = false          // apretando el clic físico
    var edge = Side.right      // zona que se enseña: la de deslizar, o la del clic derecho si `right`
    var edgeWidth = 0.2, right = false
    var result = ""            // símbolo de lo que pasa
    @Environment(\.glyphTime) private var fixed

    struct Pose { var x = 0.0, y = 0.0, touching = false, pressed = false, ring = 0.0, done = false }
    static let period = 2.8

    /// Centro de la zona, de -1 (izquierda) a 1 (derecha). Con los dos lados el dedo enseña el derecho.
    private var zoneX: Double { (edge == .left ? -1 : 1) * min((1 - edgeWidth) / 0.9, 0.9) }

    /// Dónde está el dedo en cada instante del bucle.
    func pose(_ t: Double) -> Pose {
        func on(_ a: Double, _ b: Double) -> Bool { t >= a && t < b }
        func go(_ a: Double, _ b: Double) -> Double { let k = min(max((t - a) / (b - a), 0), 1); return k * k * (3 - 2 * k) }
        var p = Pose()
        switch kind {
        case .tap: p.touching = on(0.6, right ? 1.4 : 0.85); p.done = t > 0.85; if right { p.x = zoneX }
        case .double: p.touching = on(0.5, 0.7) || on(0.95, 1.15); p.done = t > 1.15
        case .hold: p.touching = on(0.4, 2.0); p.ring = go(0.7, 1.7); p.done = t > 1.7
        case .tapDrag, .doubleDrag:
            p.touching = on(0.3, 0.5) || on(0.75, 2.2); p.x = -0.5 + go(0.95, 2.0); p.done = t > 0.95
        case .left: p.touching = on(0.4, 1.6); p.x = 0.5 - go(0.6, 1.4); p.done = t > 1.2
        case .right: p.touching = on(0.4, 1.6); p.x = -0.5 + go(0.6, 1.4); p.done = t > 1.2
        case .up: p.touching = on(0.4, 1.6); p.y = 0.5 - go(0.6, 1.4); p.done = t > 1.2
        case .down: p.touching = on(0.4, 1.6); p.y = -0.5 + go(0.6, 1.4); p.done = t > 1.2
        case .horizontal: p.touching = on(0.2, 2.5); p.x = -0.5 + go(0.4, 1.2) - go(1.5, 2.3); p.done = t > 0.8
        case .edge: p.touching = on(0.2, 2.5); p.x = zoneX; p.y = 0.5 - go(0.4, 1.2) + go(1.5, 2.3); p.done = true
        case .move:
            p.touching = on(0.2, 2.6); let a = 2 * Double.pi * go(0.3, 2.5); p.x = 0.45 * cos(a); p.y = 0.45 * sin(a); p.done = true
        }
        p.pressed = click && p.touching
        return p
    }

    var body: some View {
        if let fixed { frame(fixed) } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { line in
                frame(line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period))
            }
        }
    }
    private func frame(_ t: Double) -> some View {
        let p = pose(t)
        return HStack(spacing: 10) {
            mouse(p).frame(width: 72, height: 104)
            Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
            Image(systemName: result).font(.system(size: 30)).frame(width: 60, height: 60)
                .foregroundStyle(p.done ? Color.accentColor : .primary.opacity(0.3))
                .offset(x: follows ? p.x * 26 : 0, y: kind == .move ? p.y * 26 : 0)
        }
    }
    private var follows: Bool { kind == .tapDrag || kind == .move }

    private func mouse(_ p: Pose) -> some View {
        Canvas { c, size in
            let body = CGRect(x: 6, y: 3, width: size.width - 12, height: size.height - 6)
            let shape = Path(roundedRect: body, cornerRadius: body.width * 0.46)
            c.fill(shape, with: .color(p.pressed ? .accentColor.opacity(0.45) : .primary.opacity(0.08)))
            if kind == .edge || right {
                c.drawLayer { z in
                    z.clip(to: shape)
                    for r in edge.zones(edgeWidth) {
                        z.fill(Path(CGRect(x: body.minX + body.width * r.lowerBound, y: body.minY, width: body.width * (r.upperBound - r.lowerBound), height: body.height)),
                               with: .color((right ? rightColor : scrollColor).opacity(0.5)))
                    }
                }
            }
            c.stroke(shape, with: .color(p.pressed ? .accentColor : .primary.opacity(0.45)), lineWidth: p.pressed ? 3 : 1.5)
            if p.pressed { c.draw(Text("CLIC").font(.system(size: 11, weight: .heavy)), at: .init(x: body.midX, y: body.maxY - 16)) }
            let at = CGPoint(x: body.midX + p.x * body.width * 0.45, y: body.midY - 6 + p.y * body.height * 0.5)
            for dx in fingers == 2 ? [-13.0, 13] : [0.0] {
                let dot = CGRect(x: at.x + dx - 9, y: at.y - 9, width: 18, height: 18)
                if p.touching { c.fill(Path(ellipseIn: dot), with: .color(.accentColor)) }
                else { c.stroke(Path(ellipseIn: dot), with: .color(.accentColor.opacity(0.5)), style: .init(lineWidth: 1.5, dash: [3, 3])) }
            }
            if p.ring > 0, p.touching {
                let r = Path { $0.addArc(center: at, radius: fingers == 2 ? 27 : 17, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * p.ring), clockwise: false) }
                c.stroke(r, with: .color(.primary), style: .init(lineWidth: 4, lineCap: .round))
            }
        }
    }
}

private struct GlyphTime: EnvironmentKey { static let defaultValue: Double? = nil }
extension EnvironmentValues { var glyphTime: Double? { get { self[GlyphTime.self] } set { self[GlyphTime.self] = newValue } } } // fijo en las capturas

private struct Card: Identifiable {
    let glyph: Glyph, title: String, detail: String
    var id: String { title + detail }
}

struct GuideView: View {
    @ObservedObject var p: Preferences
    var close: () -> Void
    @State var mode: Mode

    private var cards: [Card] {
        var list: [Card] = []
        func add(_ kind: Glyph.Kind, _ title: String, _ detail: String, _ result: String, fingers: Int = 1, click: Bool = false) {
            list.append(Card(glyph: Glyph(kind: kind, fingers: fingers, click: click, edge: p.scrollEdge, edgeWidth: p.scrollEdgeWidth, result: result), title: title, detail: detail))
        }
        func addRightClick() {
            guard p.secondary != .off else { return }
            list.append(Card(glyph: Glyph(kind: .tap, click: true, edge: p.secondary, edgeWidth: p.secondaryWidth, right: true, result: "contextualmenu.and.cursorarrow"),
                             title: "Clic derecho", detail: "aprieta a la \(p.secondary == .left ? "izquierda" : "derecha")"))
        }
        let taps = p.tapToClick, menu = "circle.grid.2x2"
        switch mode {
        case .mando:
            add(.move, "Mover", "desliza", "cursorarrow")
            if taps { add(.tap, "Clic", "toca", "cursorarrow.click"); add(.double, "Doble clic", "toca 2 veces", "cursorarrow.click.2") }
            if taps, p.tapDrag { add(.tapDrag, "Arrastrar", "2 toques; el 2.º desliza", "macwindow") }
            if taps, p.secondary != .off, p.twoFinger { add(.tap, "Clic derecho", "toca con 2 dedos", "contextualmenu.and.cursorarrow", fingers: 2) }
            addRightClick()
            if p.scrollEdge != .off { add(.edge, "Desplazar", p.scrollEdge == .both ? "por cualquier lado" : "por la \(p.scrollEdge == .left ? "izquierda" : "derecha")", "arrow.up.and.down.text.horizontal") }
            add(.doubleDrag, "Elegir palabras", "doble clic y desliza", "character.cursor.ibeam", click: true)
            add(.up, p.pressUp.title, "aprieta y sube", p.pressUp.icon, click: true)
            add(.down, p.pressDown.title, "aprieta y baja", p.pressDown.icon, click: true)
            add(.horizontal, "Otro escritorio", "aprieta y a los lados", "rectangle.split.3x1", click: true)
            add(.hold, "Menú", "aprieta y espera", menu, click: true)
            add(.hold, "Menú", "2 dedos y espera", menu, fingers: 2)
            add(.hold, "Teclado", "menú: abajo, derecha", "keyboard", fingers: 2)
        case .multimedia:
            if taps { add(.tap, "Play / pausa", "toca", "playpause.fill") } else { add(.tap, "Play / pausa", "clic", "playpause.fill", click: true) }
            add(.right, "Siguiente", "desliza", "forward.end.fill")
            add(.left, "Anterior", "desliza", "backward.end.fill")
            add(.right, "Avanzar 5 s", "aprieta y desliza", "goforward.5", click: true)
            add(.left, "Retroceder 5 s", "aprieta y desliza", "gobackward.5", click: true)
            add(.up, "Más volumen", "sube", "speaker.wave.3.fill")
            add(.down, "Menos volumen", "baja", "speaker.wave.1.fill")
            add(.hold, "Menú", "2 dedos y espera", menu, fingers: 2)
        case .presentacion:
            add(.right, "Siguiente", "desliza", "arrow.right.square")
            add(.left, "Anterior", "desliza", "arrow.left.square")
            add(.hold, "Menú", "2 dedos y espera", menu, fingers: 2)
        case .raton:
            add(.move, "Ratón normal", "como siempre", "computermouse")
            addRightClick()
            add(.hold, "Menú", "aprieta en el centro", menu, click: true)
            add(.hold, "Teclado", "menú: abajo, derecha", "keyboard", click: true)
        }
        return list
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ForEach(Mode.allCases, id: \.self) { m in
                    Button { mode = m } label: {
                        VStack(spacing: 3) {
                            Image(systemName: modeIcons[m]!).font(.system(size: 20))
                            Text(m.rawValue).font(.system(size: 12))
                        }
                    }
                    .buttonStyle(BigButtonStyle(selected: m == mode))
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(cards) { card in
                    VStack(spacing: 4) {
                        card.glyph
                        Text(card.title).font(.system(size: 17, weight: .semibold))
                        Text(card.detail).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
                }
            }
            Spacer(minLength: 0)
            Text(mode == .multimedia ? "±5 s: Spotify, Música, TV y QuickTime. En Safari, Chrome, Brave, Firefox, Arc, Edge e IINA, con el vídeo delante."
                : "Punto lleno: dedo apoyado.  Ratón azul: clic apretado.  ⌃⌥⌘M vuelve a Ratón.").font(.system(size: 13)).foregroundStyle(.secondary)
            Button("Cerrar", action: close).buttonStyle(BigButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .padding(22)
        .frame(width: 1080, height: 790)
    }
}

/// Dibuja todas las páginas de la guía a un PNG, sin ponerlas en pantalla.
@MainActor func captureGuide(to path: String) {
    let left = Preferences(store: UserDefaults(suiteName: "io.github.justicegg-dev.pulgar.captura")!, live: false)
    left.scrollEdge = .left; left.scrollEdgeWidth = 0.3; left.secondary = .left
    UserDefaults.standard.removePersistentDomain(forName: "io.github.justicegg-dev.pulgar.captura")
    savePNG(HStack(spacing: 8) {
        GuideView(p: .shared, close: {}, mode: .raton).background(Color(white: 0.15))
        GuideView(p: left, close: {}, mode: .mando).background(Color(white: 0.15))
    }.environment(\.glyphTime, 1.3), to: path)
}
