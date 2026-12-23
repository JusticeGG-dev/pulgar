import Foundation
import Testing
@testable import GestureCore

let leftClick: [Action] = [.down(.left, clicks: 1), .up(.left, clicks: 1)]
let rightClick: [Action] = [.down(.right, clicks: 1), .up(.right, clicks: 1)]

@Suite struct Agarre {
    @Test func dedoTumbadoNoMueve() {
        #expect(Sim(.mando).run(60, axis: [1: 16]) { [1: (7 - 0.05 * Double($0), 11 + 0.5 * Double($0))] }.out.isEmpty)
        #expect(Sim(.mando).run(60, axis: [1: 18]) { [1: (11 + 0.3 * Double($0), 40)] }.out.isEmpty)
    }
    @Test func franjaDelBordeYPalmaNoHacenNada() {
        #expect(Sim(.mando).run(60) { [1: (50, 60 - 0.3 * Double($0))] }.out.isEmpty)
        #expect(Sim(.mando).run(8, still(30, 3)).out.isEmpty)
    }
    @Test func dedoApoyadoQueTiemblaNoMueve() {
        #expect(Sim(.mando).run(300, sensor: true) { [1: (25 + sin(Double($0) / 9), 72 + sin(Double($0 + 5) / 9))] }.out.isEmpty)
        #expect(Sim(.mando).run(300) { [1: (25 + 0.3 * sin(Double($0) / 9), 72)] }.out.isEmpty)
        #expect(Sim(.mando).run(300) { [1: (47 + sin(Double($0) / 9), 60)] }.out.isEmpty)
    }
    @Test func toqueAlAgarrarYRoceLateralSeIgnoran() {
        #expect(Sim(.mando).run(8, sensor: true, still(25, 50)).out.isEmpty)
        #expect(Sim(.mando).run(15, size: 0.5, still(48, 72)).out.isEmpty)
    }
}

