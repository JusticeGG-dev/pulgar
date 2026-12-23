import Foundation
import Testing
@testable import Pulgar

/// Quien usaba «Magic Mouse Air» conserva sus ajustes al pasar a Pulgar.
@Suite(.serialized) struct Migracion {
    let old = "pulgar-pruebas-antiguo", new = "pulgar-pruebas-nuevo"
    func stores(_ values: [String: Any], _ present: [String: Any] = [:]) -> UserDefaults {
        let o = UserDefaults(suiteName: old)!, n = UserDefaults(suiteName: new)!
        o.removePersistentDomain(forName: old); n.removePersistentDomain(forName: new)
        for (k, v) in values { o.set(v, forKey: k) }
        for (k, v) in present { n.set(v, forKey: k) }
        return n
    }

    @Test func copiaLoGuardado() {
        let n = stores(["secondary": "left", "scrollSpeed": 2.5, "tapDrag": false])
        migrateSettings(from: old, to: n)
        #expect(n.string(forKey: "secondary") == "left" && n.double(forKey: "scrollSpeed") == 2.5 && n.object(forKey: "tapDrag") as? Bool == false)
    }
    @Test func noPisaLoQueYaSeHaCambiadoEnPulgar() {
        let n = stores(["secondary": "left"], ["secondary": "off"])
        migrateSettings(from: old, to: n)
        #expect(n.string(forKey: "secondary") == "off")
    }
    @Test func soloUnaVez() { // borrar un ajuste en Pulgar no debe resucitar el antiguo
        let n = stores(["secondary": "left"])
        migrateSettings(from: old, to: n)
        n.removeObject(forKey: "secondary")
        migrateSettings(from: old, to: n)
        #expect(n.string(forKey: "secondary") == nil)
    }
    @Test func sinAplicacionAntiguaNoHaceNada() {
        let n = stores([:])
        migrateSettings(from: old, to: n)
        #expect(n.string(forKey: "secondary") == nil)
    }
}
