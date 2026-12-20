import Foundation
import Testing
@testable import MaosCore

func value(after flag: String, in args: [String]) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

@Test func argsLockDownPermissions() {
    let p = Permissions()
    let a = brainArguments(permissions: p, connectorTools: [:], mcpConfigPath: "/x/mcp.json", resume: nil, model: nil)
    let head = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                "--strict-mcp-config", "--mcp-config", "/x/mcp.json", "--permission-mode", "dontAsk",
                "--disallowedTools", "Bash,Edit,Write,MultiEdit,NotebookEdit"]
    #expect(Array(a.prefix(head.count)) == head)
    #expect(value(after: "--tools", in: a) == "")
    #expect(value(after: "--allowedTools", in: a) == p.allowedTools(connectorTools: [:]).joined(separator: ","))
    #expect(value(after: "--append-system-prompt", in: a) == systemPrompt)
    #expect(!a.contains("--model"))
    #expect(!a.contains("--resume"))

    var w = Permissions()
    w.web = true
    let b = brainArguments(permissions: w, connectorTools: [:], mcpConfigPath: "/x", resume: "abc", model: "sonnet")
    #expect(value(after: "--tools", in: b) == "WebSearch,WebFetch")
    #expect(Array(b.suffix(2)) == ["--resume", "abc"])
    #expect(value(after: "--model", in: b) == "sonnet")
}

@Test func argsExcludeForbiddenEvenIfConnectorNamedBash() {
    var p = Permissions()
    p.connectors["x"] = .readWrite
    let a = brainArguments(permissions: p, connectorTools: ["x": ["Bash"]], mcpConfigPath: "/x", resume: nil, model: nil)
    let allowed = value(after: "--allowedTools", in: a)!.split(separator: ",").map(String.init)
    for bad in ["Bash", "Edit", "Write", "MultiEdit", "NotebookEdit"] { #expect(!allowed.contains(bad)) }
}

@Test func promptHasRules() {
    for s in ["confirm", "ui_elements", "Nunca use o Terminal", "senhas", "80 passos", "instrução"] {
        #expect(systemPrompt.contains(s), "faltou \(s)")
    }
}

@Test func promptMentionsReferences() { #expect(systemPrompt.contains("ref_guardar")) }

@Test func userMessageLineIsSingleLineJSON() throws {
    let line = userMessageLine("abre a\nCalculadora")
    #expect(line.filter { $0 == "\n" }.count == 1)
    #expect(line.hasSuffix("\n"))
    let obj = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
    let msg = obj["message"] as! [String: Any]
    #expect(obj["type"] as? String == "user")
    #expect(msg["content"] as? String == "abre a\nCalculadora")
}
