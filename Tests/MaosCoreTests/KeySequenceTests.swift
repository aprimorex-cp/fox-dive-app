import Testing
@testable import MaosCore

// Fox: "permitir sequência de teclas em uma chamada só" (Sudoku precisa de 50+ números).
@Test func keySequenceParsesManyKeysInOneCall() throws {
    let seq = try KeyCombo.parseSequence("5 right 3 down cmd+a enter")
    #expect(seq.map(\.keyCode) == [23, 124, 20, 125, 0, 36])
    #expect(seq[4].flags == 0x100000)
}

@Test func keySequenceAcceptsSpacesAroundPlus() throws {
    #expect(try KeyCombo.parseSequence("cmd + shift + 4") == [KeyCombo(keyCode: 21, flags: 0x100000 | 0x20000)])
}

@Test func keySequenceRepeatsWithTimes() throws {
    // "right*3" = três vezes a seta para a direita.
    #expect(try KeyCombo.parseSequence("right*3 1").map(\.keyCode) == [124, 124, 124, 18])
}

@Test func keySequenceRejectsUnknownAndHuge() {
    #expect(throws: KeyComboError.self) { try KeyCombo.parseSequence("5 banana") }
    #expect(throws: KeyComboError.self) { try KeyCombo.parseSequence("right*500") }
    #expect(throws: KeyComboError.self) { try KeyCombo.parseSequence("   ") }
}

// Fox: "type muitas vezes não digita nada logo depois de um clique".
// Um caractere por evento (Chrome e Electron perdem eventos com vários) e Enter como tecla de verdade.
@Test func typingPlanSendsOneCharacterPerEventAndRealReturn() {
    #expect(typingPlan("ab\nc") == [.text(Array("a".utf16)), .text(Array("b".utf16)), .key(36), .text(Array("c".utf16))])
}

@Test func typingPlanKeepsEmojiTogether() {
    #expect(typingPlan("🦊!") == [.text(Array("🦊".utf16)), .text(Array("!".utf16))])
}

@Test func typingPlanSendsTabAsKey() {
    #expect(typingPlan("a\tb") == [.text(Array("a".utf16)), .key(48), .text(Array("b".utf16))])
}
