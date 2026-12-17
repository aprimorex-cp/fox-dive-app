import Testing
@testable import MaosCore

func check(_ tool: String, _ args: [String: Any] = [:], front: String? = "com.apple.calculator",
           _ p: Permissions = Permissions(), stopped: Bool = false) -> String? {
    Policy.check(tool: tool, args: args, frontmostBundleId: front, permissions: p, stopped: stopped)
}

@Test func policyStoppedRefusesEverything() {
    #expect(check("screenshot", stopped: true)?.contains("assumiu") == true)
}

@Test func policyRefusesInputOnForbiddenFrontApp() {
    #expect(check("type", ["text": "ls"], front: "com.apple.Terminal")?.contains("proibido") == true)
    #expect(check("key", ["combo": "enter"], front: "com.googlecode.iterm2") != nil)
    #expect(check("screenshot", front: "com.apple.Terminal") == nil)
    #expect(check("click", ["x": 1, "y": 1]) == nil)
}

@Test func policyRefusesOpeningTerminal() {
    #expect(check("open_app", ["name": "Terminal"]) != nil)
    #expect(check("open_app", ["name": "terminal"]) != nil)
    #expect(check("open_app", ["name": "Ajustes do Sistema"]) != nil)
    #expect(check("open_app", ["name": "com.apple.Terminal"]) != nil)
    #expect(check("open_app", ["name": "Calculadora"]) == nil)
}

@Test func policyRespectsToggles() {
    var p = Permissions()
    p.mouseKeyboard = false
    #expect(check("click", ["x": 1, "y": 1], p)?.contains("desligada") == true)
    #expect(check("wait", [:], p) == nil)
    #expect(check("nao_existe") != nil)
}
