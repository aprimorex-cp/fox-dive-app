import Foundation

/// Um quadro em tons de cinza (0–255), linha por linha, de cima para baixo.
public struct GrayFrame: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]
    public init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width; self.height = height; self.pixels = pixels
    }
}

/// Retângulo na grade de células: começa em (col, row) e cobre cols × rows células.
public struct CellRect: Equatable, Sendable {
    public var col, row, cols, rows: Int
    public init(col: Int, row: Int, cols: Int, rows: Int) {
        self.col = col; self.row = row; self.cols = cols; self.rows = rows
    }
}

/// Compara dois quadros numa grade 32×18 para dizer onde a tela mudou.
public enum FrameDiff {
    public static let columns = 32, rows = 18
    /// Diferença média de brilho (0–255) para a célula contar como mudada.
    public static let threshold = 8.0
    /// Diferença (0–255) para um pixel contar como "forte".
    public static let strongPixelDifference = 24
    /// Com pelo menos este número de pixels fortes, a célula conta como mudada mesmo com a média baixa
    /// (letra digitada, caixinha marcada, ícone girando).
    public static let strongPixelsPerCell = 4

    /// Células da grade cuja diferença média entre `a` e `b` passa de `threshold` (estritamente maior), ou que têm
    /// pelo menos `strongPixelsPerCell` pixels com diferença acima de `strongPixelDifference`.
    /// Tamanhos diferentes, ou quadro inconsistente: todas.
    /// Índice = row × 32 + col. A coluna c cobre x em [c·w/32, (c+1)·w/32); a linha r, y em [r·h/18, (r+1)·h/18).
    public static func changedCells(_ a: GrayFrame, _ b: GrayFrame) -> Set<Int> {
        let all = Set(0..<(columns * rows))
        let w = a.width, h = a.height
        guard w == b.width, h == b.height, w > 0, h > 0,
              a.pixels.count == w * h, b.pixels.count == w * h else { return all }
        var changed = Set<Int>()
        a.pixels.withUnsafeBufferPointer { pa in
            b.pixels.withUnsafeBufferPointer { pb in
                for r in 0..<rows {
                    let y0 = r * h / rows, y1 = (r + 1) * h / rows
                    for c in 0..<columns {
                        let x0 = c * w / columns, x1 = (c + 1) * w / columns
                        let count = (x1 - x0) * (y1 - y0)
                        guard count > 0 else { continue }
                        var sum = 0, strong = 0
                        for y in y0..<y1 {
                            let row = y * w
                            for x in x0..<x1 {
                                let d = abs(Int(pa[row + x]) - Int(pb[row + x]))
                                sum += d
                                if d > strongPixelDifference { strong += 1 }
                            }
                        }
                        if Double(sum) / Double(count) > threshold || strong >= strongPixelsPerCell {
                            changed.insert(r * columns + c)
                        }
                    }
                }
            }
        }
        return changed
    }

    /// O menor retângulo de células que contém todas as mudadas; `nil` se nenhuma.
    public static func bounds(_ cells: Set<Int>) -> CellRect? {
        guard !cells.isEmpty else { return nil }
        let cols = cells.map { $0 % columns }, rws = cells.map { $0 / columns }
        let c0 = cols.min()!, c1 = cols.max()!, r0 = rws.min()!, r1 = rws.max()!
        return CellRect(col: c0, row: r0, cols: c1 - c0 + 1, rows: r1 - r0 + 1)
    }

    /// O retângulo em pixels de uma imagem de `imageSize` (largura, altura).
    public static func pixels(_ r: CellRect, imageSize: (Int, Int)) -> (x: Int, y: Int, width: Int, height: Int) {
        let (w, h) = imageSize
        let x0 = r.col * w / columns, x1 = (r.col + r.cols) * w / columns
        let y0 = r.row * h / rows, y1 = (r.row + r.rows) * h / rows
        return (x0, y0, x1 - x0, y1 - y0)
    }
}

/// Há quanto tempo a tela está parada, e o que mudou desde a última marca.
public struct StillTracker: Sendable {
    private var firstFrameAt: Double?
    private var lastChangeAt: Double?
    public private(set) var cellsSinceMark: Set<Int> = []

    public init() {}

    /// Registra um quadro: `changed` é se ele difere do anterior.
    public mutating func note(changed: Bool, at time: Double) {
        if firstFrameAt == nil { firstFrameAt = time }
        if changed { lastChangeAt = time }
    }

    /// Segundos desde a última mudança. Se nenhum quadro mudou ainda, desde o primeiro quadro visto;
    /// 0 se nunca viu quadro.
    public func stillFor(now: Double) -> Double {
        guard let start = lastChangeAt ?? firstFrameAt else { return 0 }
        return max(0, now - start)
    }

    /// Soma células mudadas ao conjunto desde o último `mark()`.
    public mutating func add(_ cells: Set<Int>) { cellsSinceMark.formUnion(cells) }

    /// Zera o conjunto de células mudadas.
    public mutating func mark() { cellsSinceMark = [] }
}
