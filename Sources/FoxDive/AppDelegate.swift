import AppKit
import SwiftUI
import MaosCore

/// Ícone na barra de menus e ciclo de vida do app.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let controller = Controller()
    var status: NSStatusItem!
    var hotkeys: Hotkeys?
    var windows: [String: NSWindow] = [:]
    /// O app terminou de abrir. Com o app fechado, o macOS entrega o endereço da Siri antes disso.
    private var launched = false
    private var listenWhenLaunched = false
    /// Linhas do medidor do motor de visão no menu (a segunda some com o motor parado).
    private var motorItems: [NSMenuItem] = []
    /// Linha da biblioteca de referências, logo abaixo do medidor.
    private let referencesItem: NSMenuItem = {
        let i = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }()
    /// Atualiza o medidor a cada 1 s enquanto o menu está aberto.
    private var motorTimer: Timer?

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
        motorItems = (0..<2).map { _ in
            let i = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            i.isEnabled = false
            return i
        }
        motorItems.forEach(menu.addItem)
        menu.addItem(referencesItem)
        refreshMotorLines()
        referencesItem.title = controller.referenceLibraryLine()
        menu.addItem(.separator())
        menu.addItem(item("Sair", #selector(quit)))
        menu.delegate = self
        status.menu = menu
        hotkeys = Hotkeys(
            voice: { [weak self] in Task { @MainActor in self?.controller.toggleVoice() } },
            text: { [weak self] in Task { @MainActor in self?.controller.openInput() } })
        launched = true
        if listenWhenLaunched {
            listenWhenLaunched = false
            controller.startVoice()
        }
    }

    // MARK: - Medidor do motor de visão

    private func refreshMotorLines() {
        let lines = MotorMeter.menuLines(controller.motorReading())
        for (i, item) in motorItems.enumerated() {
            item.title = i < lines.count ? lines[i] : ""
            item.isHidden = i >= lines.count
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMotorLines()
        referencesItem.title = controller.referenceLibraryLine()
    }

    func menuWillOpen(_ menu: NSMenu) {
        motorTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMotorLines() }
        }
        // O menu aberto roda no modo de acompanhar eventos; um temporizador comum não dispararia.
        RunLoop.main.add(t, forMode: .eventTracking)
        motorTimer = t
    }

    func menuDidClose(_ menu: NSMenu) {
        motorTimer?.invalidate()
        motorTimer = nil
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    /// foxdive://ouvir, aberto por um atalho da Siri: começa a ouvir.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { AppLink.command($0) == .listen }) else { return }
        // "E aí, Siri, liga o Fox" com o app fechado: o endereço chega antes de o app abrir; espera ele abrir.
        if launched { controller.startVoice() } else { listenWhenLaunched = true }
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
