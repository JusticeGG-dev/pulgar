import AppKit
import GestureCore
import SwiftUI

let modeIcons: [Mode: String] = [.raton: "computermouse", .mando: "cursorarrow", .presentacion: "play.rectangle", .multimedia: "playpause"]

struct RingView: View {
    var progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(.black.opacity(0.45), lineWidth: 9)
            Circle().stroke(.white.opacity(0.35), lineWidth: 5)
            Circle().trim(from: 0, to: progress).stroke(.white, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
        }.padding(8)
    }
}

struct MenuView: View {
    var position: MenuPosition
    var keyboardOpen = false
    private func icon(_ item: MenuItem) -> String {
        switch item { case let .mode(m): modeIcons[m]!; case .guide: "questionmark.circle"; case .keyboard: keyboardOpen ? "keyboard.chevron.compact.down" : "keyboard" }
    }
    private func title(_ item: MenuItem) -> String {
        switch item { case let .mode(m): m.rawValue; case .guide: "Guía"; case .keyboard: keyboardOpen ? "Quitar teclado" : "Teclado" }
    }
    var body: some View {
        VStack(spacing: 8) {
            ForEach(MenuPosition.rows.indices, id: \.self) { r in
                HStack(spacing: 8) {
                    if MenuPosition.rows[r].count == 2 { Color.clear.frame(width: 118, height: 74) } // Presentación queda bajo Mando
                    ForEach(MenuPosition.rows[r].indices, id: \.self) { c in
                        let item = MenuPosition.rows[r][c], on = position.item == item
                        VStack(spacing: 5) {
                            Image(systemName: icon(item)).font(.system(size: 24))
                            Text(title(item)).font(.system(size: 14, weight: .medium))
                        }
                        .frame(width: 118, height: 74)
                        .foregroundStyle(on ? .black : .white)
                        .background(RoundedRectangle(cornerRadius: 14).fill(on ? .white : .white.opacity(0.12)))
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color(white: 0.1).opacity(0.92)))
        .frame(width: 420, height: 290)
    }
}

struct NoticeView: View {
    var mode: Mode
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: modeIcons[mode]!).font(.system(size: 28))
            Text("Modo \(mode.rawValue)").font(.system(size: 22, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 26).padding(.vertical, 18)
        .background(Capsule().fill(Color(white: 0.1).opacity(0.92)))
        .frame(width: 360, height: 80)
    }
}

/// Ventanas sin borde que no reciben clics ni roban el foco, también sobre pantalla completa.
@MainActor final class Overlays {
    private let ring = panel(64, 64), menu = panel(420, 290), notice = panel(360, 80)
    private let ringHost = NSHostingView(rootView: RingView(progress: 0))
    private let menuHost = NSHostingView(rootView: MenuView(position: MenuPosition(.raton)))
    private let noticeHost = NSHostingView(rootView: NoticeView(mode: .raton))
    private var shownMenu: MenuPosition?
    private var hideNotice: DispatchWorkItem?

    init() { ring.contentView = ringHost; menu.contentView = menuHost; notice.contentView = noticeHost }

    private static func panel(_ w: CGFloat, _ h: CGFloat) -> NSPanel {
        let p = NSPanel(contentRect: .init(x: 0, y: 0, width: w, height: h), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
        p.level = .screenSaver; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return p
    }
    private func screen(at point: NSPoint) -> NSRect {
        (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }
    func update(_ state: UIState) {
        let mouse = NSEvent.mouseLocation
        if let progress = state.ring {
            ringHost.rootView = RingView(progress: progress)
            ring.setFrameOrigin(.init(x: mouse.x - 32, y: mouse.y - 32))
            if !ring.isVisible { ring.orderFrontRegardless() }
        } else if ring.isVisible { ring.orderOut(nil) }
        if let position = state.menu {
            if position != shownMenu { menuHost.rootView = MenuView(position: position, keyboardOpen: KeyboardPanel.shared.isVisible) }
            if shownMenu == nil { // se coloca una vez, centrado en el cursor y sin salirse
                let f = screen(at: mouse)
                menu.setFrameOrigin(.init(x: min(max(mouse.x - 210, f.minX), f.maxX - 420), y: min(max(mouse.y - 145, f.minY), f.maxY - 290)))
                menu.orderFrontRegardless()
            }
        } else if shownMenu != nil { menu.orderOut(nil) }
        shownMenu = state.menu
    }
    func announce(_ mode: Mode) {
        noticeHost.rootView = NoticeView(mode: mode)
        let f = screen(at: NSEvent.mouseLocation)
        notice.setFrameOrigin(.init(x: f.midX - 180, y: f.minY + f.height * 0.16))
        notice.orderFrontRegardless()
        hideNotice?.cancel()
        let work = DispatchWorkItem { [notice] in notice.orderOut(nil) }
        hideNotice = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}

/// Dibuja los elementos flotantes a un PNG, para revisar su aspecto sin ponerlos en pantalla.
@MainActor func captureViews(to path: String) {
    var keys = MenuPosition(.mando); keys.move(dx: 0, dy: -1); keys.move(dx: 1, dy: 0)
    let view = VStack(spacing: 12) {
        HStack { RingView(progress: 0.6).frame(width: 64, height: 64); MenuView(position: MenuPosition(.mando)); MenuView(position: keys) }
        NoticeView(mode: .presentacion)
    }.padding(10).background(.teal)
    let renderer = ImageRenderer(content: view); renderer.scale = 2
    try? NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
