import AppKit
import Carbon.HIToolbox
import GestureCore

/// Qué tecla da cada carácter en la distribución activa del Mac: los atajos (⌘C) van por tecla, no por letra.
struct KeyLayout {
    typealias Place = (code: CGKeyCode, shift: Bool)
    var places: [String: Place] = [:]

    /// Solo desde el hilo principal.
    static func current() -> KeyLayout {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() else { return KeyLayout() }
        return KeyLayout(source)
    }
    static func named(_ id: String) -> KeyLayout? {
        let list = TISCreateInputSourceList([kTISPropertyInputSourceID: id] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource]
        return list?.first.map(KeyLayout.init)
    }
    private init() {}
    private init(_ source: TISInputSource) {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for shift in [false, true] {
                for code in UInt16(0)...50 where code != 36 && code != 48 { // sin Intro ni Tab ni el teclado numérico
                    var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
                    let r = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), shift ? UInt32(shiftKey >> 8) : 0, UInt32(LMGetKbdType()),
                                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars)
                    guard r == noErr, length > 0 else { continue }
                    let s = String(utf16CodeUnits: chars, count: length)
                    if places[s] == nil { places[s] = (code, shift) }
                }
            }
        }
    }
}

extension Modifier {
    var flag: CGEventFlags { switch self { case .shift: .maskShift; case .control: .maskControl; case .option: .maskAlternate; case .command: .maskCommand } }
    fileprivate var code: CGKeyCode { switch self { case .shift: 56; case .control: 59; case .option: 58; case .command: 55 } }
}
extension SpecialKey {
    var code: CGKeyCode {
        switch self {
        case .delete: 51; case .enter: 36; case .tab: 48; case .escape: 53
        case .left: 123; case .right: 124; case .down: 125; case .up: 126
        }
    }
    var isArrow: Bool { [.left, .right, .up, .down].contains(self) }
}

/// Convierte una pulsación del teclado virtual en eventos de teclado del sistema.
enum Typing {
    private static let source = CGEventSource(stateID: .privateState) // sin mezclarse con lo que haya apretado de verdad

    static func events(_ stroke: Stroke, _ layout: KeyLayout) -> [CGEvent] {
        var mods = stroke.modifiers, flags: CGEventFlags = [], code: CGKeyCode = 0, text: String?
        switch stroke.what {
        case let .key(k):
            code = k.code
            if k.isArrow { flags = [.maskNumericPad, .maskSecondaryFn] }
        case let .text(s):
            let place = layout.places[s]
            if mods.isEmpty { // texto: vale para cualquier distribución, aunque no tenga esa letra
                code = place?.code ?? 0; text = s
                if place?.shift == true { flags = .maskShift }
            } else { // atajo: sin una tecla para ese signo no se manda nada (el código 0 sería la A)
                guard let place else { return [] }
                code = place.code
                if place.shift { mods.insert(.shift) }
            }
        }
        var out: [CGEvent] = []
        func add(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags, _ text: String? = nil) {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
            e.flags = flags
            if let text { let u = Array(text.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
            out.append(e)
        }
        // Los modificadores se aprietan y se sueltan de verdad: nada queda pulsado (⌘Tab lo necesita).
        let order = Modifier.allCases.filter(mods.contains)
        var on: CGEventFlags = []
        for m in order { on.insert(m.flag); add(m.code, true, on) }
        add(code, true, flags.union(on), text); add(code, false, flags.union(on), text)
        for m in order.reversed() { on.remove(m.flag); add(m.code, false, on) }
        return out
    }
}
