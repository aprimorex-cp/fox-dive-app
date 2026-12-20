import CoreGraphics
import Testing
@testable import MaosCore

// Segurar, mover e soltar em etapas: o Fox confere o encaixe antes de soltar.
@Test func holdFollowsDownMoveUp() throws {
    var h = MouseHold()
    #expect(!h.isHeld)
    try h.down(at: CGPoint(x: 100, y: 100), now: 0)
    #expect(h.isHeld)
    let from = try h.move(to: CGPoint(x: 300, y: 200))
    #expect(from == CGPoint(x: 100, y: 100))
    #expect(h.position == CGPoint(x: 300, y: 200))
    let last = try h.up()
    #expect(last == CGPoint(x: 300, y: 200))
    #expect(!h.isHeld)
}

@Test func holdRefusesOutOfOrderSteps() throws {
    var h = MouseHold()
    #expect(throws: (any Error).self) { _ = try h.move(to: .zero) }
    #expect(throws: (any Error).self) { _ = try h.up() }
    try h.down(at: .zero, now: 0)
    #expect(throws: (any Error).self) { try h.down(at: .zero, now: 1) }
}

// Botão esquecido apertado: depois de 60 s ele precisa ser solto sozinho.
@Test func holdExpiresAfterSixtySeconds() throws {
    var h = MouseHold()
    #expect(!h.expired(now: 1000))
    try h.down(at: .zero, now: 10)
    #expect(!h.expired(now: 69.9))
    #expect(h.expired(now: 70.1))
}

// Trajeto em etapas pequenas, sem saltos, terminando exatamente no destino.
@Test func pathIsSmoothAndEndsAtTheTarget() {
    let a = CGPoint(x: 100, y: 100), b = CGPoint(x: 700, y: 400)
    let p = MouseHold.path(from: a, to: b)
    #expect(p.last == b)
    #expect(p.count >= 8)
    var prev = a
    for q in p {
        #expect(hypot(q.x - prev.x, q.y - prev.y) <= MouseHold.maxStep + 0.001)
        prev = q
    }
}

@Test func shortPathStillHasSeveralSteps() {
    let p = MouseHold.path(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 12, y: 10))
    #expect(p.count >= 8 && p.last == CGPoint(x: 12, y: 10))
}

// Com o botão apertado, só olhar, esperar, mover e soltar; o resto faria bagunça na tela.
@Test func onlyLookingAndMovingWhileHeld() {
    for t in ["screenshot", "zoom", "wait", "mouse_move", "mouse_up"] { #expect(MouseHold.allowedWhileHeld.contains(t)) }
    for t in ["click", "drag", "drag_many", "key", "type", "press", "open_app", "scroll"] { #expect(!MouseHold.allowedWhileHeld.contains(t)) }
}

@Test func lookingToolsAreAllowedWhileHolding() {
    #expect(MouseHold.allowedWhileHeld.contains("wait_still"))
    #expect(MouseHold.allowedWhileHeld.contains("changes"))
}

@Test func alignIsNotAllowedWhileHeld() { #expect(!MouseHold.allowedWhileHeld.contains("alinhar")) }
