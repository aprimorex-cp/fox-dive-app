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

@Test func referenceSaveRefusesForbiddenFrontApp() {
    let p = Permissions()
    #expect(Policy.referenceSaveRefusal(frontmostBundleId: "com.apple.Terminal", permissions: p)
            == "Não guardei: o app da frente (com.apple.Terminal) é proibido.")
    #expect(Policy.referenceSaveRefusal(frontmostBundleId: "com.apple.Safari", permissions: p) == nil)
    #expect(Policy.referenceSaveRefusal(frontmostBundleId: nil, permissions: p) == nil)
}

@Test func referenceDeleteOnlyOnPlainYes() {
    #expect(Policy.referenceDeleteRefusal(reply: confirmReplyText(.yes(note: nil))) == nil)
    let caveat = confirmReplyText(.yes(note: "mas só depois de terminar"))
    #expect(Policy.referenceDeleteRefusal(reply: caveat) == "Não apaguei. Resposta do usuário: " + caveat)
    let no = confirmReplyText(.no(note: "apaga a outra"))
    #expect(Policy.referenceDeleteRefusal(reply: no) == "Não apaguei. Resposta do usuário: " + no)
    #expect(Policy.referenceDeleteRefusal(reply: confirmReplyText(.ignore)) != nil)
}

@Test func referenceCaptureHidesEveryForbiddenApp() {
    var p = Permissions()
    p.forbiddenApps = ["com.apple.Terminal", "com.1password.1password"]
    let hidden = Policy.referenceCaptureExclusions(running: ["com.apple.Safari", "com.apple.Terminal", nil, "com.fox.app"],
                                                   ownBundleId: "com.fox.app", permissions: p)
    #expect(hidden == ["com.apple.Terminal", "com.fox.app"])
    #expect(Policy.referenceCaptureExclusions(running: ["com.apple.Safari"], ownBundleId: nil, permissions: p).isEmpty)
}
