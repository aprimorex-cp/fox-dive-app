import Testing
@testable import MaosCore

private let whatsapp = """
# WhatsApp Web
Quando usar: Ler e escrever no WhatsApp pelo Chrome.
Veja também: [[navegador-chrome]], [[nuvem-pro]]

## Onde fica
- O pessoal fica na janela "(11) WhatsApp".

## Como escrever
- Escreva na caixa sem enviar e peça confirm.
"""
private let gerais = """
# Gerais
Quando usar: Vale para qualquer tarefa.

## Como agir
- Confira qual app está na frente antes de digitar.
"""

// Pedido do usuário: base de conhecimento em documentos por tópico, que referenciam uns aos outros.
@Test func topicReadsTitleWhenLinksAndLessons() {
    let t = KnowledgeTopic(slug: "whatsapp-web", text: whatsapp)
    #expect(t.title == "WhatsApp Web")
    #expect(t.when == "Ler e escrever no WhatsApp pelo Chrome.")
    #expect(t.seeAlso == ["navegador-chrome", "nuvem-pro"])
    #expect(t.lessons.count == 2)
}

// Em cada pedido só vão as lições gerais e um índice curto dos outros tópicos.
@Test func promptCarriesGeneralLessonsAndAShortIndex() {
    let p = Knowledge.promptSection([KnowledgeTopic(slug: "whatsapp-web", text: whatsapp), KnowledgeTopic(slug: "gerais", text: gerais)])
    #expect(p.contains("- Confira qual app está na frente antes de digitar."))
    #expect(p.contains("- whatsapp-web — Ler e escrever no WhatsApp pelo Chrome. (2 lições)"))
    #expect(!p.contains("(11) WhatsApp"))
    #expect(p.contains("read_topic"))
}

// Lição nova entra em "## Novas" do tópico, sem mexer no resto do arquivo.
@Test func rememberAppendsToNewSectionKeepingEverythingElse() throws {
    let t = KnowledgeTopic(slug: "whatsapp-web", text: whatsapp)
    let r = try Knowledge.adding(lesson: "Use cmd+l para trocar de conversa.", slug: "whatsapp-web", existing: t, when: nil, topicCount: 5)
    #expect(r.text.hasPrefix(whatsapp.trimmingCharacters(in: .newlines)))
    #expect(r.text.hasSuffix("## Novas\n- Use cmd+l para trocar de conversa.\n"))
    let again = try Knowledge.adding(lesson: "Outra lição.", slug: "whatsapp-web", existing: KnowledgeTopic(slug: "whatsapp-web", text: r.text), when: nil, topicCount: 5)
    #expect(again.text.hasSuffix("## Novas\n- Use cmd+l para trocar de conversa.\n- Outra lição.\n"))
    #expect(KnowledgeTopic(slug: "whatsapp-web", text: again.text).lessons.count == 4)
}

@Test func rememberCreatesANewTopicOnlyWithWhenToUse() throws {
    let r = try Knowledge.adding(lesson: "Abra pelo Launchpad.", slug: "jogo-de-cartas", existing: nil, when: "Jogar paciência no Mac.", topicCount: 5)
    let t = KnowledgeTopic(slug: "jogo-de-cartas", text: r.text)
    #expect(t.title == "Jogo de cartas" && t.when == "Jogar paciência no Mac." && t.lessons == ["Abra pelo Launchpad."])
    #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "x y", slug: "novo", existing: nil, when: nil, topicCount: 5) }
    #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "x y", slug: "novo", existing: nil, when: "w", topicCount: Knowledge.maxTopics) }
}

// Nada sai da pasta, nada some: recusas em vez de apagar.
@Test func rememberRefusesBadSlugsSecretsDuplicatesAndFullTopics() throws {
    let t = KnowledgeTopic(slug: "whatsapp-web", text: whatsapp)
    for bad in ["../x", "WhatsApp", "a/b", "", "-x", String(repeating: "a", count: 41)] {
        #expect(!Knowledge.isValidSlug(bad))
        #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "ok", slug: bad, existing: nil, when: "w", topicCount: 0) }
    }
    #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "a senha é 1234", slug: "whatsapp-web", existing: t, when: nil, topicCount: 1) }
    #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "escreva na caixa sem enviar e peça confirm.", slug: "whatsapp-web", existing: t, when: nil, topicCount: 1) }
    let full = "# Cheio\nQuando usar: teste.\n" + (1...Knowledge.maxLessonsPerTopic).map { "- lição \($0)\n" }.joined()
    #expect(throws: (any Error).self) { try Knowledge.adding(lesson: "mais uma", slug: "cheio", existing: KnowledgeTopic(slug: "cheio", text: full), when: nil, topicCount: 1) }
}

// Tópico que não existe: mostra quais existem.
@Test func readingAMissingTopicListsTheExistingOnes() {
    let topics = [KnowledgeTopic(slug: "whatsapp-web", text: whatsapp), KnowledgeTopic(slug: "gerais", text: gerais)]
    #expect(Knowledge.read("whatsapp-web", topics) == whatsapp)
    #expect(Knowledge.read("loja-online", topics).contains("gerais, whatsapp-web"))
}
