import AppKit
import ApplicationServices
import SwiftUI

/// Lo que enseña la ventana de estado. Solo se publica cuando algo cambia:
/// redibujar sin motivo puede cancelar un clic a medias.
struct Health: Equatable {
    var mouse = false, accessibility = false, inputMonitoring = false, blocking = false
    var mode = "Ratón"
    var missing: [String] {
        [(accessibility, "Accesibilidad"), (inputMonitoring, "Monitorización de entrada")].filter { !$0.0 }.map(\.1)
    }
    @MainActor static func current() -> Health {
        let state = Controller.shared.state
        return Health(mouse: state.connected, accessibility: AXIsProcessTrusted(), inputMonitoring: CGPreflightListenEventAccess(),
                      blocking: EventTap.shared.active, mode: state.mode.rawValue)
    }
}

@MainActor final class HealthModel: ObservableObject {
    @Published private(set) var health = Health()
    func refresh() {
        let new = Health.current()
        if new != health { health = new }
    }
}

struct StatusView: View {
    @ObservedObject var model: HealthModel
    var openPane: (String) -> Void, openSettings: () -> Void, relaunch: () -> Void, quit: () -> Void

    var body: some View {
        let h = model.health
        let ready = h.mouse && h.accessibility && h.blocking
        VStack(alignment: .leading, spacing: 14) {
            Label(ready ? "En marcha" : "Falta algo", systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2.bold()).foregroundStyle(ready ? .green : .orange)
            Divider()
            row(h.mouse, "Magic Mouse", h.mouse ? "conectado" : "no conectado: enciéndelo")
            permission(h.accessibility, "Accesibilidad", "Privacy_Accessibility")
            permission(h.inputMonitoring, "Monitorización de entrada", "Privacy_ListenEvent")
            if !h.missing.isEmpty {
                Text("Actívalo en Ajustes del Sistema. Si Pulgar ya sale activado, quítalo de la lista con «−», añádelo de nuevo y pulsa «Reiniciar la app».")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text("Modo actual: \(h.mode)")
            Label("El icono con forma de ratón está arriba, en la barra de menús. Desde ahí se cambia de modo. ⌃⌥⌘M vuelve a Ratón.", systemImage: "computermouse")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Ajustes…", action: openSettings).buttonStyle(BigButtonStyle())
            HStack(spacing: 16) {
                Button("Reiniciar la app", action: relaunch).buttonStyle(BigButtonStyle())
                Button("Salir", action: quit).buttonStyle(BigButtonStyle())
            }
        }
        .padding(20).frame(width: 460)
    }
    private func row(_ ok: Bool, _ title: String, _ detail: String) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(ok ? .green : .red)
            Text(title).bold()
            Text(detail).foregroundStyle(.secondary)
            Spacer()
        }
    }
    private func permission(_ ok: Bool, _ title: String, _ pane: String) -> some View {
        HStack {
            row(ok, title, ok ? "concedido" : "falta")
            if !ok { Button("Abrir ajustes") { openPane(pane) }.controlSize(.large) }
        }
    }
}
