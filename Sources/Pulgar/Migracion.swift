import Foundation

/// La app se llamaba «Magic Mouse Air»: la primera vez que arranca Pulgar trae lo que había guardado.
/// Lo que ya se haya cambiado en Pulgar manda sobre lo antiguo.
func migrateSettings(from old: String = "local.magicmouseair", to store: UserDefaults = .standard) {
    let done = "settingsMigrated"
    guard !store.bool(forKey: done) else { return }
    for (key, value) in UserDefaults.standard.persistentDomain(forName: old) ?? [:] where store.object(forKey: key) == nil {
        store.set(value, forKey: key)
    }
    store.set(true, forKey: done)
}
