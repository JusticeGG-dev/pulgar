import AppKit

/// Retroceder y avanzar 5 s. No hay una tecla multimedia para eso, así que depende de la app:
/// las que dejan leer y cambiar la posición reciben el salto exacto, incluso en segundo plano;
/// en los navegadores e IINA se manda la flecha, que solo llega si están delante.
enum Seek {
    enum Target: Equatable { case script(String), arrow, none }
    static let players = ["com.spotify.client", "com.apple.Music", "com.apple.TV"]
    static let quickTime = "com.apple.QuickTimePlayerX"
    static let arrows: Set<String> = ["com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "org.mozilla.firefox",
                                      "company.thebrowser.Browser", "com.microsoft.edgemac", "com.colliderli.iina"]
    private static let queue = DispatchQueue(label: "saltos")

    static func target(front: String?, running: Set<String>) -> Target {
        if let front {
            if players.contains(front) || front == quickTime { return .script(front) }
            if arrows.contains(front) { return .arrow }
        }
        return players.first(where: running.contains).map(Target.script) ?? .none
    }
    static func script(_ id: String, _ seconds: Int) -> String {
        if id == quickTime {
            return "tell application id \"\(id)\" to tell document 1 to set current time to my limit((current time) + (\(seconds)))\n" + limit
        }
        return "tell application id \"\(id)\" to set player position to my limit((player position) + (\(seconds)))\n" + limit
    }
    private static let limit = "on limit(x)\nif x < 0 then return 0\nreturn x\nend limit"

    static func run(_ seconds: Int, arrow: @escaping () -> Void) {
        DispatchQueue.main.async {
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let target = target(front: front, running: running)
            log("Salto de \(seconds) s: delante \(front ?? "?"), vía \(target)")
            switch target {
            case .arrow: arrow()
            case .none: NSSound.beep()
            case let .script(id):
                queue.async { // aparte: la primera vez macOS pregunta y espera respuesta
                    let task = Process(), errors = Pipe()
                    task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                    task.arguments = ["-e", script(id, seconds)]
                    task.standardError = errors; task.standardOutput = FileHandle.nullDevice
                    guard (try? task.run()) != nil else { return }
                    let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    task.waitUntilExit()
                    if task.terminationStatus != 0 { log("Salto fallido: \(message.trimmingCharacters(in: .whitespacesAndNewlines))") }
                }
            }
        }
    }
}
