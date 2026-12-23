import AppKit
import GestureCore
import Testing
@testable import Pulgar

/// El camino real de un clic en modo Ratón: evento de macOS -> Controller -> evento que ven las apps.
/// Los dedos van fuera del centro para que el clic pase directo y la prueba no emita nada.
@Suite(.serialized) struct ClicEnRaton {
    func click(x: Double?, _ native: CGMouseButton, _ change: (inout GestureCore.Settings) -> Void) -> [(CGEventType, Int64)] {
        let c = Controller.shared
        var s = GestureCore.Settings(); change(&s)
        c.setConnected(true); c.apply(s, naturalScroll: true)
        let t = ProcessInfo.processInfo.systemUptime
        c.frame(x.map { [Touch(id: 1, x: $0, y: 75)] } ?? [], time: t)
        let types: [CGEventType] = native == .right ? [.rightMouseDown, .rightMouseDragged, .rightMouseUp] : [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        return types.map { type in
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: native)!
            #expect(c.filter(type, e, fromMagicMouse: true))
            return (e.type, e.getIntegerValueField(.mouseEventButtonNumber))
        }
    }
    let left: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    let right: [CGEventType] = [.rightMouseDown, .rightMouseDragged, .rightMouseUp]

    @Test func elDerechoDeMacOSCercaDelCentroSaleIzquierdo() {
        let r = click(x: 32, .right) { $0.secondaryWidth = 0.1 }
        #expect(r.map(\.0) == left && r.allSatisfy { $0.1 == 0 })
    }
    @Test func desactivadoNuncaDaDerecho() {
        #expect(click(x: 49, .right) { $0.secondary = .off }.map(\.0) == left)
        #expect(click(x: nil, .right) { $0.secondary = .off }.map(\.0) == left)
    }
    @Test func enLaZonaSaleDerecho() {
        #expect(click(x: 47, .right) { _ in }.map(\.0) == right)
        let r = click(x: 8, .left) { $0.secondary = .left }
        #expect(r.map(\.0) == right && r.allSatisfy { $0.1 == 1 })
    }
}

@Suite struct Saltos {
    @Test func cadaAppPorSuVia() {
        #expect(Seek.target(front: "com.google.Chrome", running: ["com.spotify.client"]) == .arrow)
        #expect(Seek.target(front: "com.spotify.client", running: []) == .script("com.spotify.client"))
        #expect(Seek.target(front: "com.apple.finder", running: ["com.apple.Music"]) == .script("com.apple.Music"))
        #expect(Seek.target(front: "com.apple.finder", running: []) == .none) // nunca flechas sueltas al Finder
    }
}
