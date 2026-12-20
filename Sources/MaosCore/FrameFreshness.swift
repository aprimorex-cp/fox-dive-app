import Foundation

/// Regra de frescor: diz se um quadro guardado na memória serve como foto de `screenshot`.
public enum FrameFreshness {
    /// Idade máxima, em segundos, de um quadro que ainda serve como foto.
    public static let maxAge = 0.15

    /// O quadro serve como foto se nasceu depois do fim da última ação, tem menos de `maxAge` e o tamanho pedido.
    public static func isFresh(capturedAt: Double, lastActionEnd: Double, now: Double,
                               size: (Int, Int), expected: (Int, Int)) -> Bool {
        capturedAt > lastActionEnd
            && now - capturedAt < maxAge
            && size.0 == expected.0
            && size.1 == expected.1
    }
}
