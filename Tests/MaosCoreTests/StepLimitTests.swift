import Testing
@testable import MaosCore

// Pedido do usuário: "aumente a quantidade de passos dele pelo menos para 80 passos".
@Test func stepLimitIsEighty() {
    #expect(maxStepsPerRequest == 80)
    #expect(systemPrompt.contains("No máximo 80 passos por pedido"))
}
