import Testing
@testable import MaosCore

/// Alimenta o detector com trechos de som (nível, duração) em passos de 50 ms e junta os eventos com a hora.
private func run(_ parts: [(Float, Double)], _ d: inout SilenceDetector) -> [(SilenceDetector.Event, Double)] {
    var t = 0.0, out: [(SilenceDetector.Event, Double)] = []
    for (level, secs) in parts {
        for _ in 0..<Int((secs / 0.05).rounded()) {
            t += 0.05
            if let e = d.feed(level: level, at: t) { out.append((e, t)) }
        }
    }
    return out
}

// Pedido do usuário: frases cortadas no meio. A frase fecha pelo silêncio no microfone, não pelo atraso do ditado.
@Test func phraseEndsAfterRealSilenceOnly() {
    var d = SilenceDetector()
    let ev = run([(0.002, 1), (0.1, 2), (0.002, 2.5)], &d)
    #expect(ev.map(\.0) == [.speech, .pause, .end])
    let end = ev.last!.1
    #expect(end >= 3 + 1.75 && end <= 3 + 1.9)   // 1,8 s depois da última fala
}

// Pausa de pensar (1,3 s) no meio da frase: vira um trecho novo, mas a frase continua.
@Test func thinkingPauseDoesNotEndThePhrase() {
    var d = SilenceDetector()
    let ev = run([(0.002, 1), (0.1, 1), (0.002, 1.3), (0.1, 1), (0.002, 2)], &d)
    #expect(ev.map(\.0) == [.speech, .pause, .speech, .pause, .end])
}

// Barulho de fundo constante (ventilador, ar-condicionado) não conta como fala.
@Test func steadyBackgroundNoiseIsNotSpeech() {
    var d = SilenceDetector()
    let ev = run([(0.015, 4), (0.15, 1), (0.015, 2)], &d)
    #expect(ev.map(\.0) == [.speech, .pause, .end])
    #expect(ev.first!.1 > 4)
}

@Test func silenceWithoutSpeechProducesNothing() {
    var d = SilenceDetector()
    #expect(run([(0.002, 10)], &d).isEmpty)
}

// O ditado da Apple recomeça o texto depois de uma pausa: "Vou lá" vira só "E".
@Test func transcriptKeepsTextWhenTheRecognizerResets() {
    var p = PhraseTranscript()
    let s = p.newSegment()
    for t in ["Vou", "Vou lá", "E", "E veja", "E veja assim", "E veja assim o Cláudio", "E veja se o Cláudio respondeu"] {
        p.update(s, t)
    }
    #expect(p.text == "Vou lá E veja se o Cláudio respondeu")
}

@Test func transcriptJoinsSegmentsInOrderAndSkipsEmptyOnes() {
    var p = PhraseTranscript()
    let a = p.newSegment(), b = p.newSegment(), c = p.newSegment()
    p.update(c, "do Mac")
    p.update(a, "Abre o uso")
    p.update(b, "")
    p.update(a, "Abre o uso da CPU")
    #expect(p.text == "Abre o uso da CPU do Mac")
}

// Revisões normais do ditado (troca de uma palavra) não são recomeço.
@Test func revisionsAreNotResets() {
    var p = PhraseTranscript()
    let s = p.newSegment()
    for t in ["Vou", "Volta", "Volta lá no La", "Volta lá no NuvemPro"] { p.update(s, t) }
    #expect(p.text == "Volta lá no NuvemPro")
}

// Começou a falar no mesmo instante em que ligou o microfone: as brechas entre palavras corrigem o fundo.
@Test func speakingRightAwayStillEndsThePhrase() {
    var d = SilenceDetector()
    let ev = run([(0.1, 0.6), (0.004, 0.2), (0.1, 0.8), (0.004, 0.2), (0.1, 1), (0.002, 2.5)], &d)
    #expect(ev.map(\.0).last == .end)
    #expect(ev.map(\.0).contains(.speech))
}

// O texto final da Apple às vezes repete um pedaço anterior ("Vou lá" de novo): não duplica.
@Test func finalThatRepeatsAnEarlierPieceIsIgnored() {
    var p = PhraseTranscript()
    let s = p.newSegment()
    for t in ["Vou", "Vou lá", "E", "E veja assim", "Vou lá"] { p.update(s, t) }
    #expect(p.text == "Vou lá E veja assim")
}

// Falou no mesmo instante em que ligou o microfone: conta como fala desde o começo.
@Test func speechDuringCalibrationCounts() {
    var d = SilenceDetector()
    let ev = run([(0.1, 1.5), (0.002, 2.5)], &d)
    #expect(ev.map(\.0) == [.speech, .pause, .end])
    #expect(ev.first!.1 <= 0.6)
}

// Frase que para no meio ("E veja se", "porque pode ser que"): espera um pouco mais pelo resto.
// Frase completa não espera nada a mais.
@Test func unfinishedPhrasesAreDetected() {
    for t in ["E veja se", "Isso aí até o final porque pode ser que", "Abre o", "manda pra", "fala com a", "Abre o uso da",
              "e depois,", "Volta lá no NuvemPro e"] {
        #expect(looksUnfinished(t), "\(t)")
    }
    for t in ["Abre o uso", "Volta lá no NuvemPro", "Pode enviar.", "O Claude respondeu?", "para", "", "Fecha a aba do Gmail"] {
        #expect(!looksUnfinished(t), "\(t)")
    }
}