@Suite struct Puntero {
    @Test func elPulgarMueveElCursor() {
        let s = Sim(.mando).run(25) { [1: (15 + Double($0), 50)] }
        #expect(s.moves.count > 10 && s.events.isEmpty)
        #expect(s.moves.allSatisfy { $0.dx > 0 && $0.drag == nil })
    }
    @Test func subirElDedoSubeElCursor() {
        let s = Sim(.mando).run(25) { [1: (25, 40 + Double($0))] }
        #expect(s.moves.count > 10 && s.moves.allSatisfy { $0.dy < 0 })
    }
    @Test func despacioAfina() { // 4 mm a 4 mm/s: unas decenas de puntos
        let t = Sim(.mando).run(90) { [1: (20 + 4 * Double($0) / 90, 50)] }.travel
        #expect(t > 8 && t < 30)
    }
    @Test func unDeslizamientoRapidoCruzaLaPantalla() { // 24 mm en 0,13 s
        #expect(Sim(.mando).run(12) { [1: (12 + 2 * Double($0), 50)] }.travel > 2500)
    }
    @Test func unDeslizamientoNormalPasaDeUnCuartoDePantalla() { // 18 mm a 90 mm/s
        let t = Sim(.mando).run(18) { [1: (15 + Double($0), 50)] }.travel
        #expect(t > 860 && t < 3000)
    }
    @Test func laGananciaCreceConLaVelocidad() {
        let s = Settings()
        #expect(GestureEngine.gain(speed: 0, s) == s.slow && GestureEngine.gain(speed: 500, s) == s.fast)
        #expect(GestureEngine.gain(speed: 60, s) < GestureEngine.gain(speed: 120, s))
    }
    @Test func cualquierToqueEsClicIzquierdo() {
        for x in [10.0, 25, 47.5] { #expect(Sim(.mando).run(12, still(x, 50)).events == leftClick) }
    }
}

@Suite struct ClicFisico {
    @Test func elLadoDecideElBoton() {
        for x in [10.0, 25, 34] { #expect(Sim(.mando).run(40, press: 10...20, still(x, 50)).events == leftClick) }
        for x in [38.0, 44, 48] { #expect(Sim(.mando).run(40, press: 10...20, still(x, 50)).events == rightClick) }
    }
    @Test func elClicNoBajaHastaSaberQueEs() {
        #expect(Sim(.mando).run(12, press: 10...40, lift: false, still(8, 50)).out.isEmpty)
    }
    @Test func temblorAlApretarNoEsArrastre() { // causa C del arrastre que fallaba
        let s = Sim(.mando).run(60, press: 10...30, path([(12, 20, 50), (18, 21.8, 50)]))
        #expect(s.events == leftClick && s.moves.isEmpty)
    }
    @Test func clicYDeslizarSonEscritoriosYMissionControl() {
        let cases: [(Double, Double, SystemAction)] = [(35, 50, .spaceLeft), (15, 50, .spaceRight), (25, 62, .missionControl), (25, 38, .showDesktop)]
        for (x, y, a) in cases {
            #expect(Sim(.mando).run(80, press: 10...70, path([(20, 25, 50), (50, x, y)])).out == [.perform(a)], "\(a)")
        }
    }
    @Test func pulgarTumbadoConOtroDedoApoyadoHaceElGesto() { // causa D
        let thumb = path([(20, 20, 50), (60, 34, 50)])
        let s = Sim(.mando).run(80, press: 10...70, axis: [1: 13]) { var d = thumb($0); d[2] = (40, 75); return d }
        #expect(s.out == [.perform(.spaceLeft)])
    }
    @Test func unClicQueResbalaUnPocoSigueSiendoClic() { // entre el temblor (2,2 mm) y el gesto (5 mm)
        #expect(Sim(.mando).run(60, press: 10...40, path([(20, 20, 50), (30, 23.5, 50)])).out == leftClick)
    }
}

/// Un clic físico previo, para que la siguiente pulsación sea doble.
func afterClick() -> Sim {
    let s = Sim(.mando).run(20, press: 5...12, still(20, 50)); s.wait(0.1); s.out = []
    return s
}

@Suite struct Seleccion {
    func checkDrag(_ s: Sim, minimum: Int = 20) {
        #expect(s.events == [.down(.left, clicks: 2), .up(.left, clicks: 2)])
        #expect(s.moves.count >= minimum && s.moves.allSatisfy { $0.drag == .left && $0.clicks == 2 })
    }
    @Test func dobleClicYDeslizarArrastraEnCualquierDireccion() {
        for (x, y) in [(40.0, 50.0), (10, 50), (20, 70), (20, 30)] {
            checkDrag(afterClick().run(80, press: 10...70, path([(20, 20, 50), (60, x, y)])))
        }
    }
    @Test func pararAMitadYSeguirArrastrando() {
        checkDrag(afterClick().run(150, press: 10...140, path([(20, 20, 50), (50, 30, 50), (95, 30, 50), (135, 45, 50)])), minimum: 60)
    }
    @Test func recolocarElPulgarSinSoltarSigueArrastrando() {
        let first = path([(20, 15, 50), (55, 35, 50)])
        checkDrag(afterClick().run(160, press: 10...150) { i in
            i < 60 ? first(i) : i < 75 ? [:] : [9: (min(15 + Double(i - 75) * 0.3, 35), 50)]
        }, minimum: 60)
    }
    @Test func dobleClicMantenidoSeleccionaLaPalabraYNoAbreElMenu() {
        let s = afterClick().run(160, press: 10...150, lift: false, still(20, 50))
        #expect(s.out == [.down(.left, clicks: 2), .up(.left, clicks: 2)] && s.engine.menu == nil)
    }
    @Test func tocarYApretarMasTardeEsElGesto() { // enseguida (0,3 s) sería doble clic
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.3); s.out = []
        s.run(80, press: 10...70, path([(20, 20, 50), (60, 36, 50)]))
        #expect(s.out == [.perform(.spaceLeft)])
    }
    @Test func dosClicsSeguidosSonDobleClic() {
        let s = Sim(.mando).run(20, press: 5...12, still(10, 50))
        s.wait(0.1); s.run(20, press: 5...12, still(10, 50))
        #expect(s.events == leftClick + [.down(.left, clicks: 2), .up(.left, clicks: 2)])
    }
    @Test func dobleClicYDeslizarSeleccionaPorPalabras() {
        let s = Sim(.mando).run(20, press: 5...12, still(10, 50))
        s.wait(0.1); s.run(80, press: 5...70, path([(15, 10, 50), (60, 26, 50)]))
        #expect(s.events == leftClick + [.down(.left, clicks: 2), .up(.left, clicks: 2)])
        #expect(s.moves.count > 20 && s.moves.allSatisfy { $0.drag == .left && $0.clicks == 2 })
    }
    @Test func tocarYMantenerAprietaAlInstanteYSoltarSuelta() {
        let s = Sim(.mando).run(8, still(20, 50))
        s.wait(0.08); s.run(40, lift: false, still(20, 50))
        #expect(s.events == leftClick + [.down(.left, clicks: 1)])
        s.run(2)
        #expect(s.events == leftClick + leftClick)
    }
    @Test func tocarMantenerYDeslizarArrastraSinSeleccionarPalabras() {
        let s = Sim(.mando).run(8, still(20, 50))
        s.wait(0.08); s.run(80, path([(30, 20, 50), (70, 36, 50)]))
        #expect(s.events == leftClick + leftClick)
        #expect(s.moves.count > 20 && s.moves.allSatisfy { $0.drag == .left && $0.clicks == 1 })
    }
    @Test func tocarVolverEnseguidaYDeslizarArrastraSinEsperar() { // como en el trackpad
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.08); s.run(40, path([(6, 20, 50), (30, 36, 50)]))
        #expect(s.events == leftClick + leftClick && s.moves.count > 10 && s.moves.allSatisfy { $0.drag == .left })
    }
    @Test func tocarYVolverUnPocoDespuesSoloMueveElCursor() {
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.18); s.run(40, path([(6, 20, 50), (30, 36, 50)]))
        #expect(s.events == leftClick && s.moves.count > 10 && s.moves.allSatisfy { $0.drag == nil })
    }
    @Test func dosToquesSonDobleClic() {
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.08); s.run(8, still(20, 50))
        #expect(s.events == leftClick + [.down(.left, clicks: 2), .up(.left, clicks: 2)])
    }
    @Test func tocarYLuegoMoverMasTardeNoArrastra() {
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.6); s.run(40, path([(5, 20, 50), (30, 36, 50)]))
        #expect(s.events == leftClick && s.moves.allSatisfy { $0.drag == nil })
    }
    @Test func tocarYMoverDesdeOtroSitioNoArrastra() {
        let s = Sim(.mando).run(8, still(12, 50)); s.wait(0.08); s.run(40, path([(5, 32, 50), (30, 44, 50)]))
        #expect(s.events == leftClick && s.moves.allSatisfy { $0.drag == nil })
    }
    @Test func trasMoverElCursorElSiguienteClicVuelveASerSimple() {
        let s = Sim(.mando).run(20, press: 5...12, still(10, 50))
        s.run(20) { [1: (10 + Double($0), 50)] }
        s.run(20, press: 5...12, still(10, 50))
        #expect(s.events == leftClick + leftClick)
    }
}

