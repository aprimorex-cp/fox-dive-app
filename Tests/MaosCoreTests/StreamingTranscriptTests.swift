import Testing
@testable import MaosCore

// Motor novo da Apple: trechos fechados ficam; o trecho em andamento é trocado a cada palavra nova.
@Test func streamingTranscriptKeepsFinishedPiecesAndReplacesTheLiveOne() {
    var t = StreamingTranscript()
    t.apply(" Volta lá", isFinal: false)
    t.apply(" Volta lá no Claude", isFinal: false)
    #expect(t.text == "Volta lá no Claude")
    t.apply(" Volta lá no Claude respondeu.", isFinal: true)
    t.apply(" abre o", isFinal: false)
    #expect(t.text == "Volta lá no Claude respondeu. abre o")
    t.apply(" abre o uso da CPU do Mac", isFinal: true)
    #expect(t.text == "Volta lá no Claude respondeu. abre o uso da CPU do Mac")
}

@Test func streamingTranscriptStartsEmpty() {
    #expect(StreamingTranscript().text.isEmpty)
}

// O motor às vezes entrega a pontuação num pedaço separado: "Marta" e depois ".".
@Test func streamingTranscriptGluesPunctuationToTheWordBefore() {
    var t = StreamingTranscript()
    t.apply(" mensagem da Marta", isFinal: true)
    t.apply(" .", isFinal: true)
    t.apply("tudo bem", isFinal: true)
    t.apply(" ?", isFinal: false)
    #expect(t.text == "mensagem da Marta. tudo bem?")
}
