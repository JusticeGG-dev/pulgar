import AppKit
import GestureCore
import Testing
@testable import Pulgar

@MainActor @Suite struct Escritura {
    let abc = KeyLayout.named("com.apple.keylayout.ABC")!, spanish = KeyLayout.named("com.apple.keylayout.Spanish-ISO")!, french = KeyLayout.named("com.apple.keylayout.French")!
    func chars(_ s: Stroke, _ l: KeyLayout) -> [String] { Typing.events(s, l).filter { $0.type == .keyDown }.map { NSEvent(cgEvent: $0)!.characters! } }

    @Test func elTextoSaleIgualConCualquierDistribucionDelMac() {
        for l in [abc, spanish, french] {
            for s in ["a", "ñ", "Ñ", "á", "Ü", "¿", "¡", "@", "€", "{", " ", "7", "ç"] { #expect(chars(Stroke(.text(s)), l) == [s], "\(s)") }
        }
    }
    @Test func losAtajosVanALaTeclaDeEsaDistribucion() {
        func code(_ s: String, _ l: KeyLayout) -> Int64? {
            Typing.events(Stroke(.text(s), [.command]), l).first { $0.type == .keyDown }?.getIntegerValueField(.keyboardEventKeycode)
        }
        #expect(code("c", abc) == 8 && code("c", spanish) == 8)
        #expect(code("a", abc) == 0 && code("a", french) == 12) // AZERTY: la A está en la tecla Q
        #expect(code("ñ", spanish) == 41)
        #expect(code("ñ", abc) == nil && Typing.events(Stroke(.text("ñ"), [.command]), abc).isEmpty) // y nunca ⌘A por error
    }
    @Test func losModificadoresSeAprietanYSeSueltan() {
        let e = Typing.events(Stroke(.text("z"), [.command, .shift]), abc)
        #expect(e.map(\.type) == [.flagsChanged, .flagsChanged, .keyDown, .keyUp, .flagsChanged, .flagsChanged])
        #expect(e[2].flags.contains([.maskCommand, .maskShift]) && e.last!.flags.intersection([.maskCommand, .maskShift]).isEmpty)
        for s in [Stroke(.text("a")), Stroke(.key(.delete)), Stroke(.key(.left), [.option])] { // nada queda pulsado
            #expect(Typing.events(s, abc).last!.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]).isEmpty)
        }
    }
    @Test func teclasEspeciales() {
        for (k, code) in [(SpecialKey.delete, 51), (.enter, 36), (.tab, 48), (.escape, 53), (.left, 123), (.right, 124), (.down, 125), (.up, 126)] {
            #expect(Typing.events(Stroke(.key(k)), abc).map { $0.getIntegerValueField(.keyboardEventKeycode) } == [Int64(code), Int64(code)])
        }
    }
}

@MainActor @Suite(.serialized) struct PanelDelTeclado {
    static let suite = "pulgar-pruebas-teclado"
    func panel(clean: Bool = true) -> KeyboardPanel {
        let d = UserDefaults(suiteName: Self.suite)!
        if clean { d.removePersistentDomain(forName: Self.suite) }
        return KeyboardPanel(store: d)
    }
    func event(_ type: NSEvent.EventType, _ v: KeyboardView, _ id: String) -> NSEvent {
        let f = v.frame(of: id)!
        return NSEvent.mouseEvent(with: type, location: v.convert(CGPoint(x: f.midX, y: f.midY), to: nil), modifierFlags: [], timestamp: 0,
                                  windowNumber: v.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    @Test func noPuedeQuitarElFocoYSaleSobrePantallaCompleta() {
        let p = panel()
        #expect(!p.canBecomeKey && !p.canBecomeMain && p.styleMask.contains(.nonactivatingPanel) && !p.hidesOnDeactivate)
        #expect(p.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]) && p.level > .floating)
    }
    @Test func tocarUnaTeclaEscribeUnaVezYLaApuntadaSeResalta() {
        let p = panel(), v = p.keyboard; var out: [Stroke] = []; v.type = { out += $0 }
        v.mouseMoved(with: event(.mouseMoved, v, "ñ")); #expect(v.hovered?.id == "ñ")
        v.mouseDown(with: event(.leftMouseDown, v, "ñ")); v.mouseUp(with: event(.leftMouseUp, v, "ñ"))
        v.rightMouseDown(with: event(.rightMouseDown, v, "a")); v.rightMouseUp(with: event(.rightMouseUp, v, "a"))
        #expect(out == [Stroke(.text("ñ")), Stroke(.text("a"))])
    }
    @Test func borrarRepiteAlMantenerYParaAlSoltar() async throws {
        let p = panel(), v = p.keyboard; var n = 0; v.type = { n += $0.count }; v.stillPressed = { true }
        v.mouseDown(with: event(.leftMouseDown, v, "delete")); #expect(n == 1)
        try await Task.sleep(for: .seconds(1.3))
        let held = n; #expect(held > 4)
        v.mouseUp(with: event(.leftMouseUp, v, "delete"))
        try await Task.sleep(for: .seconds(0.3)); #expect(n == held)
        // Salirse de la tecla también la suelta, y una letra no repite.
        v.mouseDown(with: event(.leftMouseDown, v, "left")); v.mouseDragged(with: event(.leftMouseDragged, v, "space"))
        v.mouseDown(with: event(.leftMouseDown, v, "a"))
        try await Task.sleep(for: .seconds(0.8)); #expect(n == held + 2)
        // Si se perdiera el aviso de soltar, tampoco sigue borrando.
        v.stillPressed = { false }; v.mouseDown(with: event(.leftMouseDown, v, "delete"))
        try await Task.sleep(for: .seconds(0.8)); #expect(n == held + 3)
    }
    @Test func recuerdaSitioYTamañoTrasReiniciar() {
        let p = panel(), first = p.startFrame()
        let screen = KeyboardPanel.screen(for: first)
        #expect(screen.contains(first))
        let moved = NSRect(x: screen.minX + 30, y: screen.minY + 40, width: 800, height: 340)
        p.keyboard.onFrame(moved, true)
        #expect(p.frame == moved && panel(clean: false).startFrame() == moved)
        p.keyboard.onFrame(moved.offsetBy(dx: 90000, dy: 0), true) // soltarlo fuera lo devuelve a la pantalla
        #expect(NSScreen.screens.contains { $0.frame.contains(p.frame) })
    }
    @Test func lasZonasEspecialesCoincidenConLoDibujado() {
        let v = panel().keyboard, keys = v.spots.filter { $0.1 == .repeatKey }.map(\.0)
        for id in ["delete", "left", "up", "down", "right"] { #expect(keys.contains(v.frame(of: id)!)) }
        #expect(v.spots.filter { $0.1 == .handle }.count == 2 && v.spots.allSatisfy { v.bounds.contains($0.0) })
    }
}

/// El camino real con el teclado abierto, de los dedos a los eventos que salen. Mismo grupo: comparten Controller.
extension ClicEnRaton {
    private static let everywhere = CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6)
    /// Desliza por la izquierda y devuelve cuánto se ha desplazado.
    private func slide(_ c: Controller, keyboard: Bool) async throws -> (Double, [Bool]) {
        var sent = 0.0, asked: [Bool] = []
        c.intercept { if $0.type == .scrollWheel { sent += $0.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) } }
        c.onPassThrough = { asked.append($0) }
        c.setConnected(true); c.setReady(true); c.setMode(.mando, why: "prueba")
        var s = GestureCore.Settings(); s.scrollEdge = .left; c.apply(s, naturalScroll: false)
        c.setKeyboard(keyboard ? Self.everywhere : nil, [])
        let t = ProcessInfo.processInfo.systemUptime
        for i in 0...40 {
            if i == 20 { try await Task.sleep(for: .milliseconds(80)) }
            c.frame([Touch(id: 1, x: 6, y: 35 + 0.6 * Double(i))], time: t + Double(i) / 90)
        }
        c.frame([], time: t + 0.5)
        try await Task.sleep(for: .milliseconds(80))
        c.setKeyboard(nil, []); c.setMode(.raton, why: "prueba"); c.onPassThrough = nil; c.intercept(nil)
        return (sent, asked)
    }
    @Test func deslizarConElCursorSobreElTecladoDesplazaLoDeDebajo() async throws {
        let c = Controller.shared
        let (plain, none) = try await slide(c, keyboard: false), (over, asked) = try await slide(c, keyboard: true)
        #expect(plain > 50 && none.isEmpty)
        #expect(abs(over - plain) <= 2, "\(over) \(plain)") // no se pierde nada mientras el teclado se aparta
        #expect(asked == [true, false])                      // se aparta y vuelve
    }
    @Test func elRegistroNoGuardaPorDondeSeEscribe() {
        let c = Controller.shared; var lines: [String] = []
        c.intercept { _ in }; c.setConnected(true); c.setReady(true); c.setMode(.mando, why: "prueba"); c.recordTouches = true
        c.setKeyboard(Self.everywhere, [])
        log.mirror = { lines.append($0) }
        let t = ProcessInfo.processInfo.systemUptime
        for i in 0...20 { c.frame([Touch(id: 1, x: 15 + Double(i), y: 50)], time: t + Double(i) / 90) }
        c.type(Typing.events(Stroke(.text("ñ")), KeyLayout.named("com.apple.keylayout.ABC")!))
        #expect(!lines.contains { $0.hasPrefix("F ") || $0.contains("CURSOR") || $0.contains("ñ") }, "\(lines)")
        c.setKeyboard(nil, []); c.frame([Touch(id: 1, x: 36, y: 50)], time: t + 0.3)
        #expect(lines.contains { $0.hasPrefix("F ") }) // fuera del teclado, como siempre
        log.mirror = nil; c.setMode(.raton, why: "prueba"); c.intercept(nil)
    }
}
