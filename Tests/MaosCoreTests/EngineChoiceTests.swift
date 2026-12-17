import Testing
@testable import MaosCore

// Pedido do usuário: "ainda está cortando". Parar uma frase (Esc, desligar o microfone) cancelava o motor novo,
// e o cancelamento era tratado como falha: o resto do dia ia para o motor antigo, que corta nas pausas.
@Test func cancellingAPhraseKeepsTheNewEngine() {
    var c = EngineChoice()
    for _ in 1...10 { c.ended(failed: true, cancelledByUs: true) }
    #expect(c.useNew)
}

@Test func oneRealFailureDoesNotDropTheNewEngine() {
    var c = EngineChoice()
    c.ended(failed: true, cancelledByUs: false)
    #expect(c.useNew)
    c.ended(failed: false, cancelledByUs: false)
    c.ended(failed: true, cancelledByUs: false)
    c.ended(failed: true, cancelledByUs: false)
    #expect(c.useNew)
}

@Test func threeRealFailuresInARowFallBackToTheOldEngine() {
    var c = EngineChoice()
    for _ in 1...EngineChoice.maxFailures { c.ended(failed: true, cancelledByUs: false) }
    #expect(!c.useNew)
}