@Suite struct Menu {
    let held = 10...220 // pulsado 2,3 s
    func open(_ from: Mode, _ pts: [(Int, Double, Double)]) -> Sim { Sim(from).run(230, press: held, path(pts)) }

    @Test func seAbreTrasElTiempoConAnilloAntes() {
        let s = Sim(.mando).run(60, press: 10...200, lift: false, still(25, 50))
        #expect(s.engine.ring != nil && s.engine.menu == nil && s.events.isEmpty)
        s.run(60, lift: false, still(25, 50))
        #expect(s.engine.menu?.item == .mode(.mando) && s.engine.ring == nil)
    }
    @Test func abrirYSoltarNoHaceNada() {
        let s = open(.mando, [(0, 25, 50)])
        #expect(s.out.isEmpty && s.engine.mode == .mando && s.engine.menu == nil)
    }
    @Test func soltarConElAnilloAMediasNoHaceNada() {
        #expect(Sim(.mando).run(90, press: 10...70, still(25, 50)).out.isEmpty)
    }
    @Test func anilloAMediasYDeslizarEsGesto() {
        let s = Sim(.mando).run(140, press: 10...130, path([(60, 25, 50), (100, 40, 50)]))
        #expect(s.out == [.perform(.spaceLeft)] && s.engine.menu == nil)
    }
    @Test func navegacion() {
        let cases: [(Mode, [(Int, Double, Double)], Mode)] = [
            (.mando, [(160, 25, 50), (170, 19.5, 50)], .raton),
            (.raton, [(160, 25, 50), (170, 30.5, 50)], .mando),
            (.mando, [(160, 25, 50), (170, 25, 44.5)], .presentacion),
            (.raton, [(160, 25, 50), (170, 25, 44.5), (185, 25, 44.5), (195, 25, 50)], .mando),
            (.mando, [(160, 25, 50), (170, 25, 55.5)], .multimedia),
            (.presentacion, [(160, 25, 50), (170, 25, 55.5)], .mando),
            (.multimedia, [(160, 25, 50), (170, 25, 44.5)], .mando),
        ]
        for (from, pts, to) in cases {
            let s = open(from, pts)
            #expect(s.engine.mode == to, "\(from) -> \(to)")
            #expect(s.out == (from == to ? [] : [.modeChanged(to)]))
        }
    }
    @Test func fueraDeRatonSeAbreEnCualquierSitio() {
        for p in [(25.0, 75.0), (8, 50), (45, 30)] {
            let s = Sim(.mando).run(90, press: held, lift: false, still(p.0, p.1))
            #expect(s.engine.menu != nil && s.events.isEmpty, "\(p)")
        }
    }
    @Test func enRatonSoloEnElCentro() {
        #expect(Sim(.raton).run(90, press: held, lift: false, still(25, 75)).engine.menu == nil)
    }
}

