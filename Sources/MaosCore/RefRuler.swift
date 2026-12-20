import Foundation

/// Régua entre a referência e a tela: `ref = screen × scale + (dx, dy)`.
public struct RefRuler: Sendable, Equatable {
    public var scale: Double
    public var dx: Double
    public var dy: Double

    public init(scale: Double, dx: Double, dy: Double) {
        self.scale = scale; self.dx = dx; self.dy = dy
    }

    /// Converte um ponto da referência para a tela (inverso de `ref = screen × scale + (dx, dy)`).
    public func toScreen(refX: Double, refY: Double) -> (x: Double, y: Double) {
        ((refX - dx) / scale, (refY - dy) / scale)
    }

    /// Monta a régua a partir de pares tela → referência.
    /// Com 2 ou mais pares: mínimos quadrados de uma escala e um deslocamento, usando x e y juntos.
    /// Com 1 par: a escala é a da sessão (ou a de reserva) e o deslocamento sai do par.
    /// Sem pares: nil. Pares todos no mesmo ponto da tela caem na regra de 1 par.
    public static func fit(pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)],
                           sessionScale: Double?, fallbackScale: Double) -> RefRuler? {
        guard let first = pairs.first else { return nil }
        if pairs.count >= 2 {
            let n = Double(pairs.count)
            let mSx = pairs.reduce(0) { $0 + $1.screenX } / n
            let mSy = pairs.reduce(0) { $0 + $1.screenY } / n
            let mRx = pairs.reduce(0) { $0 + $1.refX } / n
            let mRy = pairs.reduce(0) { $0 + $1.refY } / n
            var num = 0.0, den = 0.0
            for p in pairs {
                let ux = p.screenX - mSx, uy = p.screenY - mSy
                num += ux * (p.refX - mRx) + uy * (p.refY - mRy)
                den += ux * ux + uy * uy
            }
            if den > 0 {
                let s = num / den
                return RefRuler(scale: s, dx: mRx - s * mSx, dy: mRy - s * mSy)
            }
        }
        let s = sessionScale ?? fallbackScale
        return RefRuler(scale: s, dx: first.refX - s * first.screenX, dy: first.refY - s * first.screenY)
    }

    /// Escalas aceitas para uma régua (as mesmas da busca larga).
    public static let scaleRange = 0.40...2.50
    /// Maior distância, em pixels da tela, entre onde a régua põe uma âncora e onde ela foi achada.
    public static let maxResidual = 6.0

    /// Quanto cada par fica fora da régua, em pixels da tela.
    public func residuals(_ pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)]) -> [Double] {
        pairs.map { p in
            hypot(p.screenX * scale + dx - p.refX, p.screenY * scale + dy - p.refY) / abs(scale)
        }
    }

    /// A régua só vale com escala entre 0,40 e 2,50 e todas as âncoras a até 6 px dela.
    public func fits(_ pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)]) -> Bool {
        Self.scaleRange.contains(scale) && residuals(pairs).allSatisfy { $0 <= Self.maxResidual }
    }

    /// `fit` conferido. Régua que não vale: com 3 ou mais pares, tira a âncora pior e monta de novo uma vez;
    /// se ainda não valer (ou com menos pares), nil: as âncoras não combinam com a referência.
    /// A pior é a que, tirada, deixa as outras mais coladas na régua delas (o resíduo da régua com todas engana:
    /// a âncora errada puxa a régua para si e faz uma certa parecer a pior).
    public static func checkedFit(pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)],
                                  sessionScale: Double?, fallbackScale: Double) -> RefRuler? {
        guard let r = fit(pairs: pairs, sessionScale: sessionScale, fallbackScale: fallbackScale) else { return nil }
        if r.fits(pairs) { return r }
        guard pairs.count >= 3 else { return nil }
        var best: (ruler: RefRuler, rest: [(screenX: Double, screenY: Double, refX: Double, refY: Double)], worst: Double)?
        for i in pairs.indices {
            var rest = pairs
            rest.remove(at: i)
            guard let again = fit(pairs: rest, sessionScale: sessionScale, fallbackScale: fallbackScale),
                  again.scale != 0 else { continue }
            let worst = again.residuals(rest).max() ?? 0
            if best == nil || worst < best!.worst { best = (again, rest, worst) }
        }
        guard let best, best.ruler.fits(best.rest) else { return nil }
        return best.ruler
    }

    /// Mínimo de achados bons para fixar a escala da sessão: um só pode estar errado.
    public static let minSessionSamples = 3

    /// Escala da sessão: mediana das escalas com semelhança acima de 0,7, com pelo menos 3 delas (senão nil).
    /// Com quantidade par, é a média dos dois valores do meio.
    public static func sessionScale(_ matches: [RefMatch]) -> Double? {
        let scales = matches.filter { $0.score > 0.7 }.map(\.scale).sorted()
        guard scales.count >= minSessionSamples else { return nil }
        let mid = scales.count / 2
        if scales.count % 2 == 1 { return scales[mid] }
        return (scales[mid - 1] + scales[mid]) / 2
    }
}

/// Passo do `alinhar`: o que fazer depois de medir o erro da peça.
public enum AlignStep: Equatable {
    case done(residual: Double)
    case joined
    case nudge(dx: Double, dy: Double)
    case gaveUp(residual: Double)
    case stopped
    /// Erro grande demais para um ajuste: para sem arrastar.
    case tooFar(residual: Double)
    /// A peça achada de novo tem semelhança baixa: pode ser outra coisa, então não confia nela.
    case lostPiece
}

/// Decisão pura do `alinhar`, em pixels da tela.
public enum AlignDecision {
    /// Erro aceito, em pixels.
    public static let tolerance = 3.0
    /// Máximo de ajustes por alinhamento.
    public static let maxNudges = 3
    /// Quanto uma âncora pode mexer; mais que isso, a peça grudou no grupo.
    public static let anchorMoveLimit = 3.0
    /// Maior erro que um ajuste corrige, em pixels; mais que isso, a peça achada pode não ser ela.
    public static let maxNudgeError = 25.0
    /// Semelhança mínima da peça achada de novo para ajustar ou dizer que encaixou.
    public static let minRefindScore = 0.6

    /// `errorX`/`errorY` são alvo menos atual; `anchorsMoved` é o maior deslocamento de uma âncora;
    /// `pieceScore` é a semelhança da peça achada de novo.
    /// Ordem: parado pelo usuário, peça mal achada, âncora mexida, dentro da tolerância, limite de ajustes,
    /// erro grande demais, ajustar.
    public static func next(errorX: Double, errorY: Double, anchorsMoved: Double, pieceScore: Double,
                            nudgesDone: Int, stopped: Bool) -> AlignStep {
        if stopped { return .stopped }
        if pieceScore < minRefindScore { return .lostPiece }
        if anchorsMoved > anchorMoveLimit { return .joined }
        let residual = (errorX * errorX + errorY * errorY).squareRoot()
        if residual <= tolerance { return .done(residual: residual) }
        if nudgesDone >= maxNudges { return .gaveUp(residual: residual) }
        if residual > maxNudgeError { return .tooFar(residual: residual) }
        return .nudge(dx: errorX, dy: errorY)
    }
}
