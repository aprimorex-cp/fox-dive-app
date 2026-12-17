import Foundation

public enum BrainEvent: Equatable, Sendable {
    case started(sessionId: String, handsConnected: Bool)
    case status(String)
    case text(String)
    case finished(text: String, isError: Bool)
    /// Ferramentas dos conectores, por servidor, vistas no início da sessão.
    case tools([String: [String]])
    /// Um pedido foi entregue ao Claude Code e começou.
    case turnStarted
}

public func parseBrainLine(_ line: String) -> [BrainEvent] {
    guard let data = line.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let type = obj["type"] as? String else { return [] }
    switch type {
    case "system":
        guard obj["subtype"] as? String == "init", let sid = obj["session_id"] as? String else { return [] }
        let servers = obj["mcp_servers"] as? [[String: Any]] ?? []
        let ok = servers.contains { $0["name"] as? String == "maos" && $0["status"] as? String == "connected" }
        var events: [BrainEvent] = [.started(sessionId: sid, handsConnected: ok)]
        var byServer: [String: [String]] = [:]
        for t in obj["tools"] as? [String] ?? [] where t.hasPrefix("mcp__") && !t.hasPrefix("mcp__maos__") {
            let parts = t.components(separatedBy: "__")
            guard parts.count >= 3 else { continue }
            byServer[parts[1], default: []].append(parts[2...].joined(separator: "__"))
        }
        if !byServer.isEmpty { events.append(.tools(byServer.mapValues { $0.sorted() })) }
        return events
    case "assistant":
        let blocks = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
        return blocks.compactMap { b in
            switch b["type"] as? String {
            case "text":
                guard let t = b["text"] as? String, !t.isEmpty else { return nil }
                return .text(t)
            case "tool_use":
                return .status(describeTool(name: b["name"] as? String ?? "", input: b["input"] as? [String: Any] ?? [:]))
            default: return nil
            }
        }
    case "result":
        let isError = obj["is_error"] as? Bool ?? (obj["subtype"] as? String != "success")
        let text = obj["result"] as? String ?? ""
        return [.finished(text: isError ? friendlyError(text) : text, isError: isError)]
    default:
        return []
    }
}

public func describeTool(name: String, input: [String: Any]) -> String {
    let short = name.components(separatedBy: "__").last ?? name
    let str = { (k: String) in input[k] as? String ?? "" }
    switch name {
    case "mcp__maos__screenshot": return "Olhando a tela…"
    case "mcp__maos__ui_elements": return "Lendo a janela…"
    case "mcp__maos__press": return str("title").isEmpty ? "Clicando…" : "Clicando em \"\(str("title"))\"…"
    case "mcp__maos__click": return "Clicando…"
    case "mcp__maos__type": return "Digitando…"
    case "mcp__maos__key": return "Teclando \(str("combo"))…"
    case "mcp__maos__open_app": return "Abrindo \(str("name"))…"
    case "mcp__maos__quit_app": return "Fechando \(str("name"))…"
    case "mcp__maos__confirm": return "Esperando sua resposta…"
    case "WebSearch": return "Pesquisando na web…"
    case "WebFetch": return "Lendo uma página…"
    default: return "Usando \(short)…"
    }
}

public func friendlyError(_ text: String) -> String {
    let low = text.lowercased()
    if low.contains("usage limit") || low.contains("rate limit") || low.contains("limit reached") {
        return "Limite de uso do Claude atingido — tente de novo mais tarde (\(text.prefix(160)))"
    }
    if low.contains("api key") || low.contains("/login") || low.contains("authenticat") || low.contains("not logged in") {
        return "Entre de novo: rode `claude auth login` no Terminal."
    }
    return String(text.prefix(160))
}