@Suite struct Raton {
    @Test func losDedosNoHacenNada() {
        #expect(Sim(.raton).run(30) { [1: (15 + Double($0), 50)] }.out.isEmpty)
        #expect(Sim(.raton).run(8, still(20, 50)).out.isEmpty)
    }
    @Test func clicFueraDelCentroEsNativo() {
        let s = Sim(.raton).run(40, press: 10...20, still(15, 76))
        #expect(s.passed == [true, true] && s.out.isEmpty)
    }
    @Test func clicCortoEnElCentroSeReemite() {
        let s = Sim(.raton).run(40, press: 10...20, still(25, 50))
        #expect(s.passed == [false, false] && s.out == [.nativeClick])
    }
    @Test func elBotonLoDecidenLosAjustesYNoMacOS() {
        func button(_ x: Double?, _ change: (inout Settings) -> Void = { _ in }, native: MouseButton = .right) -> MouseButton? {
            let s = Sim(.raton); change(&s.engine.settings)
            s.run(5, lift: false, x.map { still($0, 70) } ?? { _ in [:] })
            _ = s.engine.buttonDown(time: s.clock, native: native)
            return s.engine.pressButton
        }
        #expect(button(32) == .left && button(45) == .right)
        #expect(button(45) { $0.secondaryWidth = 0.1 } == .left)
        #expect(button(48) { $0.secondary = .off } == .left && button(nil) { $0.secondary = .off } == .left)
        #expect(button(nil) == .right && button(nil, native: .left) == .left) // sin dedos a la vista, macOS
    }
    @Test func elSegundoClicDeUnDobleClicPasaAlMomento() { // si no, al seleccionar se abría el menú
        let s = Sim(.raton).run(20, press: 5...12, still(25, 50)); s.wait(0.1)
        s.run(120, press: 5...110, still(25, 50))
        #expect(s.out == [.nativeClick] && s.passed == [false, false, true, true] && s.engine.menu == nil)
    }
    @Test func anilloAMediasNoHaceClic() {
        #expect(Sim(.raton).run(90, press: 10...70, still(25, 50)).out.isEmpty)
    }
    @Test func moverElDedoDevuelveElClic() {
        let s = Sim(.raton).run(80, press: 10...70, path([(20, 25, 50), (40, 32, 50)]))
        #expect(s.out == [.releaseNative] && s.passed == [false, true])
    }
    @Test func arrastrarSobreLaMesaDevuelveElClic() {
        let s = Sim(.raton).run(12, press: 10...40, lift: false, still(25, 50))
        var passed = false
        for _ in 0..<6 { let r = s.engine.sensorMoved(distance: 2, time: s.clock); s.out += r.actions; passed = r.pass }
        #expect(s.out == [.releaseNative] && passed)
    }
    @Test func elMovimientoDelSensorPasa() {
        #expect(Sim(.raton).engine.sensorMoved(distance: 5, time: 1).pass)
        #expect(!Sim(.mando).engine.sensorMoved(distance: 5, time: 1).pass)
    }
}

