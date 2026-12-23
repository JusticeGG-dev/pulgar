import AppKit
import ApplicationServices
import GestureCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private var overlays: Overlays!
    private var settingsWindow: NSWindow?
    private var guideWindow: NSWindow?
    private var testWindow: NSWindow?
    private var mode = Mode.raton
    private var signals: [DispatchSourceSignal] = []
    private var statusWindow: NSWindow?
    private let health = HealthModel()
    private let updates = Updates()
    static let showStatusRequest = Notification.Name("io.github.justicegg-dev.pulgar.mostrar")

    func applicationDidFinishLaunching(_: Notification) {
        overlays = Overlays()
        _ = Preferences.shared
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(); menu.delegate = self; menu.autoenablesItems = false
        item.menu = menu
        Controller.shared.onUI = { [weak self] state in MainActor.assumeIsolated { self?.update(state) } }
        Controller.shared.onGuide = { [weak self] in MainActor.assumeIsolated { self?.toggleGuide() } }
        Controller.shared.onKeyboard = { [weak self] in MainActor.assumeIsolated { self?.toggleKeyboard() } }
        Controller.shared.onPassThrough = { on in MainActor.assumeIsolated { KeyboardPanel.shared.passThrough(on) } }
        update(Controller.shared.state)

        // Pide los permisos; macOS muestra sus propios diálogos.
        let ax = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        let listen = CGRequestListenEventAccess()
        log("Permisos: accesibilidad=\(ax) monitorización=\(listen) dock=\(Dock.available)")

        installEmergencyHotKey()
        TouchReader.shared.poll()
        check()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { TouchReader.shared.poll(); (NSApp.delegate as? AppDelegate)?.check() }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.showStatusRequest, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.showStatus() }
        }
        showStatus()
        updates.start()
        // Para pedir la prueba desde la terminal: --prueba-sensor abre la ventana; --rapida la recorre sola.
        if CommandLine.arguments.contains("--prueba-sensor") {
            openSensorTest()
            if CommandLine.arguments.contains("--rapida") { SensorTest.shared.start(seconds: 0.3, lead: 0.5) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            log("Al despertar: reconectar"); TouchReader.shared.restart()
        }
        // Al cerrar desde fuera, soltar lo que hubiera pulsado.
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
    }
    func applicationWillTerminate(_: Notification) {
        SensorTest.shared.finish("Cortada")
        Controller.shared.setMode(.raton, why: "salir")
        log("Salir"); log.flush()
    }
    // Doble clic sobre la app cuando ya está abierta.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool { showStatus(); return false }

    func showStatus() {
        health.refresh()
        if statusWindow == nil {
            let view = StatusView(model: health, openPane: { [weak self] in self?.open($0) }, openSettings: { [weak self] in self?.openSettings() },
                                  relaunch: { [weak self] in self?.relaunch() }, quit: { NSApp.terminate(nil) })
            let host = NSHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            let w = NSWindow(contentViewController: host)
            w.title = "Pulgar"; w.styleMask = [.titled, .closable, .miniaturizable]; w.isReleasedWhenClosed = false
            w.layoutIfNeeded(); w.center()
            statusWindow = w
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.refreshStatus() }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        statusWindow?.deminiaturize(nil)
        statusWindow?.makeKeyAndOrderFront(nil)
        statusWindow?.orderFrontRegardless()
        log("Ventana de estado a la vista")
    }
    private func refreshStatus() { if statusWindow?.isVisible == true { health.refresh() } }
    private func relaunch() {
        // Se abre una copia nueva cuando esta ya ha salido (la app solo permite una).
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }

    private var wasReady: Bool?
    private func check() {
        let ready = EventTap.shared.start()
        if ready != wasReady { wasReady = ready; Controller.shared.setReady(ready); log("Listo: \(ready)"); update(Controller.shared.state) }
    }
    private func update(_ state: UIState) {
        overlays.update(state)
        CursorWatch.shared.set(active: state.mode != .raton && Preferences.shared.record)
        let warning = !(state.connected && (wasReady ?? false))
        let image = NSImage(systemSymbolName: modeIcons[state.mode]!, accessibilityDescription: "Pulgar: \(state.mode.rawValue)")
        item.button?.image = image
        item.button?.appearsDisabled = warning
        if state.mode != mode { mode = state.mode; overlays.announce(state.mode) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let state = Controller.shared.state, ready = EventTap.shared.active && AXIsProcessTrusted()
        func add(_ title: String, _ action: Selector? = nil, enabled: Bool = true) -> NSMenuItem {
            let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self; i.isEnabled = enabled && action != nil
            return i
        }
        _ = add(state.connected ? "Magic Mouse conectado" : "Magic Mouse desconectado")
        if !ready { _ = add("Dar permiso de Accesibilidad…", #selector(openAccessibility)) }
        if !CGPreflightListenEventAccess() { _ = add("Dar permiso de Monitorización de entrada…", #selector(openListen)) }
        menu.addItem(.separator())
        for m in Mode.allCases {
            let i = add(m.rawValue, #selector(choose(_:)), enabled: ready || m == .raton)
            i.representedObject = m.rawValue
            i.state = state.mode == m ? .on : .off
        }
        _ = add("Volver a Ratón: ⌃⌥⌘M")
        menu.addItem(.separator())
        let keys = add("Teclado", #selector(toggleKeyboard), enabled: ready || KeyboardPanel.shared.isVisible)
        keys.state = KeyboardPanel.shared.isVisible ? .on : .off
        _ = add("Estado y permisos…", #selector(showStatusFromMenu))
        _ = add("Guía…", #selector(openGuide))
        _ = add("Prueba del sensor…", #selector(openSensorTest))
        _ = add("Ajustes…", #selector(openSettings))
        _ = add(updates.newVersion.map { "Hay una versión nueva (\($0))…" } ?? "Buscar actualizaciones…", #selector(checkForUpdates), enabled: updates.available)
        _ = add("Salir", #selector(quit))
    }
    @objc private func choose(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let m = Mode(rawValue: raw) { Controller.shared.setMode(m, why: "menú de la barra") }
    }
    @objc private func toggleKeyboard() {
        KeyboardPanel.shared.toggle()
        // En Presentación y Multimedia no hay cursor con el que llegar a las teclas.
        let mode = Controller.shared.state.mode
        if KeyboardPanel.shared.isVisible, mode == .presentacion || mode == .multimedia { Controller.shared.setMode(.mando, why: "abrir el teclado") }
    }
    @objc private func showStatusFromMenu() { showStatus() }
    @objc private func openAccessibility() { open("Privacy_Accessibility") }
    @objc private func openListen() { open("Privacy_ListenEvent") }
    private func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
    @objc private func openSettings() {
        if settingsWindow?.isVisible != true { // se crea cada vez: el ratón virtual solo vive a la vista
            let host = FirstClickHost(rootView: SettingsView(p: .shared, close: { [weak self] in self?.settingsWindow?.close() }))
            let w = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentView = host
            w.title = "Ajustes de Pulgar"; w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in Controller.shared.watch(nil) }
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    /// Desde el menú radial se abre y, si ya estaba, se cierra: así vale en modos sin cursor.
    private func toggleGuide() {
        if guideWindow?.isVisible == true { guideWindow?.close() } else { openGuide() }
    }
    @objc private func openGuide() {
        guideWindow?.close()
        let host = FirstClickHost(rootView: GuideView(p: .shared, close: { [weak self] in self?.guideWindow?.close() }, mode: Controller.shared.state.mode))
        let w = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.contentView = host
        w.title = "Guía de Pulgar"; w.isReleasedWhenClosed = false; w.level = .floating
        w.center()
        guideWindow = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
    @objc private func openSensorTest() {
        if testWindow == nil {
            let host = FirstClickHost(rootView: SensorTestView(close: { [weak self] in self?.testWindow?.close() }))
            let w = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.contentView = host
            w.title = "Prueba del sensor"; w.isReleasedWhenClosed = false; w.level = .floating
            w.center()
            testWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        testWindow?.makeKeyAndOrderFront(nil)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func checkForUpdates() { updates.check() }
}
