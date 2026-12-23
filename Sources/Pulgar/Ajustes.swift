import AppKit
import GestureCore
import SwiftUI

/// Ajustes guardados. La ventana no observa datos en vivo: redibujarla cancelaría los clics.
@MainActor final class Preferences: ObservableObject {
    static let shared = Preferences()
    private let store: UserDefaults
    private let live: Bool      // las pruebas usan otro almacén y no tocan la app
    @Published var hold: Double { didSet { save() } }
    @Published var slow: Double { didSet { save() } }
    @Published var fast: Double { didSet { save() } }
    @Published var record: Bool { didSet { save() } }
    @Published var secondary: Side { didSet { save() } }
    @Published var scrollEdge: Side { didSet { save() } }
    @Published var scrollEdgeWidth: Double { didSet { save() } }
    @Published var secondaryWidth: Double { didSet { save() } }
    @Published var pointerSpeed: Double { didSet { save() } }
    @Published var scrollSpeed: Double { didSet { save() } }
    @Published var natural: Bool { didSet { save() } }
    @Published var tapToClick: Bool { didSet { save() } }
    @Published var tapDrag: Bool { didSet { save() } }
    @Published var twoFinger: Bool { didSet { save() } }
    @Published var pressUp: PressSwipe { didSet { save() } }
    @Published var pressDown: PressSwipe { didSet { save() } }

    /// El "desplazamiento natural" del sistema, que es el punto de partida.
    private static var systemNatural: Bool { UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true }
    private static var defaults: [String: Any] {
        let d = Settings()
        return ["hold": d.hold, "slow": d.slow, "fast": d.fast, "record": true, "secondary": d.secondary.rawValue,
                "secondaryWidth": d.secondaryWidth, "scrollEdge": d.scrollEdge.rawValue, "scrollEdgeWidth": d.scrollEdgeWidth, "pointerSpeed": d.pointerSpeed, "scrollSpeed": d.scrollSpeed,
                "natural": systemNatural, "tapToClick": d.tapToClick, "tapDrag": d.tapDrag,
                "twoFinger": d.twoFingerSecondary, "pressUp": d.pressUp.rawValue, "pressDown": d.pressDown.rawValue]
    }

    static let secondaryRange = 0.1...0.5, edgeRange = 0.1...0.4
    init(store: UserDefaults = .standard, live: Bool = true) {
        self.store = store; self.live = live
        func width(_ key: String, _ range: ClosedRange<Double>) -> Double { min(max(store.double(forKey: key), range.lowerBound), range.upperBound) }
        store.register(defaults: Self.defaults)
        hold = store.double(forKey: "hold"); slow = store.double(forKey: "slow"); fast = store.double(forKey: "fast")
        record = store.bool(forKey: "record")
        secondary = Side(rawValue: store.string(forKey: "secondary") ?? "") ?? .right
        scrollEdge = Side(rawValue: store.string(forKey: "scrollEdge") ?? "") ?? .right
        scrollEdgeWidth = width("scrollEdgeWidth", Self.edgeRange)
        secondaryWidth = width("secondaryWidth", Self.secondaryRange)
        pointerSpeed = store.double(forKey: "pointerSpeed"); scrollSpeed = store.double(forKey: "scrollSpeed")
        natural = store.bool(forKey: "natural")
        tapToClick = store.bool(forKey: "tapToClick"); tapDrag = store.bool(forKey: "tapDrag")
        twoFinger = store.bool(forKey: "twoFinger")
        pressUp = PressSwipe(rawValue: store.string(forKey: "pressUp") ?? "") ?? .missionControl
        pressDown = PressSwipe(rawValue: store.string(forKey: "pressDown") ?? "") ?? .showDesktop
        apply()
    }
    private func save() {
        for (k, v) in ["hold": hold, "slow": slow, "fast": fast, "secondaryWidth": secondaryWidth,
                       "pointerSpeed": pointerSpeed, "scrollSpeed": scrollSpeed,
                       "scrollEdgeWidth": scrollEdgeWidth] { store.set(v, forKey: k) }
        for (k, v) in ["record": record, "natural": natural, "tapToClick": tapToClick, "tapDrag": tapDrag, "twoFinger": twoFinger] { store.set(v, forKey: k) }
        store.set(pressUp.rawValue, forKey: "pressUp"); store.set(pressDown.rawValue, forKey: "pressDown")
        store.set(secondary.rawValue, forKey: "secondary")
        store.set(scrollEdge.rawValue, forKey: "scrollEdge")
        apply()
    }
    var engineSettings: GestureCore.Settings {
        var s = GestureCore.Settings()
        s.hold = hold; s.slow = slow; s.fast = fast; s.doubleClick = NSEvent.doubleClickInterval
        s.secondary = secondary; s.secondaryWidth = secondaryWidth
        s.pointerSpeed = pointerSpeed; s.scrollSpeed = scrollSpeed
        s.tapToClick = tapToClick; s.tapDrag = tapDrag
        s.scrollEdge = scrollEdge; s.scrollEdgeWidth = scrollEdgeWidth
        s.twoFingerSecondary = twoFinger; s.pressUp = pressUp; s.pressDown = pressDown
        return s
    }
    private func apply() {
        guard live else { return }
        Controller.shared.apply(engineSettings, naturalScroll: natural)
        Controller.shared.recordTouches = record
    }
    func restore() {
        let d = Settings()
        hold = d.hold; slow = d.slow; fast = d.fast
        secondary = d.secondary; secondaryWidth = d.secondaryWidth
        pointerSpeed = d.pointerSpeed; scrollSpeed = d.scrollSpeed; natural = Self.systemNatural
        tapToClick = d.tapToClick; tapDrag = d.tapDrag; twoFinger = d.twoFingerSecondary
        pressUp = d.pressUp; pressDown = d.pressDown
        scrollEdge = d.scrollEdge; scrollEdgeWidth = d.scrollEdgeWidth
    }
}

