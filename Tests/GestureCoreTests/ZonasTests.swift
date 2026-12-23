import Foundation
import Testing
@testable import GestureCore

/// Un trazo vertical a `x` mm del filo izquierdo, y otro que mide lo mismo desde el derecho.
private func stroke(_ x: Double) -> (Int) -> [Int: Sim.P] { { [1: (x, 35 + 0.6 * Double($0))] } }
private let w = 51.5

@Suite struct ZonaParaDeslizar {
    func sim(_ change: (inout Settings) -> Void) -> Sim { let s = Sim(.mando); change(&s.engine.settings); return s }
    func scrolls(_ side: Side, at x: Double) -> Bool { abs(sim { $0.scrollEdge = side }.run(40, stroke(x)).scrolled) > 50 }

    @Test func cadaLadoDesplazaSoloDondeToca() {
        for x in [4.5, 8] { // en milímetros desde cada filo
            #expect(scrolls(.right, at: w - x) && !scrolls(.right, at: x))
            #expect(scrolls(.left, at: x) && !scrolls(.left, at: w - x))
            #expect(scrolls(.both, at: x) && scrolls(.both, at: w - x))
            #expect(!scrolls(.off, at: x) && !scrolls(.off, at: w - x))
        }
        #expect(!scrolls(.both, at: w / 2))
    }
    @Test func elFiloSoloDesplazaEnElLadoElegido() { // la franja de agarre (2 mm) cede en ese lado y en el otro no
        let fast: (Double) -> (Int) -> [Int: Sim.P] = { x in { [1: (x, 30 + Double($0))] } }
        func strip(_ side: Side, _ x: Double) -> Bool { !sim { $0.scrollEdge = side }.run(30, fast(x)).out.isEmpty }
        #expect(strip(.right, w - 1) && !strip(.right, 1))
        #expect(strip(.left, 1) && !strip(.left, w - 1))
        #expect(strip(.both, 1) && strip(.both, w - 1))
        #expect(!strip(.off, 1) && !strip(.off, w - 1))
    }
    @Test func losDosLadosNuncaSeSolapan() {
        var s = Settings(); s.scrollEdge = .both; s.scrollEdgeWidth = 0.4
        #expect(!s.inScrollEdge(w / 2, width: w))
        s.scrollEdgeWidth = 0.9 // imposible desde Ajustes: aun así cada mitad es de un lado
        #expect(s.scrollEdge.zones(0.9).map(\.upperBound) == [0.5, 1])
    }
    @Test func esIndependienteDelLadoDelClicDerecho() {
        for slide in [Side.left, .right, .both, .off] {
            for right in [Side.left, .right] {
                let set: (inout Settings) -> Void = { $0.scrollEdge = slide; $0.secondary = right }
                #expect(sim(set).run(40, press: 10...20, still(6, 50)).events == (right == .left ? rightClick : leftClick))
                #expect(sim(set).run(40, press: 10...20, still(w - 6, 50)).events == (right == .right ? rightClick : leftClick))
                #expect((abs(sim(set).run(40, stroke(6)).scrolled) > 50) == (slide == .left || slide == .both))
            }
        }
    }
    @Test func enLaZonaCadaGestoHaceUnaSolaCosa() { // mismo sitio: deslizar, tocar y apretar no se mezclan
        for (side, x) in [(Side.left, 8.0), (.right, w - 8), (.both, 8), (.both, w - 8)] {
            let set: (inout Settings) -> Void = { $0.scrollEdge = side; $0.secondary = side == .left ? .left : .right }
            let slide = sim(set).run(40, stroke(x))
            #expect(slide.events.isEmpty && slide.moves.isEmpty && slide.scrolled > 50)
            let tap = sim(set).run(12, still(x, 50))
            #expect(tap.events == leftClick && tap.scrolled == 0)
            let press = sim(set).run(40, press: 10...20, still(x, 50))
            #expect(press.scrolled == 0 && press.moves.isEmpty && press.events.count == 2)
        }
    }
    @Test func velocidadYAnchoValenEnLosDosLados() {
        for x in [6.0, w - 6] {
            let one = sim { $0.scrollEdge = .both }.run(40, stroke(x)).scrolled
            let two = sim { $0.scrollEdge = .both; $0.scrollSpeed = 2 }.run(40, stroke(x)).scrolled
            #expect(abs(two - 2 * one) < 1)
        }
        #expect(!scrolls(.left, at: 14) && sim { $0.scrollEdge = .left; $0.scrollEdgeWidth = 0.4 }.run(40, stroke(14)).scrolled > 50)
    }
}
