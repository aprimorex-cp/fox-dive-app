import AppKit
import SwiftUI

/// Ícone na barra de menus e ciclo de vida do app.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = Controller()
    var status: NSStatusItem!
    var hotkeys: Hotkeys?
    var windows: [String: NSWindow] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
        if CommandLine.arguments.contains("--demo") { controller.runDemo() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "hand.point.up.left.fill", accessibilityDescription: "Fox Dive")
        let menu = NSMenu()
        menu.addItem(item("Falar (⌥ Espaço)", #selector(voice)))
        menu.addItem(item("Digitar (⌃ Espaço)", #selector(text)))
        menu.addItem(.separator())
        menu.addItem(item("Configurações…", #selector(settings)))
        menu.addItem(item("Histórico", #selector(history)))
        menu.addItem(item("Base de conhecimento do Fox…", #selector(notebook)))
        menu.addItem(item("Vocabulário da voz", #selector(vocabulary)))
        menu.addItem(item("Nova conversa", #selector(newConversation)))
        menu.addItem(.separator())
        menu.addItem(item("Sair", #selector(quit)))
        status.menu = menu
        hotkeys = Hotkeys(
            voice: { [weak self] in Task { @MainActor in self?.controller.toggleVoice() } },
            text: { [weak self] in Task { @MainActor in self?.controller.openInput() } })
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc func voice() { controller.toggleVoice() }
    @objc func text() { controller.openInput() }
    @objc func newConversation() { controller.newConversation() }
    @objc func settings() { open("settings", "Permissões", SettingsView()) }
    @objc func notebook() { controller.openNotebook() }
    @objc func vocabulary() { controller.openVocabulary() }
    @objc func history() { open("history", "Histórico", HistoryView()) }

    @objc func quit() {
        controller.quit()
        NSApp.terminate(nil)
    }

    private func open<V: View>(_ key: String, _ title: String, _ view: V) {
        let w = windows[key] ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: view.environmentObject(controller)))
            w.title = title
            w.isReleasedWhenClosed = false
            windows[key] = w
            return w
        }()
        NSApp.activate(ignoringOtherApps: true)
        w.center()
        w.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) { controller.quit() }
}
