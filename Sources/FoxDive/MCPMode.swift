import Foundation
import MaosCore

/// Modo `--mcp`: o Claude Code nos inicia como servidor MCP por stdio;
/// cada chamada vai para o app aberto pelo socket local.
enum MCPMode {
    static func run() -> Never {
        let token = (try? String(contentsOf: AppPaths.tokenFile, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let server = MCPServer(client: HandsSocketClient(path: AppPaths.socket, token: token))
        Task.detached {
            await server.runStdio()
            exit(0)
        }
        dispatchMain()
    }
}
