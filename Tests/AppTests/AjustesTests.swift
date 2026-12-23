import Foundation
import GestureCore
import Testing
@testable import Pulgar

@MainActor @Suite(.serialized) struct AjustesGuardados {
    /// Un almacén propio por prueba: nunca los ajustes reales.
    func store(_ values: [String: Any] = [:]) -> UserDefaults {
        let name = "pulgar-pruebas-ajustes", d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        for (k, v) in values { d.set(v, forKey: k) }
        return d
    }
    func prefs(_ d: UserDefaults) -> Preferences { Preferences(store: d, live: false) }

    @Test func deFabricaLaZonaEstaALaDerecha() {
        let p = prefs(store())
        #expect(p.scrollEdge == .right && p.scrollEdgeWidth == 0.2 && p.secondary == .right)
    }
    @Test func quienActualizaConservaLoSuyo() { // los datos exactos de una 1.4 en uso
        let old: [String: Any] = ["fast": 160.0, "hold": 0.7, "natural": true, "pointerSpeed": 1.0, "pressDown": "showDesktop", "pressUp": "missionControl", "record": true,
                                  "rightFrom": 0.4, "scrollEdge": "right", "scrollEdgeWidth": 0.2, "scrollSpeed": 1.0, "secondary": "right", "secondaryWidth": 0.2,
                                  "slow": 6.0, "tapDrag": true, "tapToClick": true, "twoFinger": true]
        let p = prefs(store(old)), s = p.engineSettings
        #expect(s.scrollEdge == .right && s.scrollEdgeWidth == 0.2 && s.secondary == .right && s.secondaryWidth == 0.2 && s.scrollSpeed == 1 && p.natural)
        for (raw, side) in [("left", Side.left), ("off", .off)] {
            let q = prefs(store(["scrollEdge": raw, "natural": false, "scrollEdgeWidth": 0.35, "scrollSpeed": 2.5]))
            #expect(q.scrollEdge == side && !q.natural && q.scrollEdgeWidth == 0.35 && q.scrollSpeed == 2.5 && q.secondary == .right)
        }
    }
    @Test func todoSobreviveAUnReinicio() {
        for side in Side.allCases {
            let d = store(), p = prefs(d)
            p.scrollEdge = side; p.scrollEdgeWidth = 0.3; p.scrollSpeed = 1.75; p.natural = false; p.secondary = .left
            let q = prefs(d)
            #expect(q.scrollEdge == side && q.scrollEdgeWidth == 0.3 && q.scrollSpeed == 1.75 && !q.natural && q.secondary == .left)
            #expect(q.engineSettings == p.engineSettings)
        }
    }
    @Test func cambiarUnLadoNoTocaElOtro() {
        let p = prefs(store())
        p.scrollEdge = .left; #expect(p.secondary == .right)
        p.secondary = .left; p.scrollEdge = .both; #expect(p.secondary == .left)
    }
    @Test func datosEstropeadosNoDejanZonasImposibles() {
        let p = prefs(store(["scrollEdge": "arriba", "scrollEdgeWidth": 7.0, "secondaryWidth": -1.0]))
        #expect(p.scrollEdge == .right && p.scrollEdgeWidth == 0.4 && p.secondaryWidth == 0.1)
    }
}
