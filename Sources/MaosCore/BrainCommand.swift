import Foundation

public struct Choice: Sendable {
    public let id: String
    public let label: String
}

/// Modelos que o usuário pode escolher para o Fox. Vazio = o padrão do Claude Code.
public let foxModels = [
    Choice(id: "", label: "Padrão do Claude Code"),
    Choice(id: "fable", label: "Fable 5.2 (o mais capaz)"),
    Choice(id: "claude-opus-5-5", label: "Opus 5.5"),
    Choice(id: "claude-sonnet-5-5", label: "Sonnet 5.5 (equilibrado)"),
    Choice(id: "claude-haiku-5-5", label: "Haiku 5.5 (o mais rápido)"),
]

/// Níveis de esforço. Mais esforço pensa mais e responde mais devagar.
public let foxEfforts = [
    Choice(id: "", label: "Padrão do Claude Code"),
    Choice(id: "low", label: "Baixo (mais rápido)"),
    Choice(id: "medium", label: "Médio"),
    Choice(id: "high", label: "Alto"),
    Choice(id: "xhigh", label: "Muito alto"),
    Choice(id: "max", label: "Máximo (mais lento)"),
]

public let forbiddenBuiltins = ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit"]

public func brainArguments(
    permissions: Permissions, connectorTools: [String: [String]], mcpConfigPath: String,
    resume: String?, model: String?, memory: String = ""
) -> [String] {
    let allowed = permissions.allowedTools(connectorTools: connectorTools).filter { !forbiddenBuiltins.contains($0) }
    var a = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--strict-mcp-config", "--mcp-config", mcpConfigPath, "--permission-mode", "dontAsk",
        "--disallowedTools", forbiddenBuiltins.joined(separator: ","),
        "--tools", permissions.builtinTools().joined(separator: ","),
        "--allowedTools", allowed.joined(separator: ","),
        "--append-system-prompt", systemPrompt + memory,
    ]
    // Só valores da lista viram argumento: um arquivo de configurações mexido não injeta nada.
    if let model {
        a += ["--model", model]
    } else if !permissions.model.isEmpty, foxModels.contains(where: { $0.id == permissions.model }) {
        a += ["--model", permissions.model]
    }
    if !permissions.effort.isEmpty, foxEfforts.contains(where: { $0.id == permissions.effort }) {
        a += ["--effort", permissions.effort]
    }
    if let resume { a += ["--resume", resume] }
    return a
}

public func userMessageLine(_ text: String) -> String {
    let obj: [String: Any] = ["type": "user", "message": ["role": "user", "content": text]]
    let data = try! JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    return String(decoding: data, as: UTF8.self) + "\n"
}

public let interruptLine =
    #"{"type":"control_request","request_id":"stop","request":{"subtype":"interrupt"}}"# + "\n"

/// Configuração MCP do cérebro: as mãos e os conectores que o usuário liberou.
public func mcpConfig(handsExecutable: String, userServers: [String: Any], permissions: Permissions) -> [String: Any] {
    var servers: [String: Any] = ["maos": ["command": handsExecutable, "args": ["--mcp"]]]
    for (name, cfg) in userServers where (permissions.connectors[name] ?? .off) != .off {
        servers[name] = cfg
    }
    return ["mcpServers": servers]
}
