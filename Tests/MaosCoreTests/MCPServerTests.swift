import Foundation
import Testing
@testable import MaosCore

struct FakeClient: HandsClient {
    var reply = HandsReply(text: "ok", imageJPEGBase64: "QUJD", isError: false)
    func call(tool: String, args: [String: Any]) async -> HandsReply { reply }
}

func json(_ s: String?) -> [String: Any] {
    try! JSONSerialization.jsonObject(with: Data(s!.utf8)) as! [String: Any]
}

@Test func initializeAnswers() async {
    let r = json(await MCPServer(client: FakeClient()).handle(#"{"jsonrpc":"2.0","id":7,"method":"initialize","params":{}}"#))
    #expect(r["id"] as? Int == 7)
    let info = (r["result"] as! [String: Any])["serverInfo"] as! [String: Any]
    #expect(info["name"] as? String == "maos")
}

@Test func toolsListHasCatalog() async {
    let r = json(await MCPServer(client: FakeClient()).handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#))
    let tools = (r["result"] as! [String: Any])["tools"] as! [[String: Any]]
    #expect(Set(tools.map { $0["name"] as! String }) == Set(Permissions.handsTools.keys))
    #expect(tools.allSatisfy { ($0["inputSchema"] as? [String: Any])?["type"] as? String == "object" })
}

@Test func toolsCallForwardsAndReturnsImage() async {
    let r = json(await MCPServer(client: FakeClient()).handle(
        #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"screenshot","arguments":{}}}"#))
    let res = r["result"] as! [String: Any]
    let content = res["content"] as! [[String: Any]]
    #expect(content.count == 2)
    #expect(content[1]["type"] as? String == "image")
    #expect(content[1]["data"] as? String == "QUJD")
    #expect(res["isError"] as? Bool == false)
}

@Test func unknownMethodErrors() async {
    let r = json(await MCPServer(client: FakeClient()).handle(#"{"jsonrpc":"2.0","id":3,"method":"nope"}"#))
    #expect((r["error"] as! [String: Any])["code"] as? Int == -32601)
}

@Test func notificationGetsNoReply() async {
    #expect(await MCPServer(client: FakeClient()).handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
}

@Test func catalogListsTheMotorTools() {
    let names = toolCatalog.compactMap { $0["name"] as? String }
    #expect(names.contains("wait_still") && names.contains("changes"))
}

@Test func referenceToolsAreInTheCatalog() {
    let names = toolCatalog.compactMap { $0["name"] as? String }
    for n in ["ref_guardar", "ref_lista", "ref_localizar", "ref_apagar"] { #expect(names.contains(n)) }
}
