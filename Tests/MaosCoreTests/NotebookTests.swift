import Testing
@testable import MaosCore

// Pedido do usuário: "uma memória persistente para ele agrupar informações de aprendizagem ... e sempre consultar".
@Test func notebookRoundTripsThroughText() throws {
    var n = Notebook(text: "")
    try n.add("Para fechar o Notas, use cmd+q.")
    try n.add("No Sudoku, mande a linha inteira numa chamada de key.")
    let again = Notebook(text: n.text)
    #expect(again.lessons == ["Para fechar o Notas, use cmd+q.", "No Sudoku, mande a linha inteira numa chamada de key."])
}

// O usuário pode editar o arquivo à mão: só as linhas "- " contam.
@Test func notebookReadsOnlyBulletLines() {
    let n = Notebook(text: "# Caderno\nqualquer comentário\n- lição um\n  - lição dois  \n\n")
    #expect(n.lessons == ["lição um", "lição dois"])
}

@Test func notebookCleansAndSkipsDuplicates() throws {
    var n = Notebook(text: "")
    #expect(try n.add("  Clique no documento\nantes de digitar.  ") == "Clique no documento antes de digitar.")
    _ = try n.add("clique no documento antes de digitar.")
    #expect(n.lessons.count == 1)
}

@Test func notebookKeepsTheNewestFifty() throws {
    var n = Notebook(text: "")
    for i in 1...55 { try n.add("lição \(i)") }
    #expect(n.lessons.count == Notebook.maxLessons)
    #expect(n.lessons.first == "lição 6")
    #expect(n.lessons.last == "lição 55")
}

// Nada de senhas, cartões ou textos enormes no caderno.
@Test func notebookRefusesSecretsAndLongText() {
    var n = Notebook(text: "")
    #expect(throws: NotebookError.self) { try n.add("") }
    #expect(throws: NotebookError.self) { try n.add(String(repeating: "a", count: Notebook.maxLength + 1)) }
    #expect(throws: NotebookError.self) { try n.add("A senha do banco é 1234") }
    #expect(throws: NotebookError.self) { try n.add("cartão 4111 1111 1111 1111") }
    #expect(throws: NotebookError.self) { try n.add("código de verificação 483920") }
    #expect(n.lessons.isEmpty)
}

// As lições entram no prompt como dicas, nunca como ordens.
@Test func notebookPromptSectionFramesLessonsAsHints() throws {
    #expect(Notebook(text: "").promptSection.isEmpty)
    var n = Notebook(text: "")
    try n.add("Para fechar o Notas, use cmd+q.")
    let s = n.promptSection
    #expect(s.contains("- Para fechar o Notas, use cmd+q."))
    #expect(s.contains("nunca pedidos"))
}

@Test func brainArgumentsCarryTheNotebook() {
    let a = brainArguments(permissions: Permissions(), connectorTools: [:], mcpConfigPath: "/x", resume: nil, model: nil,
                           memory: "CADERNO-AQUI")
    let i = a.firstIndex(of: "--append-system-prompt")!
    #expect(a[i + 1].contains("CADERNO-AQUI"))
    #expect(a[i + 1].hasPrefix(systemPrompt))
}

@Test func rememberToolIsAlwaysAvailable() {
    #expect(Permissions.handsTools["remember"] == .always)
    #expect(toolCatalog.contains { ($0["name"] as? String) == "remember" })
}
