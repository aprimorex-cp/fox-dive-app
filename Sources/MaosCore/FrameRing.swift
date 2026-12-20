import Foundation

/// Memória curta do motor: guarda os quadros mais recentes, com teto de tempo e de bytes.
/// Pura e genérica; o motor de tela guarda quadros de imagem aqui.
public struct FrameRing<Frame> {
    private struct Entry {
        let frame: Frame
        let at: Double
        let bytes: Int
    }

    /// Tolerância para comparar tempos em ponto flutuante (evita descartar um quadro na borda por arredondamento).
    private static var epsilon: Double { 1e-9 }

    private var entries: [Entry] = []
    private let maxBytesLimit: Int

    /// Janela de tempo atual. Encolhe quando o teto de bytes obriga a descartar quadros.
    public private(set) var maxSeconds: Double

    public init(maxSeconds: Double, maxBytes: Int) {
        self.maxSeconds = maxSeconds
        self.maxBytesLimit = maxBytes
    }

    public var count: Int { entries.count }

    public var bytes: Int { entries.reduce(0) { $0 + $1.bytes } }

    public var latest: (frame: Frame, at: Double)? {
        entries.last.map { (frame: $0.frame, at: $0.at) }
    }

    public var timestamps: [Double] { entries.map(\.at) }

    /// Guarda o quadro e descarta os mais antigos que `maxSeconds` e os que estouram `maxBytes`.
    /// Se o teto de bytes obrigou a descartar, `maxSeconds` encolhe para o intervalo que coube. Nunca descarta o quadro recém-guardado.
    public mutating func append(_ frame: Frame, at: Double, bytes: Int) {
        entries.append(Entry(frame: frame, at: at, bytes: bytes))

        let cutoff = at - maxSeconds - Self.epsilon
        while entries.count > 1, let oldest = entries.first, oldest.at < cutoff {
            entries.removeFirst()
        }

        var totalBytes = self.bytes
        var droppedForBytes = false
        while entries.count > 1, totalBytes > maxBytesLimit {
            totalBytes -= entries.removeFirst().bytes
            droppedForBytes = true
        }

        if droppedForBytes, let oldest = entries.first {
            maxSeconds = max(0, at - oldest.at)
        }
    }

    public mutating func clear() {
        entries.removeAll()
    }
}
