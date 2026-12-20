import Testing
@testable import MaosCore

// Pedido do usuário: "o ditado ainda tá dando problema". Uma fala só chegou ao Fox como três pedidos:
// "Volta lá pro Claude." / "E" / "Fala que o ditado ainda tá dando problema."
@Test func aLoneConjunctionIsUnfinished() {
    for t in ["E", "e", "Mas", "então", "E depois"] { #expect(looksUnfinished(t), "\(t)") }
    // "para" sozinho é o comando de parar: nunca espera.
    for t in ["para", "Pare", "sim", "não"] { #expect(!looksUnfinished(t), "\(t)") }
}

// Frase que acabou pendurada não vira pedido sozinha: espera e junta com a próxima.
@Test func unfinishedPhraseJoinsTheNextOne() {
    var j = PhraseJoiner()
    #expect(j.take("E", at: 0) == nil)
    #expect(j.take("Fala que o ditado ainda tá dando problema.", at: 6) == "E Fala que o ditado ainda tá dando problema.")
    #expect(j.take("Volta lá pro Claude e", at: 10) == nil)
    #expect(j.take("manda a mensagem", at: 14) == "Volta lá pro Claude e manda a mensagem")
}

@Test func completePhrasesPassStraightThrough() {
    var j = PhraseJoiner()
    #expect(j.take("Volta lá pro Claude.", at: 0) == "Volta lá pro Claude.")
    #expect(j.take("Abre a Calculadora", at: 1) == "Abre a Calculadora")
}

// Parar sempre vale na hora e descarta o pedaço pendurado.
@Test func stopIsNeverJoined() {
    var j = PhraseJoiner()
    #expect(j.take("manda pra", at: 0) == nil)
    #expect(j.take("para", at: 2) == "para")
    #expect(j.take("Abre o Safari", at: 3) == "Abre o Safari")
}

// Pedaço pendurado velho (mais de 20 s) é esquecido; silêncio vazio não apaga o pedaço.
@Test func oldPiecesExpireAndEmptyPhrasesKeepThem() {
    var j = PhraseJoiner()
    #expect(j.take("e", at: 0) == nil)
    #expect(j.take("", at: 8) == "")
    #expect(j.take("abre o Safari", at: 10) == "e abre o Safari")
    #expect(j.take("e", at: 20) == nil)
    #expect(j.take("abre a Calculadora", at: 20 + PhraseJoiner.maxWait + 1) == "abre a Calculadora")
}
