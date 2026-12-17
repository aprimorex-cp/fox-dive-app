import Testing
@testable import MaosCore

@Test func idleSpeechBecomesRequest() {
    #expect(voiceDecision("fecha a calculadora", busy: false) == .request("fecha a calculadora"))
}

@Test func stopWordsStopOnlyWhileBusy() {
    #expect(voiceDecision("Para!", busy: true) == .stop)
    #expect(voiceDecision("cancela", busy: true) == .stop)
}

// Pedido do usuário: "quando eu falo para ele parar, ele não para".
@Test func stopPhrasesStopWhileBusy() {
    for t in ["para, para", "Para para para!", "Fox, para", "ei fox para", "para de jogar", "pare com isso", "para tudo",
              "chega", "chega disso", "espera", "espera aí", "cancela isso", "pode parar", "stop", "Pára!"] {
        #expect(voiceDecision(t, busy: true) == .stop, "\(t)")
    }
}

// Pedido do usuário: "ele espera tudo realizar para depois ver o próximo comando".
@Test func newRequestWhileBusyInterrupts() {
    #expect(voiceDecision("abre o Safari", busy: true) == .interrupt("abre o Safari"))
    #expect(voiceDecision("na verdade fecha o xadrez", busy: true) == .interrupt("na verdade fecha o xadrez"))
    // Uma frase com "para" no meio é um pedido, não uma parada.
    #expect(voiceDecision("abre o Safari para mim", busy: true) == .interrupt("abre o Safari para mim"))
}

// Uma palavra solta (barulho, "ok", "hum") não derruba a tarefa.
@Test func singleNoiseWordWhileBusyIsIgnored() {
    for t in ["ok", "hum", "tá", "isso"] { #expect(voiceDecision(t, busy: true) == .ignore, "\(t)") }
}

@Test func farewellEndsConversation() {
    for t in ["tchau", "Tchau!", "pode parar de ouvir", "desliga o microfone", "é só isso, obrigado"] {
        #expect(voiceDecision(t, busy: false) == .endConversation, "\(t)")
    }
}

@Test func silenceKeepsListening() {
    #expect(voiceDecision("", busy: false) == .ignore)
    #expect(voiceDecision("  ", busy: true) == .ignore)
}

@Test func stopWordWhileIdleEndsNothing() {
    #expect(voiceDecision("para", busy: false) == .ignore)
}
