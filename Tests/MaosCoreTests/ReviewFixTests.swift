import Foundation
import Testing
@testable import MaosCore

// C2: abrir caminhos não pode furar a proibição de apps nem rodar scripts.
@Test func openPathRefusesForbiddenAppsAndScripts() {
    let p = Permissions()
    let terminalApp = PathInfo(isDirectory: true, appBundleId: "com.apple.Terminal", isExecutable: false, opensWithBundleId: nil)
    #expect(Policy.openPathRefusal(path: "/System/Applications/Utilities/Terminal.app/", info: terminalApp, permissions: p) != nil)
    let file = PathInfo(isDirectory: false, appBundleId: nil, isExecutable: false, opensWithBundleId: "com.apple.TextEdit")
    for path in ["/tmp/x.command", "/tmp/x.terminal", "/tmp/x.tool", "/tmp/x.sh", "/tmp/a.scpt", "/tmp/a.workflow", "/tmp/a.shortcut"] {
        #expect(Policy.openPathRefusal(path: path, info: file, permissions: p) != nil, "\(path)")
    }
    let exe = PathInfo(isDirectory: false, appBundleId: nil, isExecutable: true, opensWithBundleId: nil)
    #expect(Policy.openPathRefusal(path: "/bin/zsh", info: exe, permissions: p) != nil)
    let viaTerminal = PathInfo(isDirectory: false, appBundleId: nil, isExecutable: false, opensWithBundleId: "com.apple.Terminal")
    #expect(Policy.openPathRefusal(path: "/tmp/estranho.xyz", info: viaTerminal, permissions: p) != nil)
    let folder = PathInfo(isDirectory: true, appBundleId: nil, isExecutable: true, opensWithBundleId: nil)
    #expect(Policy.openPathRefusal(path: "/Users/alguem/Downloads", info: folder, permissions: p) == nil)
    let pdf = PathInfo(isDirectory: false, appBundleId: nil, isExecutable: false, opensWithBundleId: "com.apple.Preview")
    #expect(Policy.openPathRefusal(path: "/tmp/a.pdf", info: pdf, permissions: p) == nil)
}

@Test func onlyWebURLsOpen() {
    #expect(Policy.isWebURL("https://g1.globo.com"))
    #expect(Policy.isWebURL("http://x.com"))
    #expect(!Policy.isWebURL("file:///bin/zsh"))
    #expect(!Policy.isWebURL("x-man-page://ls"))
}

// I3: apps que rodam comandos ficam proibidos por padrão.
@Test func defaultsForbidScriptingApps() {
    let f = Permissions().forbiddenApps
    for id in ["com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.shortcuts"] { #expect(f.contains(id), "\(id)") }
    #expect(Policy.check(tool: "open_app", args: ["name": "Editor de Scripts"], frontmostBundleId: nil,
                         permissions: Permissions(), stopped: false) != nil)
}

// I1: um pedido logo depois de parar não pode receber o resultado do pedido interrompido.
@Test func requestAfterStopGetsItsOwnResult() async throws {
    let box = Box()
    let body = """
    for line in sys.stdin:
        m = json.loads(line)
        if m.get("type") == "control_request":
            time.sleep(0.3)
            out({"type":"result","subtype":"error_during_execution","is_error":True,"result":"interrupted"})
        elif m["message"]["content"] != "lento":
            out({"type":"result","subtype":"success","is_error":False,"result":"eco: " + m["message"]["content"]})
    """
    let brain = makeBrain(try fakeCLI(body), box, grace: 2)
    defer { brain.shutdown() }
    brain.send("lento")
    await waitUntil { box.snapshot.contains(.started(sessionId: "s1", handsConnected: true)) }
    brain.stop()
    brain.send("b")
    #expect(brain.busy)
    await waitUntil { box.snapshot.contains(.finished(text: "eco: b", isError: false)) }
    let finished = box.snapshot.filter { if case .finished = $0 { true } else { false } }
    // A parada é absorvida pelo pedido novo: nada de "Parado." por cima do pedido em andamento.
    #expect(finished == [.finished(text: "eco: b", isError: false)])
}

// I5: enquanto espera a confirmação do usuário, o vigia não derruba o pedido.
@Test func pausedWatchdogDoesNotFire() async throws {
    let box = Box()
    let brain = makeBrain(try fakeCLI("sys.stdin.readline()\ntime.sleep(30)"), box, watchdog: 0.3)
    defer { brain.shutdown() }
    brain.send("x")
    brain.setWatchdogPaused(true)
    try await Task.sleep(nanoseconds: 900_000_000)
    #expect(brain.busy)
    brain.setWatchdogPaused(false)
    await waitUntil(3) { !brain.busy }
    #expect(!brain.busy)
}

// C1: responder a um cliente que já desconectou não pode derrubar o app (SIGPIPE).
@Test func serverSurvivesClientThatHungUp() async throws {
    let path = tempSocket()
    let server = HandsSocketServer(path: path, token: "t") { _, _ in
        try? await Task.sleep(nanoseconds: 300_000_000)
        return HandsReply(text: String(repeating: "x", count: 200_000))
    }
    try server.start()
    defer { server.stop() }
    // Cliente que envia e fecha sem ler.
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    noSigPipe(fd)  // o próprio teste não deve morrer; o que se testa é o servidor
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        for (i, b) in path.utf8.enumerated() { raw[i] = b }
    }
    let rc = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    #expect(rc == 0)
    let req = #"{"token":"t","tool":"apps","argsJSON":"{}"}"# + "\n"
    _ = req.withCString { write(fd, $0, strlen($0)) }
    close(fd)
    try await Task.sleep(nanoseconds: 700_000_000)
    let r = await HandsSocketClient(path: path, token: "t").call(tool: "apps", args: [:])
    #expect(!r.isError)
}
