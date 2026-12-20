import Foundation

enum AppPaths {
    static let support: URL = {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/FoxDive", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static var socket: String { support.appendingPathComponent("hands.sock").path }
    static var tokenFile: URL { support.appendingPathComponent("hands.token") }
    static var settings: URL { support.appendingPathComponent("settings.json") }
    static var mcpConfig: URL { support.appendingPathComponent("mcp.json") }
    /// Vocabulário da voz: palavras que o ditado erra.
    static var vocabulary: URL { support.appendingPathComponent("vocabulario.txt") }
    /// Caderno de lições do Fox.
    static var notebook: URL { support.appendingPathComponent("memoria.md") }
    /// Base de conhecimento do Fox: um documento .md por assunto.
    static var knowledge: URL { support.appendingPathComponent("conhecimento", isDirectory: true) }
    /// Quanto dura cada ferramenta do Fox (uma linha por chamada).
    static var toolTimes: URL { support.appendingPathComponent("ferramentas-tempos.log") }
    /// Consumo do motor de visão, uma linha a cada 10 s com ele ligado.
    static var motorLog: URL { support.appendingPathComponent("motor-consumo.log") }
    /// Biblioteca de referências do Fox: imagens-objetivo e o índice `referencias.json`.
    static var references: URL { support.appendingPathComponent("referencias", isDirectory: true) }
    /// Pasta onde o cérebro roda: as sessões dele ficam separadas das outras do Claude Code.
    static let brainFolder: URL = {
        let url = support.appendingPathComponent("cerebro", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// Lê o token; se não existir, cria um aleatório com permissão 0600.
    static func token() -> String {
        if let t = try? String(contentsOf: tokenFile, encoding: .utf8), !t.isEmpty {
            return t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        FileManager.default.createFile(atPath: tokenFile.path, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
        return t
    }

    static func writeMCPConfig(executable: String) throws {
        let cfg: [String: Any] = ["mcpServers": ["maos": ["command": executable, "args": ["--mcp"]]]]
        let data = try JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted])
        try data.write(to: mcpConfig, options: .atomic)
    }

    static func claudeExecutable() -> String {
        let home = NSHomeDirectory()
        let candidates = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? candidates[0]
    }
}