@Suite struct Mando {
    let vertical: (Int) -> [Int: Sim.P] = { [1: (47, 35 + 0.6 * Double($0))] }
    func sim(_ change: (inout Settings) -> Void) -> Sim { let s = Sim(.mando); change(&s.engine.settings); return s }

    @Test func elBordeLateralDesplaza() {
        let up = Sim(.mando).run(40, vertical)
        let down = Sim(.mando).run(40) { [1: (47, 60 - 0.6 * Double($0))] }
        #expect(up.scrolled > 50 && down.scrolled < -50)
        #expect(up.events.isEmpty && up.moves.isEmpty)
    }
    @Test func fueraDelBordeSubirMueveElCursor() {
        let s = Sim(.mando).run(40) { [1: (25, 35 + 0.6 * Double($0))] }
        #expect(s.scrolled == 0 && s.moves.count > 20)
    }
    @Test func desdeElBordeHaciaDentroMueveElCursor() {
        let s = Sim(.mando).run(40) { [1: (47 - 0.6 * Double($0), 50)] }
        #expect(s.scrolled == 0 && s.moves.count > 10)
    }
    @Test func ladoYAnchoAjustables() {
        #expect(Settings().scrollEdge == .right && Settings().scrollEdgeWidth == 0.2)
        let left = sim { $0.scrollEdge = .left }.run(40) { [1: (8, 35 + 0.6 * Double($0))] }
        #expect(left.scrolled > 50 && left.moves.isEmpty)
        #expect(sim { $0.scrollEdge = .left }.run(40, vertical).scrolled == 0)
        #expect(sim { $0.scrollEdge = .off }.run(40, vertical).scrolled == 0)
        #expect(sim { $0.scrollEdgeWidth = 0.4 }.run(40) { [1: (35, 35 + 0.6 * Double($0))] }.scrolled > 50)
    }
    @Test func deslizarALosLadosSoloMueveElCursor() {
        let s = Sim(.mando).run(40) { [1: (12 + 0.6 * Double($0), 50)] }
        #expect(s.events.isEmpty && s.moves.count > 20)
    }
}

@Suite struct Presentacion {
    @Test func unaDiapositivaPorDeslizamiento() {
        #expect(Sim(.presentacion).run(40) { [1: (12 + 0.6 * Double($0), 50)] }.out == [.perform(.nextSlide)])
        #expect(Sim(.presentacion).run(40) { [1: (40 - 0.6 * Double($0), 50)] }.out == [.perform(.previousSlide)])
    }
    @Test func nadaMas() {
        #expect(Sim(.presentacion).run(40) { [1: (25, 35 + 0.6 * Double($0))] }.out.isEmpty)
        #expect(Sim(.presentacion).run(40, press: 10...20, still(25, 50)).out.isEmpty)
    }
}