/// El primer clic actúa aunque la ventana no esté activa.
final class FirstClickHost<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true } }

/// Botón grande, cómodo de acertar manejando el cursor con el pulgar.
struct BigButtonStyle: ButtonStyle {
    var selected = false
    var size: CGFloat = 20
    func makeBody(configuration: Configuration) -> some View {
        Hovering { hover in
            configuration.label
                .font(.system(size: size, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 60)
                .foregroundStyle(selected ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 14)
                    .fill(selected ? Color.accentColor : Color.primary.opacity(configuration.isPressed ? 0.28 : hover ? 0.18 : 0.10)))
                .contentShape(Rectangle())
        }
    }
    private struct Hovering<Content: View>: View {
        @State private var hover = false
        @ViewBuilder var content: (Bool) -> Content
        var body: some View { content(hover).onHover { hover = $0 } }
    }
}

extension PressSwipe {
    var title: String { switch self { case .missionControl: "Mission Control"; case .appExpose: "Ventanas de la app"; case .showDesktop: "Ver escritorio" } }
    var icon: String { switch self { case .missionControl: "rectangle.3.group"; case .appExpose: "macwindow.on.rectangle"; case .showDesktop: "menubar.dock.rectangle" } }
}

enum SettingsSection: String, CaseIterable { case zones = "Zonas", pointer = "Puntero", clicks = "Toques", scroll = "Desplazar", gestures = "Gestos", general = "General" }

/// Dibuja las secciones de ajustes a un PNG, sin ponerlas en pantalla.
@MainActor func captureSettings(to path: String) {
    let both = Preferences(store: UserDefaults(suiteName: "io.github.justicegg-dev.pulgar.captura")!, live: false)
    both.scrollEdge = .both; both.secondary = .left
    UserDefaults.standard.removePersistentDomain(forName: "io.github.justicegg-dev.pulgar.captura")
    savePNG(HStack(spacing: 8) {
        ForEach(SettingsSection.allCases, id: \.self) { SettingsView(p: .shared, close: {}, section: $0).background(Color(white: 0.15)) }
        SettingsView(p: both, close: {}).background(Color(white: 0.15))
    }, to: path)
}

