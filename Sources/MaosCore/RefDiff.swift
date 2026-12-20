import Foundation
import CoreGraphics

/// Onde a tela difere da referência, na grade 32×18 do `FrameDiff`.
public enum RefDiff {
    public static let maxRects = 5

    private static func gray(_ img: RGBImage) -> GrayFrame {
        let n = img.width * img.height
        var out = [UInt8](repeating: 0, count: n)
        for i in 0..<n {
            let g = (img.pixels[i * 3] + img.pixels[i * 3 + 1] + img.pixels[i * 3 + 2]) / 3 * 255
            out[i] = UInt8(max(0, min(255, g.rounded())))
        }
        return GrayFrame(width: img.width, height: img.height, pixels: out)
    }

    /// Percentual de células iguais (divisão inteira) e até 5 retângulos das regiões diferentes,
    /// as maiores primeiro, em pixels da imagem. Tamanhos diferentes: 0% e a tela inteira.
    public static func compare(screen: RGBImage, ref: RGBImage) -> (equalPercent: Int, rects: [CGRect]) {
        guard screen.width == ref.width, screen.height == ref.height else {
            return (0, [CGRect(x: 0, y: 0, width: screen.width, height: screen.height)])
        }
        let cols = FrameDiff.columns, rows = FrameDiff.rows
        let changed = FrameDiff.changedCells(gray(screen), gray(ref))
        let equal = (cols * rows - changed.count) * 100 / (cols * rows)

        var seen = Set<Int>()
        var groups: [[Int]] = []
        for start in changed.sorted() where !seen.contains(start) {
            var group: [Int] = [], stack = [start]
            seen.insert(start)
            while let cell = stack.popLast() {
                group.append(cell)
                let c = cell % cols, r = cell / cols
                for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let nc = c + dc, nr = r + dr
                    guard nc >= 0, nc < cols, nr >= 0, nr < rows else { continue }
                    let n = nr * cols + nc
                    if changed.contains(n), seen.insert(n).inserted { stack.append(n) }
                }
            }
            groups.append(group)
        }
        let rects = groups.sorted { $0.count > $1.count }.prefix(maxRects).compactMap { g -> CGRect? in
            guard let b = FrameDiff.bounds(Set(g)) else { return nil }
            let p = FrameDiff.pixels(b, imageSize: (screen.width, screen.height))
            return CGRect(x: p.x, y: p.y, width: p.width, height: p.height)
        }
        return (equal, Array(rects))
    }
}
