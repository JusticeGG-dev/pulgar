import AppKit
import GestureCore
import SwiftUI

/// Dedos en vivo. Va aparte de Preferences para que solo se redibuje el ratón, nunca los botones.
@MainActor final class LiveModel: ObservableObject {
    @Published var live = Live()
    func start() { Controller.shared.watch { [weak self] l in MainActor.assumeIsolated { self?.live = l } } }
    func stop() { Controller.shared.watch(nil) }
}

let rightColor = Color.orange, scrollColor = Color.cyan
private let moveColor = Color.green

/// El Magic Mouse visto desde arriba, con las zonas ajustadas y lo que detecta de cada dedo.
struct VirtualMouse: View {
    @ObservedObject var model: LiveModel
    @ObservedObject var p: Preferences
    private var settings: GestureCore.Settings { p.engineSettings }

    private func role(_ c: ContactInfo) -> (String, Color) {
        let live = model.live
        if c.scrolling { return ("desplaza", scrollColor) }
        if c.grip { return ("agarre", .gray) }
        let right = settings.inSecondary(c.touch.x, width: live.width)
        if live.pressed { return right ? ("derecho", rightColor) : ("izquierdo", moveColor) }
        if c.active, live.mode == .mando { return ("mueve", moveColor) }
        if live.mode == .mando, settings.inScrollEdge(c.touch.x, width: live.width) { return ("deslizar", scrollColor) }
        return right ? ("zona derecha", rightColor) : ("dedo", moveColor)
    }

    var body: some View {
        let live = model.live
        VStack(spacing: 10) {
            Canvas { c, size in
                let k = min((size.width - 8) / live.width, (size.height - 8) / live.height)
                let w = live.width * k, h = live.height * k
                let box = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
                let shape = Path(roundedRect: box, cornerRadius: w * 0.46)
                c.fill(shape, with: .color(.primary.opacity(live.pressed ? 0.22 : 0.08)))
                func zones(_ side: Side, _ part: Double) -> [(rect: CGRect, inner: CGFloat)] { // `inner`: el lado que da al centro
                    side.zones(part).map { z in
                        let r = CGRect(x: box.minX + w * z.lowerBound, y: box.minY, width: w * (z.upperBound - z.lowerBound), height: h)
                        return (r, z.lowerBound == 0 ? r.maxX : r.minX)
                    }
                }
                func edge(_ x: CGFloat) -> Path { Path { $0.move(to: .init(x: x, y: box.minY)); $0.addLine(to: .init(x: x, y: box.maxY)) } }
                c.drawLayer { z in
                    z.clip(to: shape)
                    for (r, inner) in zones(settings.secondary, settings.secondaryWidth) {
                        z.fill(Path(r), with: .color(rightColor.opacity(0.28)))
                        z.stroke(edge(inner), with: .color(rightColor), lineWidth: 2)
                    }
                    for (r, inner) in zones(settings.scrollEdge, settings.scrollEdgeWidth) {
                        var lines = Path() // rayado, para que se vea encima de la otra zona
                        for y in stride(from: r.minY, to: r.maxY + r.width, by: 9) {
                            lines.move(to: .init(x: r.minX, y: y)); lines.addLine(to: .init(x: r.maxX, y: y - r.width))
                        }
                        z.drawLayer { part in
                            part.clip(to: Path(r))
                            part.stroke(lines, with: .color(scrollColor.opacity(0.55)), lineWidth: 1.5)
                            part.stroke(edge(inner), with: .color(scrollColor), style: .init(lineWidth: 4, dash: [6, 4]))
                        }
                    }
                }
                c.stroke(shape, with: .color(.primary.opacity(0.5)), lineWidth: 2)
                for contact in live.contacts {
                    let (name, color) = role(contact)
                    let at = CGPoint(x: box.minX + contact.touch.x * k, y: box.maxY - contact.touch.y * k)
                    let dot = Path(ellipseIn: CGRect(x: at.x - 17, y: at.y - 17, width: 34, height: 34))
                    c.fill(dot, with: .color(color.opacity(0.85))); c.stroke(dot, with: .color(.white), lineWidth: 2)
                    let text = c.resolve(Text(name).font(.system(size: 14, weight: .bold)))
                    let half = text.measure(in: size).width / 2
                    c.draw(text, at: .init(x: min(max(at.x, half + 2), size.width - half - 2), y: at.y - 28))
                }
            }
            .frame(width: 236, height: 390)
            Text(live.detected.isEmpty ? (live.contacts.isEmpty ? "Toca el ratón" : "\(live.contacts.count) dedo\(live.contacts.count == 1 ? "" : "s")") : live.detected)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(live.detected == "Clic derecho" ? rightColor : live.detected == "Desplazar" ? scrollColor : .primary)
            Text("Modo \(live.mode.rawValue)").font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(width: 240)
    }
}

/// Cuadradito de color para relacionar cada control con su zona.
struct ZoneKey: View {
    var scroll: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill((scroll ? scrollColor : rightColor).opacity(0.7)).frame(width: 18, height: 18)
    }
}

/// Dibuja el ratón virtual con dedos de ejemplo a un PNG.
@MainActor func captureMouse(to path: String) {
    func contact(_ id: Int, _ x: Double, _ y: Double, grip: Bool = false, scrolling: Bool = false, active: Bool = false) -> ContactInfo {
        ContactInfo(touch: Touch(id: id, x: x, y: y), active: active, grip: grip, scrolling: scrolling)
    }
    let mando = LiveModel(), raton = LiveModel(), scroll = LiveModel()
    mando.live = Live(contacts: [contact(1, 22, 50, active: true), contact(2, 1, 30, grip: true)], mode: .mando, detected: "Mover")
    raton.live = Live(contacts: [contact(1, 45, 65)], pressed: true, mode: .raton, detected: "Clic derecho")
    scroll.live = Live(contacts: [contact(1, 49, 50, scrolling: true)], mode: .mando, detected: "Desplazar")
    scroll.live.contacts = [contact(1, 4, 50, scrolling: true)]
    func prefs(_ slide: Side, _ width: Double, _ right: Side) -> Preferences {
        let p = Preferences(store: UserDefaults(suiteName: "io.github.justicegg-dev.pulgar.captura")!, live: false)
        p.scrollEdge = slide; p.scrollEdgeWidth = width; p.secondary = right; p.secondaryWidth = 0.3
        return p
    }
    let all = [(mando, prefs(.right, 0.2, .right)), (raton, prefs(.left, 0.2, .right)), (scroll, prefs(.left, 0.35, .left)), (scroll, prefs(.both, 0.25, .right))]
    UserDefaults.standard.removePersistentDomain(forName: "io.github.justicegg-dev.pulgar.captura")
    savePNG(HStack { ForEach(all.indices, id: \.self) { VirtualMouse(model: all[$0].0, p: all[$0].1) } }
        .padding().background(Color(white: 0.15)), to: path)
}
