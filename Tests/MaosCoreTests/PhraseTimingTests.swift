import Testing
@testable import MaosCore

// Pedido do usuário: fim da frase cortado ("quebra Ka"). Cada frase registra quanto o motor levou para terminar de escrever.
@Test func timingLineSaysHowTheEngineFinished() {
    #expect(PhraseTiming.line(seconds: 0.07, words: 9, timedOut: false) == "motor terminou em 0,07 s | 9 palavras")
    #expect(PhraseTiming.line(seconds: 3.0, words: 4, timedOut: true) == "LIMITE de 3,00 s (frase pode estar cortada) | 4 palavras")
}

@Test func timingLogKeepsOnlyTheLastLines() {
    let old = (1...250).map { "linha \($0)" }.joined(separator: "\n") + "\n"
    let out = PhraseTiming.appending("nova", to: old)
    let lines = out.split(separator: "\n")
    #expect(lines.count == PhraseTiming.maxLines)
    #expect(lines.last == "nova" && lines.first == "linha \(250 - PhraseTiming.maxLines + 2)")
}
