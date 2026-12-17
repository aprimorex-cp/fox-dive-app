import Foundation
import Testing
@testable import MaosCore

// Pedido do usuário: "uma configuração no Fox onde eu possa alternar entre os modelos e o nível de esforço".
@Test func defaultUsesClaudeCodeDefaults() {
    let a = brainArguments(permissions: Permissions(), connectorTools: [:], mcpConfigPath: "/x", resume: nil, model: nil)
    #expect(!a.contains("--model"))
    #expect(!a.contains("--effort"))
}

@Test func chosenModelAndEffortArePassed() {
    var p = Permissions()
    p.model = "claude-sonnet-5-5"
    p.effort = "low"
    let a = brainArguments(permissions: p, connectorTools: [:], mcpConfigPath: "/x", resume: nil, model: nil)
    #expect(a[a.firstIndex(of: "--model")! + 1] == "claude-sonnet-5-5")
    #expect(a[a.firstIndex(of: "--effort")! + 1] == "low")
}

// Um valor estranho no arquivo de configurações não vira argumento.
@Test func unknownModelOrEffortIsIgnored() {
    var p = Permissions()
    p.model = "--dangerously-skip-permissions"
    p.effort = "turbo"
    let a = brainArguments(permissions: p, connectorTools: [:], mcpConfigPath: "/x", resume: nil, model: nil)
    #expect(!a.contains("--model"))
    #expect(!a.contains("--effort"))
    #expect(!a.contains("--dangerously-skip-permissions"))
}

@Test func choicesListTheClaudeModelsAndEfforts() {
    #expect(foxModels.map(\.id) == ["", "fable", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"])
    #expect(foxEfforts.map(\.id) == ["", "low", "medium", "high", "xhigh", "max"])
}

@Test func oldSettingsFileWithoutModelStillLoads() throws {
    let p = try JSONDecoder().decode(Permissions.self, from: Data(#"{"seeScreen": true}"#.utf8))
    #expect(p.model == "" && p.effort == "")
}

@Test func modelChoiceSurvivesSaveAndLoad() throws {
    var p = Permissions()
    p.model = "claude-haiku-5-5"
    p.effort = "high"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: url) }
    try p.save(to: url)
    let q = Permissions.load(from: url)
    #expect(q.model == "claude-haiku-5-5" && q.effort == "high")
}
