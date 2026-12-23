import Foundation

/// Registro de diagnóstico en ~/Library/Logs/Pulgar.log. El del arranque anterior queda en Pulgar.anterior.log.
final class Log: @unchecked Sendable {
    static let shared = Log()
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Pulgar.log")
    private let queue = DispatchQueue(label: "registro")
    private let handle: FileHandle?
    private let start = Date()
    private var bytes = 0
    var mirror: ((String) -> Void)?       // solo pruebas

    private init() {
        // Las capturas y las pruebas no tocan el registro: puede haber una copia de la app escribiendo en él.
        guard Bundle.main.bundleIdentifier == "io.github.justicegg-dev.pulgar", !CommandLine.arguments.contains(where: { $0.hasPrefix("--captura") }) else { handle = nil; return }
        let old = Self.url.deletingLastPathComponent().appendingPathComponent("Pulgar.anterior.log")
        _ = rename(Self.url.path, old.path)
        FileManager.default.createFile(atPath: Self.url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        handle = try? FileHandle(forWritingTo: Self.url)
    }
    func callAsFunction(_ text: String) {
        mirror?(text)
        let t = Date().timeIntervalSince(start)
        queue.async {
            guard self.bytes < 20_000_000, let data = String(format: "%8.3f %@\n", t, text).data(using: .utf8) else { return }
            self.bytes += data.count
            try? self.handle?.write(contentsOf: data)
        }
    }
    func flush() { queue.sync {} }
}
let log = Log.shared
