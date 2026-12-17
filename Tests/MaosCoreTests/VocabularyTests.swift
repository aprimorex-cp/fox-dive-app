import Testing
@testable import MaosCore

// Pedido do usuário: "Claude" vira "Claudio" ou "Cloud", "deploy" vira "diploide", "Nuvem.Pro" vira "Nova Pro".
let userVocabulary = Vocabulary(text: """
# comentário
Claudio, Cloud => Claude
diploide => deploy
Nova Pro => Nuvem.Pro
""")

@Test func correctsUserWords() {
    #expect(userVocabulary.correct("abre o Claudio e faz o diploide") == "abre o Claude e faz o deploy")
    #expect(userVocabulary.correct("manda no nova pro") == "manda no Nuvem.Pro")
    #expect(userVocabulary.correct("pergunta pro Cloud") == "pergunta pro Claude")
}

// Só palavras inteiras: "iCloud" e "Claudiomar" não mudam.
@Test func onlyWholeWordsChange() {
    #expect(userVocabulary.correct("abre o iCloud") == "abre o iCloud")
    #expect(userVocabulary.correct("liga pro Claudiomar") == "liga pro Claudiomar")
}

@Test func termsAreTheRightWordsForTheRecognizer() {
    #expect(userVocabulary.terms == ["Claude", "deploy", "Nuvem.Pro"])
}

// A frase mais longa ganha: "Nova Pro Max => X" vence "Nova Pro => Nuvem.Pro".
@Test func longestMatchWins() {
    let v = Vocabulary(text: "Nova Pro => Nuvem.Pro\nNova Pro Max => Nuvem.Pro Max")
    #expect(v.correct("abre o nova pro max") == "abre o Nuvem.Pro Max")
}

@Test func badLinesAreIgnored() {
    let v = Vocabulary(text: "sem seta\nnada =>\n=>")
    #expect(v.terms.isEmpty)
    #expect(v.correct("sem seta") == "sem seta")
}

// Um termo sem erro conhecido ("=> Fox Dive") só vira dica para o reconhecedor.
@Test func termWithoutMistakesIsOnlyAHint() {
    let v = Vocabulary(text: "=> Fox Dive")
    #expect(v.terms == ["Fox Dive"])
}
