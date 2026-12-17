import Testing
@testable import MaosCore

@Test func parsesInit() {
    let ok = #"{"type":"system","subtype":"init","session_id":"s1","mcp_servers":[{"name":"maos","status":"connected"}]}"#
    #expect(parseBrainLine(ok) == [.started(sessionId: "s1", handsConnected: true)])
    let bad = #"{"type":"system","subtype":"init","session_id":"s1","mcp_servers":[{"name":"maos","status":"failed"}]}"#
    #expect(parseBrainLine(bad) == [.started(sessionId: "s1", handsConnected: false)])
}

@Test func parsesToolUseAsStatus() {
    let l = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"mcp__maos__open_app","input":{"name":"Calculadora"}}]}}"#
    #expect(parseBrainLine(l) == [.status("Abrindo Calculadora…")])
}

@Test func parsesTextAndResult() {
    let t = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Pronto."}]}}"#
    #expect(parseBrainLine(t) == [.text("Pronto.")])
    let r = #"{"type":"result","subtype":"success","is_error":false,"result":"Feito: 96"}"#
    #expect(parseBrainLine(r) == [.finished(text: "Feito: 96", isError: false)])
}

@Test func authErrorBecomesFriendly() {
    let r = #"{"type":"result","subtype":"success","is_error":true,"result":"Invalid API key · Please run /login"}"#
    #expect(parseBrainLine(r) == [.finished(text: "Entre de novo: rode `claude auth login` no Terminal.", isError: true)])
}

@Test func rateLimitBecomesFriendly() {
    let f = friendlyError("Claude usage limit reached. Your limit will reset at 5pm")
    #expect(f.hasPrefix("Limite de uso do Claude atingido"))
    #expect(f.contains("5pm"))
}

@Test func ignoresGarbage() {
    for l in ["", "not json", #"{"type":"weird"}"#, "{"] { #expect(parseBrainLine(l) == []) }
}

@Test func describesTools() {
    #expect(describeTool(name: "mcp__maos__screenshot", input: [:]) == "Olhando a tela…")
    #expect(describeTool(name: "mcp__maos__key", input: ["combo": "cmd+space"]) == "Teclando cmd+space…")
    #expect(describeTool(name: "mcp__maos__press", input: ["title": "Salvar"]) == "Clicando em \"Salvar\"…")
    #expect(describeTool(name: "mcp__gmail__search_threads", input: [:]) == "Usando search_threads…")
}

@Test func initReportsConnectorTools() {
    let l = #"{"type":"system","subtype":"init","session_id":"s1","tools":["mcp__maos__click","mcp__Neon__run_sql","mcp__Neon__list_projects"],"mcp_servers":[{"name":"maos","status":"connected"}]}"#
    #expect(parseBrainLine(l) == [.started(sessionId: "s1", handsConnected: true),
                                  .tools(["Neon": ["list_projects", "run_sql"]])])
}

@Test func connectorConfigCopiesOnlyGrantedServers() {
    var p = Permissions()
    p.connectors = ["Neon": .read, "railway": .off]
    let user: [String: Any] = ["Neon": ["command": "npx", "args": ["neon"]], "railway": ["command": "rw"], "x": ["command": "y"]]
    let cfg = mcpConfig(handsExecutable: "/app/FoxDive", userServers: user, permissions: p)
    let servers = cfg["mcpServers"] as! [String: Any]
    #expect(Set(servers.keys) == ["maos", "Neon"])
    #expect((servers["maos"] as! [String: Any])["args"] as! [String] == ["--mcp"])
}
