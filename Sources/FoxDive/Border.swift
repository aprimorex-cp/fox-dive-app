import AppKit

/// Borda colorida em volta da tela principal enquanto o Claude está no controle.
@MainActor
final class Border {
    private var window: NSPanel?

    func show() {
        guard let screen = NSScreen.screens.first else { return }
        if window == nil {
            // Painel sem ativação: é o tipo de janela que o macOS mostra sobre apps em tela cheia.
            let w = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = true
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let v = NSView()
            v.wantsLayer = true
            v.layer?.borderColor = NSColor.systemOrange.withAlphaComponent(0.8).cgColor
            v.layer?.borderWidth = 4
            w.contentView = v
            window = w
        }
        window?.setFrame(screen.frame, display: true)
        window?.orderFrontRegardless()
    }

    func hide() { window?.orderOut(nil) }
}
