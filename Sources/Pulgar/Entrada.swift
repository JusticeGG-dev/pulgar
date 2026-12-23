import AppKit
import Carbon.HIToolbox
import CMultitouch
import GestureCore

private let magicProducts: Set<Int> = [0x030D, 0x0269, 0x0323]

private func isMagicMouse(service: io_service_t) -> (Bool, String) {
    func property(_ key: String) -> Any? {
        IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }
    let name = property("Product") as? String ?? "?"
    let product = property("ProductID") as? Int ?? 0
    return (magicProducts.contains(product) || name.contains("Magic Mouse"), "\(name) 0x\(String(product, radix: 16))")
}

// MARK: - Lectura táctil

/// Lee los contactos del Magic Mouse y se vuelve a enganchar si se desconecta.
final class TouchReader: @unchecked Sendable {
    static let shared = TouchReader()
    private var device: MTDeviceRef?
    private var entry: UInt64 = 0      // cambia en cada reconexión
    private var keep: CFArray?

    private let callback: MTContactCallback = { _, pointer, count, time, _ in
        let size = TouchReader.shared.dimensions
        let touches = UnsafeBufferPointer(start: pointer, count: Int(count)).filter { $0.state == 4 || $0.state == 5 }.map {
            Touch(id: Int($0.identifier), x: Double($0.normalized.position.x) * size.width,
                  y: Double($0.normalized.position.y) * size.height, size: Double($0.zTotal), axis: Double($0.majorAxis))
        }
        Controller.shared.frame(touches, time: time)
        return 0
    }
    private var dimensions = (width: 51.5, height: 90.6) // mm

    func restart() { stop(); poll() }
    private func stop() {
        if let d = device { MTUnregisterContactFrameCallback(d, callback); MTDeviceStop(d) }
        device = nil; entry = 0; keep = nil
    }
    func poll() {
        guard let list = MTDeviceCreateList()?.takeRetainedValue() else { return }
        var found: MTDeviceRef?, foundEntry: UInt64 = 0
        for i in 0..<CFArrayGetCount(list) {
            let d = UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(list, i)!)
            if MTDeviceIsBuiltIn(d) { continue }
            var family: Int32 = 0
            MTDeviceGetFamilyID(d, &family)
            let service = MTDeviceGetService(d)
            guard isMagicMouse(service: service).0 || family == 112 || family == 113 else { continue }
            found = d
            IORegistryEntryGetRegistryEntryID(service, &foundEntry)
        }
        if foundEntry == entry { return }
        stop()
        guard let d = found else { log("Magic Mouse desconectado"); Controller.shared.setConnected(false); return }
        device = d; entry = foundEntry; keep = list
        var w: Int32 = 0, h: Int32 = 0
        MTDeviceGetSensorSurfaceDimensions(d, &w, &h)
        if w > 0, h > 0 { dimensions = (Double(w) / 100, Double(h) / 100) }
        Controller.shared.setConnected(true, width: dimensions.width, height: dimensions.height)
        MTRegisterContactFrameCallback(d, callback)
        let result = MTDeviceStart(d, 0)
        log("Magic Mouse conectado, superficie \(w)x\(h), inicio \(result)")
    }
}

// MARK: - Bloqueo de los eventos del Magic Mouse

final class EventTap: @unchecked Sendable {
    static let shared = EventTap()
    private var port: CFMachPort?
    private var senders: [UInt64: Bool] = [:] // solo se toca desde el hilo del tap

    var active: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    /// Crea el tap si hay permiso y no existe. Devuelve si está activo.
    @discardableResult func start() -> Bool {
        if let port {
            if !CGEvent.tapIsEnabled(tap: port), AXIsProcessTrusted() { CGEvent.tapEnable(tap: port, enable: true) }
            return active && AXIsProcessTrusted()
        }
        // 29-32: gestos del sistema (no documentados)
        let types: [UInt64] = [1, 2, 3, 4, 5, 6, 7, 22, 25, 26, 27, 29, 30, 31, 32]
        let mask = types.reduce(UInt64(0)) { $0 | (1 << $1) }
        guard AXIsProcessTrusted(), let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, _ in EventTap.shared.handle(type, event) }, userInfo: nil) else { return false }
        port = tap
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            log("Tap activo")
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            log("Tap desactivado (\(type.rawValue))")
            if let port, AXIsProcessTrusted() { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == ownMark { return Unmanaged.passUnretained(event) }
        let magic = isFromMagicMouse(event)
        let pass = SensorTest.shared.active ? SensorTest.shared.filter(type, event, fromMagicMouse: magic)
                                            : Controller.shared.filter(type, event, fromMagicMouse: magic)
        return pass ? Unmanaged.passUnretained(event) : nil
    }
    private func isFromMagicMouse(_ event: CGEvent) -> Bool {
        var id: UInt64 = 0
        if let hid = CGEventCopyIOHIDEvent(event) {
            id = IOHIDEventGetSenderID(hid)
            Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(hid)).release()
        }
        if id == 0 { id = UInt64(bitPattern: event.getIntegerValueField(CGEventField(rawValue: 87)!)) } // arrastres
        if id == 0 { return false }
        if let known = senders[id] { return known }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let result = isMagicMouse(service: service)
        senders[id] = result.0
        log("Dispositivo \(result.1): Magic Mouse=\(result.0)")
        return result.0
    }
}

// MARK: - Atajo de emergencia

@MainActor func installEmergencyHotKey() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        Controller.shared.setMode(.raton, why: "atajo de emergencia")
        DispatchQueue.main.async { SensorTest.shared.finish("Cortada") }
        return noErr
    }, 1, &spec, nil, nil)
    var ref: EventHotKeyRef?
    let r = RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey | cmdKey),
                                EventHotKeyID(signature: 0x50554C47, id: 1), GetApplicationEventTarget(), 0, &ref)
    log("Atajo ⌃⌥⌘M registrado: \(r == noErr)")
}
