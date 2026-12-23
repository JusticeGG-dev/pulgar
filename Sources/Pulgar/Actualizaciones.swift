import AppKit
import Sparkle

/// El controlador de Sparkle pide dos clics (instalar y, ya descargado, instalar y reiniciar).
/// Con el primero basta.
final class OneClickDriver: SPUStandardUserDriver {
    @objc(showReadyToInstallAndRelaunch:) func installNow(_ reply: @escaping (SPUUserUpdateChoice) -> Void) { reply(.install) }
}

/// Actualizaciones dentro de la app: se comprueba al abrir, una vez al día y desde el menú.
/// Sparkle solo instala lo que venga firmado con la clave de `SUPublicEDKey`.
@MainActor final class Updates: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private var updater: SPUUpdater?
    private(set) var newVersion: String?

    var available: Bool { updater != nil }

    func start() {
        // Sin feed (swift run, pruebas) no hay nada que comprobar.
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let driver = OneClickDriver(hostBundle: .main, delegate: self)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        do { try updater.start() } catch { log("Actualizaciones no disponibles: \(error.localizedDescription)"); return }
        self.updater = updater
        updater.checkForUpdatesInBackground()
    }
    func check() {
        NSApp.activate(ignoringOtherApps: true)
        updater?.checkForUpdates()
    }

    func updater(_: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        newVersion = item.displayVersionString
        log("Hay una versión nueva: \(item.displayVersionString)")
    }
    func updaterDidNotFindUpdate(_: SPUUpdater) { newVersion = nil; log("Actualizaciones: al día") }
    func updater(_: SPUUpdater, didAbortWithError error: any Error) { log("Actualizaciones: \(error.localizedDescription)") }
    func updater(_: SPUUpdater, willInstallUpdate item: SUAppcastItem) { log("Instalando \(item.displayVersionString)") }

    // La app vive en la barra de menús: sin esto el aviso saldría detrás de todo.
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverWillHandleShowingUpdate(_: Bool, forUpdate _: SUAppcastItem, state _: SPUUserUpdateState) {
        NSApp.activate(ignoringOtherApps: true)
    }
}
