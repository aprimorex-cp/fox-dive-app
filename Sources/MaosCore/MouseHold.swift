import CoreGraphics
import Foundation

/// Botão esquerdo segurado em etapas (mouse_down, mouse_move, mouse_up), em pontos da tela.
/// O Fox pega uma peça, leva até o lugar, confere com screenshot ou zoom e só então solta.
public struct MouseHold: Sendable {
    /// Sem mouse_up por este tempo, o app solta o botão sozinho.
    public static let maxSeconds = 60.0
    /// Maior salto entre dois pontos do trajeto, em pontos da tela.
    public static let maxStep = 6.0
    public static let minSteps = 8
    /// O que o Fox pode fazer com o botão apertado: olhar, esperar, mover e soltar.
    public static let allowedWhileHeld: Set<String> = ["screenshot", "zoom", "wait", "wait_still", "changes", "mouse_move", "mouse_up", "mouse_down"]

    public private(set) var position: CGPoint?
    private var since = 0.0

    public init() {}

    public var isHeld: Bool { position != nil }

    public mutating func down(at p: CGPoint, now: Double) throws {
        guard position == nil else {
            throw KeyComboError(description: "O botão já está apertado. Use mouse_move para levar ou mouse_up para soltar.")
        }
        position = p
        since = now
    }

    /// Devolve de onde o mouse sai.
    @discardableResult
    public mutating func move(to p: CGPoint) throws -> CGPoint {
        guard let from = position else { throw Self.notHeld }
        position = p
        return from
    }

    /// Devolve onde o botão estava.
    @discardableResult
    public mutating func up() throws -> CGPoint {
        guard let at = position else { throw Self.notHeld }
        position = nil
        return at
    }

    public func expired(now: Double) -> Bool {
        isHeld && now - since > Self.maxSeconds
    }

    /// Trajeto suave de a até b: etapas de no máximo `maxStep`, mais lentas no começo e no fim.
    public static func path(from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        let dist = hypot(b.x - a.x, b.y - a.y)
        // A suavização acelera no meio: o maior salto é até 1,6× a média, então conta com essa folga.
        let n = max(minSteps, Int((dist * 1.6 / maxStep).rounded(.up)))
        return (1...n).map { i in
            let t = Double(i) / Double(n)
            let e = t * t * (3 - 2 * t)
            return i == n ? b : CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e)
        }
    }

    private static let notHeld = KeyComboError(description: "Nenhum botão apertado. Use mouse_down primeiro.")
}