@MainActor func savePNG(_ view: some View, to path: String) {
    let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
    host.frame.size = host.fittingSize
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

struct SettingsView: View {
    @ObservedObject var p: Preferences
    var close: () -> Void
    @State var section = SettingsSection.zones
    @StateObject private var live = LiveModel()
    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                ForEach(SettingsSection.allCases, id: \.self) { s in
                    Button(s.rawValue) { section = s }.buttonStyle(BigButtonStyle(selected: s == section, size: 17))
                }
            }
            Divider()
            switch section {
            case .zones:
                HStack(alignment: .top, spacing: 28) {
                    VirtualMouse(model: live, p: p).onAppear { live.start() }.onDisappear { live.stop() }
                    VStack(alignment: .leading, spacing: 14) {
                        zone("Zona para deslizar", "arriba y abajo por ahí desplaza, solo en Mando", scroll: true, $p.scrollEdge, $p.scrollEdgeWidth, Preferences.edgeRange,
                             [(.right, "Derecha"), (.left, "Izquierda"), (.both, "Ambos lados"), (.off, "Desactivada")])
                        Divider()
                        zone("Clic derecho", "al apretar ahí, en Ratón y en Mando", scroll: false, $p.secondary, $p.secondaryWidth, Preferences.secondaryRange,
                             [(.right, "Derecha"), (.left, "Izquierda"), (.off, "Desactivado")])
                        Text("Son independientes. Si comparten lado, no se estorban: deslizar desplaza y apretar es clic derecho.")
                            .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            case .pointer:
                row("Velocidad del puntero", "todo el recorrido, más o menos", $p.pointerSpeed, step: 0.1, 0.3...3, percent)
                row("Alcance al ir rápido", "cuánto cruza un deslizamiento", $p.fast, step: 10, 50...350) { String(format: "%.0f", $0) }
                row("Precisión al ir despacio", "más bajo, más fino", $p.slow, step: 1, 1...15) { String(format: "%.0f", $0) }
            case .clicks:
                choice("Tocar para hacer clic", "sin apretar el ratón", $p.tapToClick)
                choice("Arrastrar con toques", "toca dos veces y, a la segunda, desliza sin levantar", $p.tapDrag)
                    .disabled(!p.tapToClick).opacity(p.tapToClick ? 1 : 0.4)
                choice("Clic derecho con 2 dedos", p.secondary == .off ? "apagado: el clic derecho está desactivado en Zonas" : "tocar con dos dedos a la vez", $p.twoFinger)
                    .disabled(!p.tapToClick || p.secondary == .off).opacity(p.tapToClick && p.secondary != .off ? 1 : 0.4)
                Text("Los toques funcionan en Mando. En Ratón solo cuenta el clic físico.").foregroundStyle(.secondary)
            case .scroll:
                row("Velocidad", "al deslizar por la zona", $p.scrollSpeed, step: 0.25, 0.25...4, percent)
                HStack(spacing: 16) {
                    label("Dirección", p.natural ? "el contenido sigue al dedo" : "el contenido va al revés que el dedo")
                    ForEach([(true, "Natural"), (false, "Invertida")], id: \.0) { on, name in
                        Button(name) { p.natural = on }.buttonStyle(BigButtonStyle(selected: p.natural == on)).frame(width: 150).accessibilityLabel("Dirección: \(name)")
                    }
                }
                Text("El lado y el ancho se eligen en Zonas. Solo en Mando. En Ratón manda Ajustes del Sistema → Ratón.").foregroundStyle(.secondary)
            case .gestures:
                swipes("Apretar y deslizar arriba", $p.pressUp)
                swipes("Apretar y deslizar abajo", $p.pressDown)
                Text("En Mando. A los lados se cambia de escritorio.").foregroundStyle(.secondary)
            case .general:
                row("Menú al mantener", "tiempo con el clic o dos dedos quietos", $p.hold, step: 0.1, 0.5...3) { String(format: "%.1f s", $0) }
                choice("Diagnóstico de toques", "guarda las posiciones en el registro local", $p.record)
                Button("Valores por defecto") { p.restore() }.buttonStyle(BigButtonStyle())
                Text("Emergencia: ⌃⌥⌘M vuelve al modo Ratón.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Cerrar", action: close).buttonStyle(BigButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 820, height: 680)
    }
    private func zone(_ title: String, _ detail: String, scroll: Bool, _ side: Binding<Side>, _ width: Binding<Double>, _ range: ClosedRange<Double>,
                      _ sides: [(Side, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) { ZoneKey(scroll: scroll).padding(.top, 3); label(title, detail) }
            HStack(spacing: 8) {
                ForEach(sides, id: \.0) { s, name in
                    Button(name) { side.wrappedValue = s }.buttonStyle(BigButtonStyle(selected: side.wrappedValue == s, size: 16))
                        .accessibilityLabel("\(title): \(name)")
                }
            }
            row("Ancho", "", width, step: 0.05, range, percent)
                .disabled(side.wrappedValue == .off).opacity(side.wrappedValue == .off ? 0.4 : 1)
        }
    }
    private func swipes(_ title: String, _ value: Binding<PressSwipe>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            label(title, "")
            HStack(spacing: 10) {
                ForEach(PressSwipe.allCases, id: \.self) { s in
                    Button { value.wrappedValue = s } label: { Label(s.title, systemImage: s.icon) }
                        .buttonStyle(BigButtonStyle(selected: value.wrappedValue == s, size: 17)).accessibilityLabel("\(title): \(s.title)")
                }
            }
        }
    }
    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 18, weight: .semibold))
            if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func choice(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            label(title, detail)
            Button("Sí") { value.wrappedValue = true }.buttonStyle(BigButtonStyle(selected: value.wrappedValue)).frame(width: 90)
                .accessibilityLabel("Sí, \(title)")
            Button("No") { value.wrappedValue = false }.buttonStyle(BigButtonStyle(selected: !value.wrappedValue)).frame(width: 90)
                .accessibilityLabel("No, \(title)")
        }
    }
    private func row(_ title: String, _ detail: String, _ value: Binding<Double>, step: Double, _ range: ClosedRange<Double>,
                     _ text: @escaping (Double) -> String) -> some View {
        // Siempre múltiplos del paso, para no arrastrar decimales raros.
        func change(_ by: Double) {
            let next = ((value.wrappedValue + by) / step).rounded() * step
            value.wrappedValue = min(max(next, range.lowerBound), range.upperBound)
        }
        return HStack(spacing: 16) {
            label(title, detail)
            Button("−") { change(-step) }.buttonStyle(BigButtonStyle()).frame(width: 90).accessibilityLabel("Menos, \(title)")
            Text(text(value.wrappedValue)).font(.system(size: 22, weight: .medium)).monospacedDigit().frame(width: 90)
            Button("+") { change(step) }.buttonStyle(BigButtonStyle()).frame(width: 90).accessibilityLabel("Más, \(title)")
        }
    }
}
