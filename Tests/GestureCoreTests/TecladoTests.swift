import Foundation
import Testing
@testable import GestureCore

/// Escribe pulsando teclas por su nombre y devuelve lo que saldría.
private struct Typist {
    var board = Keyboard()
    mutating func press(_ ids: String...) -> [Stroke] { ids.flatMap { id in board.press(board.keys.first { $0.id == id }!) } }
}
private func text(_ s: String) -> Stroke { Stroke(.text(s)) }

@Suite struct Teclas {
    @Test func minusculasMayusculasYBloqueo() {
        var t = Typist()
        #expect(t.press("h", "ñ") == [text("h"), text("ñ")])
        #expect(t.press("shift", "ñ", "o") == [text("Ñ"), text("o")]) // Mayús vale para una sola tecla
        #expect(t.press("caps", "a", "ñ", "caps", "a") == [text("A"), text("Ñ"), text("a")])
        #expect(t.press("caps", "shift", "a", "a") == [text("A"), text("A")])
    }
    @Test func tildesYDieresis() {
        var t = Typist()
        for (v, r) in zip(["a", "e", "i", "o", "u"], ["á", "é", "í", "ó", "ú"]) { #expect(t.press("accent", v) == [text(r)]) }
        #expect(t.press("shift", "accent", "u") == [text("ü")])
        #expect(t.press("accent", "shift", "a") == [text("Á")])
        #expect(t.press("accent", "n") == [text("´"), text("n")]) // no lleva tilde: salen los dos, como en un teclado
        #expect(t.press("accent", "space") == [text("´")])
        #expect(t.press("accent", "accent", "a") == [text("a")])  // tocarla otra vez la quita
        #expect(t.press("accent", "delete", "a") == [text("a")])  // Borrar solo quita la tilde pendiente
    }
    @Test func losSignosEspañolesEstanALaVista() {
        var t = Typist()
        #expect(t.press("¿", "?", "¡", "!", "@") == ["¿", "?", "¡", "!", "@"].map(text))
        #expect(t.press("shift", ",", "shift", ".") == [text(";"), text(":")])
    }
    @Test func segundaCapa() {
        var t = Typist()
        #expect(t.press("layer").isEmpty && t.board.layer == .symbols)
        #expect(t.press("1", "0", "€", "#", "{") == ["1", "0", "€", "#", "{"].map(text))
        #expect(t.press("layer", "a") == [text("a")])
        // Entre las dos capas está todo lo imprimible de un teclado normal.
        let all = Set([Keyboard.Layer.letters, .symbols].flatMap { Keyboard(layer: $0).keys }.flatMap { k -> [String] in
            if case let .text(a, b) = k.action { return [a, b] }; return [] })
        for c in UnicodeScalar(33).value...126 { #expect(all.contains(String(UnicodeScalar(c)!)), "falta \(UnicodeScalar(c)!)") }
        for c in "ñÑ¿¡€ºª·ç«»" { #expect(all.contains(String(c)), "falta \(c)") }
    }
    @Test func modificadoresFijosDeUnToque() {
        var t = Typist()
        #expect(t.press("command", "c") == [Stroke(.text("c"), [.command])])
        #expect(t.press("c") == [text("c")])                      // se gasta con la primera tecla
        #expect(t.press("command", "shift", "z") == [Stroke(.text("z"), [.command, .shift])])
        #expect(t.press("control", "option", "left") == [Stroke(.key(.left), [.control, .option])])
        #expect(t.press("command", "command", "c") == [text("c")]) // otro toque lo quita
        #expect(t.press("command", "layer", "1") == [Stroke(.text("1"), [.command])]) // aguanta el cambio de capa
        #expect(t.press("layer", "caps", "command", "c") == [Stroke(.text("c"), [.command])])  // Bloq Mayús no toca los atajos
        #expect(t.press("command").isEmpty && t.board.isOn(t.board.keys.first { $0.id == "command" }!))
    }
    @Test func teclasDeControlYRepeticion() {
        var t = Typist()
        #expect(t.press("enter", "tab", "escape", "delete", "space") == [Stroke(.key(.enter)), Stroke(.key(.tab)), Stroke(.key(.escape)), Stroke(.key(.delete)), text(" ")])
        #expect(t.press("shift", "right") == [Stroke(.key(.right), [.shift])])
        for layer in [Keyboard.Layer.letters, .symbols] {
            #expect(Set(Keyboard(layer: layer).keys.filter(\.repeats).map(\.id)) == ["delete", "left", "right", "up", "down"])
        }
    }
    @Test func lasEtiquetasSiguenALaMayuscula() {
        var b = Keyboard()
        let a = b.keys.first { $0.id == "a" }!, accent = b.keys.first { $0.id == "accent" }!
        #expect(b.label(a) == "a" && b.label(accent) == "´")
        _ = b.press(b.keys.first { $0.id == "shift" }!)
        #expect(b.label(a) == "A" && b.label(accent) == "¨")
    }
}

@Suite struct DistribucionDelTeclado {
    @Test func lasFilasLlenanElAnchoYLasIdentidadesSonUnicas() {
        for layer in [Keyboard.Layer.letters, .symbols] {
            let b = Keyboard(layer: layer)
            #expect(b.rows.allSatisfy { abs($0.reduce(0) { $0 + $1.width } - Keyboard.units) < 1e-9 })
            #expect(Set(b.keys.map(\.id)).count == b.keys.count)
        }
    }
    @Test func todoPuntoCaeEnUnaTeclaYEnUnaSola() { // sin huecos: entre dos teclas siempre gana una
        let b = Keyboard(), area = CGRect(x: 10, y: 50, width: 900, height: 300), cells = b.cells(in: area)
        for i in 0..<60 { for j in 0..<30 {
            let p = CGPoint(x: area.minX + (Double(i) + 0.5) * 15, y: area.minY + (Double(j) + 0.5) * 10)
            #expect(cells.filter { $0.frame.contains(p) }.count == 1)
        } }
        #expect(b.key(at: CGPoint(x: 100, y: 20), in: area) == nil)
        #expect(b.key(at: CGPoint(x: area.maxX - 5, y: area.minY + 80), in: area)?.id == "delete")
    }
    @Test func laVentanaSiempreQuedaEnteraEnLaPantalla() {
        let screen = CGRect(x: 0, y: 55, width: 1470, height: 867)
        #expect(Keyboard.fit(CGRect(x: 200, y: 100, width: 900, height: 360), in: screen) == CGRect(x: 200, y: 100, width: 900, height: 360))
        #expect(Keyboard.fit(CGRect(x: 5000, y: -900, width: 900, height: 360), in: screen) == CGRect(x: 570, y: 55, width: 900, height: 360))
        #expect(screen.contains(Keyboard.fit(CGRect(x: 0, y: 0, width: 9000, height: 9000), in: screen)))
        #expect(Keyboard.fit(CGRect(x: 0, y: 55, width: 10, height: 10), in: screen).size == Keyboard.minimum)
    }
}

/// Con el cursor sobre el teclado, los toques son pulsaciones.
@Suite struct TocarSobreElTeclado {
    func sim(_ spot: PointerSpot, _ mode: Mode = .mando) -> Sim { let s = Sim(mode); s.engine.spot = spot; return s }

    @Test func escribirRapidoNoArrastraNiRepite() { // toque y deslizar enseguida a la tecla siguiente
        for spot in [PointerSpot.key, .repeatKey] {
            let s = sim(spot).run(8, still(20, 50)); s.wait(0.08); s.run(20, path([(4, 20, 50), (16, 32, 50)]))
            #expect(s.events == leftClick && s.moves.count > 5 && s.moves.allSatisfy { $0.drag == nil })
        }
    }
    @Test func mantenerElDedoQuietoAprietaBorrarHastaLevantarlo() {
        let s = sim(.repeatKey).run(90, lift: false, still(20, 50))
        #expect(s.events == [.down(.left, clicks: 1)])
        s.run(1)
        #expect(s.events == leftClick)
    }
    @Test func pararseEncimaTrasMoverNoAprieta() {
        let s = sim(.repeatKey).run(150, path([(5, 15, 50), (30, 30, 50)]))
        #expect(s.events.isEmpty && s.moves.count > 5)
    }
    @Test func enUnaTeclaNormalMantenerNoHaceNada() {
        #expect(sim(.key).run(90, still(20, 50)).out.isEmpty)
        #expect(sim(.key).run(8, still(20, 50)).events == leftClick)
    }
    @Test func apretarElRatonTambienMantieneSinAbrirElMenu() {
        for x in [20.0, 47] { // también en el lado del clic derecho
            let s = sim(.repeatKey).run(150, press: 10...140, still(x, 50))
            #expect(s.events == leftClick && s.engine.menu == nil)
            #expect(sim(.repeatKey).run(30, press: 10...40, lift: false, still(x, 50)).events == [.down(.left, clicks: 1)])
        }
        let r = sim(.repeatKey, .raton).run(150, press: 10...140, still(25, 50))
        #expect(r.passed == [true, true] && r.out.isEmpty)
    }
    @Test func laBarraSeArrastraConToqueMantenidoOConClic() {
        let touch = sim(.handle).run(80, path([(40, 20, 50), (75, 36, 50)]))
        #expect(touch.events == leftClick && touch.moves.count > 10 && touch.moves.allSatisfy { $0.drag == .left })
        let press = sim(.handle).run(80, press: 10...76, path([(20, 20, 50), (60, 36, 50)]))
        #expect(press.events == leftClick && press.moves.count > 10 && press.moves.allSatisfy { $0.drag == .left })
    }
    @Test func deslizarPorLaZonaSigueDesplazando() {
        for (side, x) in [(Side.left, 6.0), (.right, w - 6)] {
            for spot in [PointerSpot.key, .repeatKey, .handle] {
                let s = sim(spot); s.engine.settings.scrollEdge = side
                s.run(40, stroke(x))
                #expect(s.scrolled > 50 && s.events.isEmpty)
            }
        }
    }
    private let w = 51.5
    private func stroke(_ x: Double) -> (Int) -> [Int: Sim.P] { { [1: (x, 35 + 0.6 * Double($0))] } }
    @Test func elMenuDeDosDedosSigueAbriendose() {
        #expect(sim(.repeatKey).run(75, lift: false, pair()).engine.menu != nil)
    }
}

@Suite struct TecladoEnElMenu {
    @Test func abajoYDerechaAbreOCierraElTeclado() {
        let s = Sim(.mando).run(230, press: 10...220, path([(160, 25, 50), (170, 25, 44.5), (185, 25, 44.5), (195, 30.5, 44.5)]))
        #expect(s.out == [.toggleKeyboard] && s.engine.mode == .mando)
    }
}
