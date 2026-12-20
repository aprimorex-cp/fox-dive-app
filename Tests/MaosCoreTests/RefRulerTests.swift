import Testing
@testable import MaosCore

@Test func rulerFromTwoPairsRecoversScaleAndOffset() {
    let r = RefRuler.fit(pairs: [(100, 100, 50, 60), (300, 100, 150, 60)], sessionScale: nil, fallbackScale: 1)!
    #expect(abs(r.scale - 0.5) < 1e-6 && abs(r.dx - 0) < 1e-6 && abs(r.dy - 10) < 1e-6)
    let p = r.toScreen(refX: 100, refY: 60); #expect(abs(p.x - 200) < 1e-6 && abs(p.y - 100) < 1e-6)
}

@Test func rulerFromOnePairUsesSessionScale() {
    let r = RefRuler.fit(pairs: [(100, 100, 50, 60)], sessionScale: 0.5, fallbackScale: 2)!
    #expect(r.scale == 0.5 && r.dx == 0 && r.dy == 10)
}

@Test func rulerWithoutPairsIsNil() { #expect(RefRuler.fit(pairs: [], sessionScale: 1, fallbackScale: 1) == nil) }

@Test func sessionScaleIgnoresWeakMatches() {
    let ms = [RefMatch(x: 0, y: 0, scale: 1.0, score: 0.9), RefMatch(x: 0, y: 0, scale: 1.02, score: 0.8),
              RefMatch(x: 0, y: 0, scale: 1.04, score: 0.75), RefMatch(x: 0, y: 0, scale: 2.0, score: 0.3)]
    #expect(RefRuler.sessionScale(ms) == 1.02)
    #expect(RefRuler.sessionScale([RefMatch(x: 0, y: 0, scale: 2, score: 0.2)]) == nil)
}

@Test func alignDecisions() {
    #expect(AlignDecision.next(errorX: 1, errorY: 2, anchorsMoved: 0, pieceScore: 0.9, nudgesDone: 0, stopped: false) == .done(residual: (5.0).squareRoot()))
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 0, pieceScore: 0.9, nudgesDone: 1, stopped: false) == .nudge(dx: 10, dy: 0))
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 0, pieceScore: 0.9, nudgesDone: 3, stopped: false) == .gaveUp(residual: 10))
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 12, pieceScore: 0.9, nudgesDone: 0, stopped: false) == .joined)
}

@Test func stopEndsAlignment() {
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 12, pieceScore: 0.9, nudgesDone: 0, stopped: true) == .stopped)
}

// MARK: - Revisão final

@Test func sessionScaleNeedsThreeGoodMatches() {
    let two = [RefMatch(x: 0, y: 0, scale: 1.0, score: 0.9), RefMatch(x: 0, y: 0, scale: 1.1, score: 0.8),
               RefMatch(x: 0, y: 0, scale: 0.5, score: 0.6)]
    #expect(RefRuler.sessionScale(two) == nil)
    #expect(RefRuler.sessionScale([RefMatch(x: 0, y: 0, scale: 0.43, score: 0.85)]) == nil)
}

@Test func checkedFitKeepsAGoodRuler() {
    // ref = screen × 0,5 + (0, 10)
    let pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)] =
        [(100, 100, 50, 60), (300, 100, 150, 60), (100, 300, 50, 160)]
    let r = RefRuler.checkedFit(pairs: pairs, sessionScale: nil, fallbackScale: 1)!
    #expect(abs(r.scale - 0.5) < 1e-6 && abs(r.dx) < 1e-6 && abs(r.dy - 10) < 1e-6)
}

@Test func checkedFitDropsOneWrongAnchorAmongThree() {
    let pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)] =
        [(100, 100, 50, 60), (300, 100, 150, 60), (200, 300, 20, 30)]   // a terceira deveria dar (100, 160)
    let r = RefRuler.checkedFit(pairs: pairs, sessionScale: nil, fallbackScale: 1)!
    #expect(abs(r.scale - 0.5) < 1e-6 && abs(r.dx) < 1e-6 && abs(r.dy - 10) < 1e-6)
}

@Test func checkedFitRefusesTwoAnchorsThatDisagree() {
    // x diz escala 0,5; y diz que as duas estão 30 px de referência uma da outra sem diferença na tela.
    let pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)] = [(100, 100, 50, 60), (300, 100, 150, 90)]
    #expect(RefRuler.fit(pairs: pairs, sessionScale: nil, fallbackScale: 1) != nil)
    #expect(RefRuler.checkedFit(pairs: pairs, sessionScale: nil, fallbackScale: 1) == nil)
}

@Test func checkedFitRefusesNegativeScale() {
    let pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)] = [(100, 100, 50, 60), (300, 100, 10, 60)]
    #expect(RefRuler.fit(pairs: pairs, sessionScale: nil, fallbackScale: 1)!.scale < 0)
    #expect(RefRuler.checkedFit(pairs: pairs, sessionScale: nil, fallbackScale: 1) == nil)
    #expect(RefRuler.checkedFit(pairs: [], sessionScale: nil, fallbackScale: 1) == nil)
}

@Test func nudgeOnlyForSmallErrors() {
    #expect(AlignDecision.next(errorX: 25, errorY: 0, anchorsMoved: 0, pieceScore: 0.9, nudgesDone: 0, stopped: false) == .nudge(dx: 25, dy: 0))
    #expect(AlignDecision.next(errorX: 30, errorY: 40, anchorsMoved: 0, pieceScore: 0.9, nudgesDone: 0, stopped: false) == .tooFar(residual: 50))
}

@Test func weakRefindIsNotTrusted() {
    // Semelhança abaixo de 0,6: nem ajuste nem "Encaixou".
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 0, pieceScore: 0.55, nudgesDone: 0, stopped: false) == .lostPiece)
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 12, pieceScore: 0.55, nudgesDone: 0, stopped: false) == .lostPiece)
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 12, pieceScore: 0.6, nudgesDone: 0, stopped: false) == .joined)
    #expect(AlignDecision.next(errorX: 10, errorY: 0, anchorsMoved: 0, pieceScore: 0.3, nudgesDone: 0, stopped: true) == .stopped)
}
