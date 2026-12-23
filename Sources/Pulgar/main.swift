import AppKit

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "--captura"), i + 1 < args.count { captureViews(to: args[i + 1]); exit(0) }
    if let i = args.firstIndex(of: "--captura-ajustes"), i + 1 < args.count { captureSettings(to: args[i + 1]); exit(0) }
    if let i = args.firstIndex(of: "--captura-guia"), i + 1 < args.count { captureGuide(to: args[i + 1]); exit(0) }
    if let i = args.firstIndex(of: "--captura-raton"), i + 1 < args.count { captureMouse(to: args[i + 1]); exit(0) }
    if let i = args.firstIndex(of: "--captura-teclado"), i + 1 < args.count { captureKeyboard(to: args[i + 1]); exit(0) }
    if args.contains(where: { $0.hasPrefix("--captura") }) { print("Captura desconocida"); exit(2) } // nunca abrir la app
    if let i = args.firstIndex(of: "--demo-teclado"), i + 1 < args.count { demoKeyboard(log: args[i + 1]) } // no vuelve
    // Una sola copia: dos taps a la vez se estorban.
    if let id = Bundle.main.bundleIdentifier,
       NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
        DistributedNotificationCenter.default().postNotificationName(AppDelegate.showStatusRequest, object: nil, userInfo: nil, deliverImmediately: true)
        exit(0)
    }
    migrateSettings()
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
