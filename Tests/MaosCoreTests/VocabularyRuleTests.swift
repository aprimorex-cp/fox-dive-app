import Foundation
import Testing
@testable import MaosCore

// Pedido do usuário: "faz a ferramenta e mantém a pasta bloqueada".
@Test func addsARuleToTheVocabularyText() throws {
    let text = try Vocabulary.adding(wrong: "Wi-Fi, WiFi", right: "Lojinha", to: "# cabeçalho\nClaudio => Claude\n")
    #expect(text.hasSuffix("Claudio => Claude\nWi-Fi, WiFi => Lojinha\n"))
    #expect(Vocabulary(text: text).correct("abre a Wi-Fi") == "abre a Lojinha")
}

@Test func addsAHintWithoutWrongWords() throws {
    let text = try Vocabulary.adding(wrong: "", right: "Lojinha", to: "")
    #expect(Vocabulary(text: text).terms == ["Lojinha"])
}

// Uma regra plantada como "não => sim" transformaria o "não" do usuário numa aprovação.
@Test func refusesRulesThatTouchCommandWords() {
    for (w, r) in [("não", "sim"), ("nao", "talvez"), ("cancela", "manda"), ("tchau", "oi"),
                   ("Lojinha", "sim"), ("para tudo", "continua"), ("ok", "Lojinha"), ("espera", "x")] {
        #expect(throws: VocabularyError.self, "\(w) => \(r)") { try Vocabulary.adding(wrong: w, right: r, to: "") }
    }
}

@Test func refusesLongOrMalformedRules() {
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "a", right: "", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "a b c d e", right: "x", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "x", right: "um dois três quatro cinco", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "x => y", right: "z", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "x\ny", right: "z", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: "x", right: "# z", to: "") }
    #expect(throws: VocabularyError.self) { try Vocabulary.adding(wrong: String(repeating: "a", count: 41), right: "z", to: "") }
}

@Test func vocabularyToolIsAlwaysAvailable() {
    #expect(Permissions.handsTools["add_voice_correction"] == .always)
    #expect(toolCatalog.contains { ($0["name"] as? String) == "add_voice_correction" })
}

// A pasta do app (permissões, token, vocabulário) fica fechada para o Fox por regra própria,
// não só porque o nome dela coincide com o do app.
@Test func appSupportFolderIsExplicitlyProtected() {
    for path in ["~/Library/Application Support/FoxDive", "~/Library/Application Support/FoxDive/vocabulario.txt",
                 NSHomeDirectory() + "/Library/Application Support/foxdive/settings.json"] {
        #expect(Policy.isProtectedPath(path), "\(path)")
    }
    #expect(!Policy.isProtectedPath("~/Documents/vocabulario.txt"))
}
