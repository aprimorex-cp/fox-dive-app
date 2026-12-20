import Foundation
import Testing
@testable import MaosCore

let gmail = ["gmail": ["search_threads", "send_message"]]

@Test func defaultsAllowHandsButNotWebOrConnectors() {
    let t = Permissions().allowedTools(connectorTools: gmail)
    #expect(t.contains("mcp__maos__click"))
    #expect(t.contains("mcp__maos__confirm"))
    #expect(!t.contains("WebSearch"))
    #expect(!t.contains("mcp__gmail__search_threads"))
}

@Test func turningOffInputRemovesInputTools() {
    var p = Permissions()
    p.mouseKeyboard = false
    let t = p.allowedTools(connectorTools: [:])
    #expect(!t.contains("mcp__maos__click"))
    #expect(!t.contains("mcp__maos__type"))
    #expect(t.contains("mcp__maos__screenshot"))
}

@Test func readGrantExcludesWriteTools() {
    var p = Permissions()
    p.connectors["gmail"] = .read
    let t = p.allowedTools(connectorTools: gmail)
    #expect(t.contains("mcp__gmail__search_threads"))
    #expect(!t.contains("mcp__gmail__send_message"))
}

@Test func readWriteGrantIncludesAll() {
    var p = Permissions()
    p.connectors["gmail"] = .readWrite
    let t = p.allowedTools(connectorTools: gmail)
    #expect(t.contains("mcp__gmail__search_threads"))
    #expect(t.contains("mcp__gmail__send_message"))
}

@Test func webAddsBuiltins() {
    var p = Permissions()
    p.web = true
    #expect(p.builtinTools() == ["WebSearch", "WebFetch"])
    #expect(p.allowedTools(connectorTools: [:]).contains("WebFetch"))
    #expect(Permissions().builtinTools() == [])
}

@Test func isWriteToolClassifies() {
    for n in ["send_message", "trash_thread", "create_event", "update_values"] { #expect(isWriteTool(n)) }
    for n in ["get_thread", "list_events", "search_files"] { #expect(!isWriteTool(n)) }
}

@Test func loadFallsBackToDefaults() throws {
    let missing = URL(fileURLWithPath: "/tmp/nao-existe-\(UUID()).json")
    #expect(Permissions.load(from: missing) == Permissions())
    var p = Permissions()
    p.web = true
    p.connectors["gmail"] = .read
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("perm-\(UUID()).json")
    try p.save(to: url)
    #expect(Permissions.load(from: url) == p)
}

@Test func motorToolsNeedScreenPermission() {
    var p = Permissions()
    p.seeScreen = false
    #expect(!p.allowedHandsTools().contains("wait_still") && !p.allowedHandsTools().contains("changes"))
    p.seeScreen = true
    #expect(p.allowedHandsTools().contains("wait_still") && p.allowedHandsTools().contains("changes"))
}

@Test func referenceToolsHaveTheRightGroups() {
    #expect(Permissions.handsTools["ref_guardar"] == .screen && Permissions.handsTools["ref_localizar"] == .screen)
    #expect(Permissions.handsTools["ref_lista"] == .always && Permissions.handsTools["ref_apagar"] == .always)
}

@Test func findAndDiffAreScreenTools() {
    #expect(Permissions.handsTools["ref_achar"] == .screen && Permissions.handsTools["ref_diferencas"] == .screen)
    let names = toolCatalog.compactMap { $0["name"] as? String }
    #expect(names.contains("ref_achar") && names.contains("ref_diferencas"))
}

@Test func alignIsAnInputTool() {
    #expect(Permissions.handsTools["alinhar"] == .input)
    #expect(toolCatalog.contains { ($0["name"] as? String) == "alinhar" })
}
