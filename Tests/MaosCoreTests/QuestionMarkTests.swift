import Testing
@testable import MaosCore

// Pedido do usuário: "identificar quando a frase é uma pergunta e colocar o ponto de interrogação no final".
@Test func questionsGetAQuestionMark() {
    for (said, want) in [("como faço isso", "como faço isso?"),
                         ("O que tem pra hoje", "O que tem pra hoje?"),
                         ("quantas mensagens chegaram.", "quantas mensagens chegaram?"),
                         ("você pode abrir o Safari", "você pode abrir o Safari?"),
                         ("será que vai chover", "será que vai chover?"),
                         ("Fox, qual é a previsão", "Fox, qual é a previsão?"),
                         ("tem como mandar agora", "tem como mandar agora?")] {
        #expect(punctuateQuestion(said) == want, "\(said)")
    }
}

@Test func statementsAndPunctuatedTextStayTheSame() {
    for s in ["abre o Safari", "pode enviar", "abre o Safari.", "como assim?", "que legal!", "que bom.", "que bom", "", "porque eu quero"] {
        #expect(punctuateQuestion(s) == s, "\(s)")
    }
}

// Com a pontuação da Apple ligada, "Para." e "Para, para." continuam parando.
@Test func stopWordsStillWorkWithPunctuation() {
    for t in ["Para.", "Para, para.", "Fox, para.", "Chega!", "Espera aí."] {
        #expect(voiceDecision(t, busy: true) == .stop, "\(t)")
    }
    #expect(voiceDecision("Tchau.", busy: false) == .endConversation)
}
