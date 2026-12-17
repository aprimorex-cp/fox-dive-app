import Testing
@testable import MaosCore

// Pedido do usuário: "se eu quiser aprovar sim com alguma ressalva, ou falar uma outra coisa para ele fazer,
// ele não sai da caixa entre o sim e o não".
@Test func plainYesAndNo() {
    #expect(confirmAnswer("Sim.") == .yes(note: nil))
    #expect(confirmAnswer("pode") == .yes(note: nil))
    #expect(confirmAnswer("Pode enviar!") == .yes(note: nil))
    #expect(confirmAnswer("não") == .no(note: nil))
    #expect(confirmAnswer("Não, não.") == .no(note: nil))
}

@Test func yesWithAReservation() {
    #expect(confirmAnswer("Sim, mas troca o horário para as 15h") == .yes(note: "mas troca o horário para as 15h"))
    #expect(confirmAnswer("pode, só tira o emoji do final") == .yes(note: "só tira o emoji do final"))
}

@Test func noWithSomethingElseToDo() {
    #expect(confirmAnswer("Não, manda primeiro para a Ana") == .no(note: "manda primeiro para a Ana"))
}

// Qualquer outra frase não é sim: vira instrução para o Fox, e a ação perguntada não acontece.
@Test func anythingElseIsNotApproval() {
    #expect(confirmAnswer("na verdade abre o WhatsApp antes") == .other("na verdade abre o WhatsApp antes"))
    #expect(confirmAnswer("simplesmente fecha tudo") == .other("simplesmente fecha tudo"))
    #expect(confirmAnswer("possível? acho que não sei") == .other("possível? acho que não sei"))
}

@Test func noiseIsIgnored() {
    #expect(confirmAnswer("") == .ignore)
    #expect(confirmAnswer("hum") == .ignore)
}

// O que o Fox recebe de volta.
@Test func replyTextForTheFox() {
    #expect(confirmReplyText(.yes(note: nil)) == "Sim.")
    #expect(confirmReplyText(.yes(note: "mas tira o emoji")).contains("Sim"))
    #expect(confirmReplyText(.yes(note: "mas tira o emoji")).contains("mas tira o emoji"))
    #expect(confirmReplyText(.no(note: nil)).hasPrefix("Não."))
    let other = confirmReplyText(.other("abre o WhatsApp antes"))
    #expect(other.contains("abre o WhatsApp antes") && other.contains("Não faça a ação"))
}

// Pedido do usuário: "tá demorando muito ... ele começou a alucinar". Juntar a fala nova ao pedido anterior
// reenviava o pedido velho colado na frase nova ("... manter a pasta bloqueada Pode enviar boa").
// Cada frase falada é um pedido só dela.
@Test func followUpIsNeverGluedToThePreviousRequest() {
    #expect(voiceDecision("pode enviar boa", busy: true) == .interrupt("pode enviar boa"))
}

// Fim da frase: depois que o ditado fecha um trecho, espera só um instante por mais fala.
@Test func phraseEndsQuicklyAfterTheRecognizerFinalizes() {
    #expect(phraseEndDelay(words: 5, recognizerFinal: true) <= 0.8)
    #expect(phraseEndDelay(words: 40, recognizerFinal: true) <= 0.8)
    #expect(phraseEndDelay(words: 5, recognizerFinal: false) == 1.8)
    #expect(phraseEndDelay(words: 40, recognizerFinal: false) <= 2.2)
}
