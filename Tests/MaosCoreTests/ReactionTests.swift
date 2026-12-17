import Testing
@testable import MaosCore

@Test func praiseAndThanksGetHearts() {
    for t in ["obrigado!", "Obrigada pela ajuda", "valeu, ficou top", "vlw", "amei", "perfeito!!", "parabéns", "mandou bem",
              "muito bom", "funcionou fodidamente", "que bagulho insano", "show de bola"] {
        #expect(reaction(forUserText: t) == .love, "\(t)")
    }
}

@Test func laughterGetsLaugh() {
    for t in ["kkkk", "KKKKKK que isso", "hahaha", "hahah boa", "rsrs", "hehehe", "isso foi 😂"] {
        #expect(reaction(forUserText: t) == .laugh, "\(t)")
    }
}

@Test func greetingsGetWave() {
    for t in ["oi", "Olá!", "bom dia", "boa noite, tudo bem?", "e aí"] {
        #expect(reaction(forUserText: t) == .greet, "\(t)")
    }
}

@Test func ordinaryRequestsGetNoSpecialReaction() {
    for t in ["abre a calculadora e faz 12 vezes 8", "é obrigatório preencher?", "abre o laptop mode",
              "mostra o show da Anitta", "fecha o Notas"] {
        #expect(reaction(forUserText: t) == nil, "\(t)")
    }
}

@Test func everyReactionHasEmojis() {
    for r in Reaction.allCases { #expect(!emojis(for: r).isEmpty, "\(r)") }
    #expect(emojis(for: .love).contains("❤️"))
    #expect(emojis(for: .laugh).contains("😂"))
    #expect(emojis(for: .done).contains("👍"))
    #expect(emojis(for: .sleep) == ["💤"])
}