@Suite struct Seguridad {
    func dragging() -> Sim { afterClick().run(60, press: 10...200, lift: false, path([(20, 10, 50), (55, 25, 50)])) }
    @Test func cambiarDeModoEnMitadDeUnArrastreSueltaElBoton() {
        let s = dragging()
        #expect(s.engine.setMode(.raton) == [.up(.left, clicks: 2)])
        #expect(s.engine.buttonUp(time: s.clock).pass == false && !s.engine.buttonPressed)
    }
    @Test func desconectarSueltaElBoton() {
        let s = dragging()
        #expect(s.engine.reset() == [.up(.left, clicks: 2)])
        #expect(!s.engine.buttonPressed && s.engine.contacts.isEmpty)
    }
}

@Suite struct ValoresPorDefecto {
    @Test func rapido160YMenu07() {
        #expect(Settings().fast == 160 && Settings().hold == 0.7)
    }
}

@Suite struct Multimedia {
    @Test func tocarOHacerClicEsPlayPausa() {
        #expect(Sim(.multimedia).run(8, still(20, 50)).out == [.perform(.playPause)])
        for x in [10.0, 45] { #expect(Sim(.multimedia).run(40, press: 10...20, still(x, 50)).out == [.perform(.playPause)]) }
    }
    @Test func deslizarALosLadosCambiaDePistaUnaVez() {
        #expect(Sim(.multimedia).run(40) { [1: (12 + 0.6 * Double($0), 50)] }.out == [.perform(.nextTrack)])
        #expect(Sim(.multimedia).run(40) { [1: (40 - 0.6 * Double($0), 50)] }.out == [.perform(.previousTrack)])
    }
    @Test func deslizarArribaYAbajoSubeYBajaElVolumenPorPasos() { // 24 mm: varios pasos
        let up = Sim(.multimedia).run(40) { [1: (25, 35 + 0.6 * Double($0))] }.out
        let down = Sim(.multimedia).run(40) { [1: (25, 60 - 0.6 * Double($0))] }.out
        #expect(up.count >= 3 && up.count <= 5 && up.allSatisfy { $0 == .perform(.volumeUp) })
        #expect(down.count >= 3 && down.count <= 5 && down.allSatisfy { $0 == .perform(.volumeDown) })
    }
    @Test func apretarYDeslizarSaltaCincoSegundos() { // 15 mm: varios saltos, y soltar no da play
        let go = Sim(.multimedia).run(80, press: 10...70, path([(20, 20, 50), (50, 35, 50)])).out
        let back = Sim(.multimedia).run(80, press: 10...70, path([(20, 35, 50), (50, 20, 50)])).out
        #expect(go.count >= 2 && go.count <= 3 && go.allSatisfy { $0 == .perform(.seekForward) })
        #expect(back.count >= 2 && back.count <= 3 && back.allSatisfy { $0 == .perform(.seekBack) })
        #expect(Sim(.multimedia).run(80, press: 10...70, path([(20, 25, 40), (50, 25, 60)])).out.isEmpty)
    }
    @Test func estaEnElMenu() {
        #expect(MenuPosition(.multimedia).row == 0 && MenuPosition(.multimedia).item == .mode(.multimedia))
    }
}

/// Dos contactos en sitios fijos.
func pair(_ a: Sim.P = (18, 52), _ b: Sim.P = (33, 55)) -> (Int) -> [Int: Sim.P] { { _ in [1: a, 2: b] } }

@Suite struct Opciones {
    func sim(_ change: (inout Settings) -> Void, _ mode: Mode = .mando) -> Sim {
        let s = Sim(mode); change(&s.engine.settings); return s
    }
    @Test func clicSecundarioALaIzquierdaODesactivado() {
        #expect(sim { $0.secondary = .left }.run(40, press: 10...20, still(10, 50)).events == rightClick)
        #expect(sim { $0.secondary = .left }.run(40, press: 10...20, still(44, 50)).events == leftClick)
        #expect(sim { $0.secondary = .off }.run(40, press: 10...20, still(48, 50)).events == leftClick)
        #expect(sim { $0.secondary = .off }.run(10, pair()).events == [])
    }
    @Test func elToqueConDosDedosSeApagaAparte() {
        let off: (inout Settings) -> Void = { $0.twoFingerSecondary = false }
        #expect(sim(off).run(10, pair()).events == [])
        #expect(sim(off).run(40, press: 10...20, still(48, 50)).events == rightClick)
    }
    @Test func unDedoApoyadoFueraDeLaZonaMandaIzquierdo() {
        #expect(Sim(.mando).run(40, press: 10...20) { _ in [1: (12, 50), 2: (44, 52)] }.events == leftClick)
        // Pero el pulgar que agarra por el lado no cuenta.
        #expect(Sim(.mando).run(40, press: 10...20) { _ in [1: (1, 30), 2: (44, 52)] }.events == rightClick)
    }
    @Test func arribaYAbajoAsignables() {
        let up = path([(20, 25, 50), (50, 25, 62)]), down = path([(20, 25, 50), (50, 25, 38)])
        let set: (inout Settings) -> Void = { $0.pressUp = .appExpose; $0.pressDown = .missionControl }
        #expect(sim(set).run(80, press: 10...70, up).out == [.perform(.appExpose)])
        #expect(sim(set).run(80, press: 10...70, down).out == [.perform(.missionControl)])
    }
    @Test func anchoDeLaZonaSecundaria() {
        #expect(Settings().secondaryWidth == 0.3)
        #expect(sim { $0.secondaryWidth = 0.5 }.run(40, press: 10...20, still(30, 50)).events == rightClick)
    }
    @Test func sinTocarParaHacerClic() {
        let off: (inout Settings) -> Void = { $0.tapToClick = false }
        #expect(sim(off).run(8, still(20, 50)).out.isEmpty)
        #expect(sim(off).run(10, pair()).out.isEmpty)
        #expect(sim(off).run(40, press: 10...20, still(20, 50)).events == leftClick)
    }
    @Test func sinArrastreConToques() {
        let s = sim { $0.tapDrag = false }.run(8, still(20, 50))
        s.wait(0.08); s.run(80, path([(20, 20, 50), (70, 36, 50)]))
        #expect(s.events == leftClick && s.moves.allSatisfy { $0.drag == nil })
    }
    @Test func velocidadDelPunteroYDelDesplazamiento() {
        let swipe: (Int) -> [Int: Sim.P] = { [1: (15 + Double($0), 50)] }
        let normal = Sim(.mando).run(18, swipe).travel, double = sim { $0.pointerSpeed = 2 }.run(18, swipe).travel
        #expect(abs(double - 2 * normal) < 1)
        let scroll: (Int) -> [Int: Sim.P] = { [1: (47, 35 + 0.6 * Double($0))] }
        let one = Sim(.mando).run(40, scroll).scrolled, three = sim { $0.scrollSpeed = 3 }.run(40, scroll).scrolled
        #expect(abs(three - 3 * one) < 1)
    }
}

@Suite struct DosDedos {
    @Test func toqueConDosDedosEsClicSecundario() {
        #expect(Sim(.mando).run(10, pair()).events == rightClick)
    }
    @Test func unDedoSeLevantaAntesQueElOtro() {
        let s = Sim(.mando).run(16) { $0 < 8 ? [1: (18, 52), 2: (33, 55)] : [2: (33, 55)] }
        #expect(s.events == rightClick)
    }
    @Test func siSeMuevenOSeQuedanNoEsClic() {
        #expect(Sim(.mando).run(20) { [1: (18 + Double($0), 52), 2: (33 + Double($0), 55)] }.events.isEmpty)
        #expect(Sim(.mando).run(50, pair()).events.isEmpty)
    }
    @Test func agarrarElRatonNoHaceClic() {
        #expect(Sim(.mando).run(8) { _ in [1: (15, 40), 2: (30, 60), 3: (36, 30)] }.out.isEmpty)
        #expect(Sim(.mando).run(8, sensor: true, pair()).out.isEmpty)
    }
    @Test func unDedoDeAgarreNoCuentaComoSegundo() {
        #expect(Sim(.mando).run(10, axis: [2: 16]) { _ in [1: (20, 50), 2: (40, 30)] }.events == leftClick)
    }
    @Test func mantenerDosDedosAbreElMenuYSeEligeDeslizando() {
        let s = Sim(.mando).run(75, lift: false, pair())
        #expect(s.engine.menu?.item == .mode(.mando) && s.events.isEmpty)
        s.run(20) { [1: (18 - min(Double($0), 6), 52), 2: (33 - min(Double($0), 6), 55)] }
        #expect(s.engine.mode == .raton && s.engine.menu == nil && s.out == [.modeChanged(.raton)])
    }
    @Test func abrirConDosDedosYLevantarSinDeslizarNoHaceNada() {
        let s = Sim(.mando).run(90, pair())
        #expect(s.out.isEmpty && s.engine.menu == nil && s.engine.mode == .mando)
    }
    @Test func enModoRatonLosDedosNoAbrenNada() {
        #expect(Sim(.raton).run(90, lift: false, pair()).engine.menu == nil)
    }
}

@Suite struct GuiaEnElMenu {
    @Test func derechaAbreLaGuia() {
        let s = Sim(.mando).run(230, press: 10...220, path([(160, 25, 50), (170, 30.5, 50)]))
        #expect(s.out == [.openGuide] && s.engine.mode == .mando)
    }
}

@Suite struct RatonMoviendose { // la causa medida: los dedos resbalan mientras se mueve el ratón
    let slide: (Int) -> [Int: Sim.P] = { [1: (12 + 0.5 * Double($0), 50)] }
    @Test func losDedosNoMuevenElCursorNiUnPixel() {
        #expect(Sim(.mando).run(60, sensor: true, slide).out.isEmpty)
    }
    @Test func niDesplazanPorElBorde() {
        #expect(Sim(.mando).run(40, sensor: true) { [1: (47, 35 + 0.6 * Double($0))] }.out.isEmpty)
        #expect(Sim(.presentacion).run(40, sensor: true, slide).out.isEmpty)
    }
    @Test func conElClicPulsadoNoHayGestosNiArrastre() {
        #expect(Sim(.mando).run(80, press: 10...70, sensor: true, path([(20, 25, 50), (50, 40, 50)])).moves.isEmpty)
        #expect(!Sim(.mando).run(80, press: 10...70, sensor: true, path([(20, 25, 50), (50, 40, 50)])).out.contains(.perform(.spaceLeft)))
        #expect(afterClick().run(80, press: 10...70, sensor: true, path([(20, 20, 50), (60, 36, 50)])).moves.isEmpty)
    }
    @Test func tocarYMantenerNoEmpiezaUnArrastre() {
        let s = Sim(.mando).run(8, still(20, 50)); s.wait(0.08); s.run(80, sensor: true, path([(30, 20, 50), (70, 36, 50)]))
        #expect(s.events == leftClick && s.moves.isEmpty)
    }
    @Test func alPararElRatonElPulgarVuelveAMoverSinSaltos() {
        let s = Sim(.mando).run(30, sensor: true, lift: false, slide)
        s.wait(0.3); s.run(30, lift: false) { [1: (27 + 0.5 * Double($0), 50)] }
        #expect(s.moves.count > 10 && s.moves.allSatisfy { $0.dx > 0 })
        #expect(s.travel < Sim(.mando).run(30) { [1: (27 + 0.5 * Double($0), 50)] }.travel * 1.1)
    }
    @Test func unTemblorDeUnPuntoNoCongela() {
        let s = Sim(.mando)
        for k in 0..<5 {
            _ = s.engine.sensorMoved(distance: 1, time: s.clock)
            s.run(30, lift: false) { [1: (12 + 0.2 * Double(k * 31 + $0), 50)] }
        }
        #expect(s.moves.count > 100)
    }
}
