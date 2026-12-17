import Foundation

public struct HandsReply: Codable, Sendable, Equatable {
    public var text: String
    public var imageJPEGBase64: String?
    public var isError: Bool

    public init(text: String, imageJPEGBase64: String? = nil, isError: Bool = false) {
        self.text = text
        self.imageJPEGBase64 = imageJPEGBase64
        self.isError = isError
    }
}

public protocol HandsClient {
    func call(tool: String, args: [String: Any]) async -> HandsReply
}

public final class MCPServer {
    let client: HandsClient

    public init(client: HandsClient) { self.client = client }

    public func handle(_ line: String) async -> String? {
        guard let data = line.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let id = req["id"], !(id is NSNull) else { return nil }
        let method = req["method"] as? String ?? ""
        let params = req["params"] as? [String: Any] ?? [:]
        let result: [String: Any]
        switch method {
        case "initialize":
            result = ["protocolVersion": "2025-06-18", "capabilities": ["tools": [:]],
                      "serverInfo": ["name": "maos", "version": "1.0"]]
        case "ping":
            result = [:]
        case "tools/list":
            result = ["tools": toolCatalog]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            let r = await client.call(tool: name, args: args)
            var content: [[String: Any]] = [["type": "text", "text": r.text]]
            if let img = r.imageJPEGBase64 { content.append(["type": "image", "mimeType": "image/jpeg", "data": img]) }
            result = ["content": content, "isError": r.isError]
        default:
            return encode(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
        }
        return encode(["jsonrpc": "2.0", "id": id, "result": result])
    }

    func encode(_ o: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self)
    }

    /// Laço de stdio: uma mensagem JSON-RPC por linha.
    public func runStdio() async {
        while let line = readLine(strippingNewline: true) {
            if line.isEmpty { continue }
            if let out = await handle(line) {
                FileHandle.standardOutput.write(Data((out + "\n").utf8))
            }
        }
    }
}
