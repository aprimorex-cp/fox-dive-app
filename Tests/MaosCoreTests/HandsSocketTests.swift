import Foundation
import Testing
@testable import MaosCore

func tempSocket() -> String { "/tmp/maos-\(UUID().uuidString.prefix(8)).sock" }

@Test func socketRoundTrip() async throws {
    let path = tempSocket()
    let server = HandsSocketServer(path: path, token: "t") { tool, args in
        HandsReply(text: "\(tool):\(args["x"] as? Int ?? -1)", imageJPEGBase64: nil, isError: false)
    }
    try server.start()
    defer { server.stop() }
    let r = await HandsSocketClient(path: path, token: "t").call(tool: "click", args: ["x": 5])
    #expect(r.text == "click:5")
    #expect(!r.isError)
    let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as! Int
    #expect(mode == 0o600)
}

@Test func socketRejectsBadToken() async throws {
    let path = tempSocket()
    let server = HandsSocketServer(path: path, token: "t") { _, _ in HandsReply(text: "no", imageJPEGBase64: nil, isError: false) }
    try server.start()
    defer { server.stop() }
    let r = await HandsSocketClient(path: path, token: "x").call(tool: "click", args: [:])
    #expect(r.isError)
    #expect(r.text == "Token inválido")
}

@Test func clientWithoutServerSaysAppClosed() async {
    let r = await HandsSocketClient(path: tempSocket(), token: "t").call(tool: "apps", args: [:])
    #expect(r.isError)
    #expect(r.text.contains("não está aberto"))
}
