import Foundation
import CoreGraphics
import Accelerate

/// Imagem em RGB, valores de 0 a 1, canais intercalados, linha por linha a partir do topo.
public struct RGBImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var pixels: [Float]

    public init(width: Int, height: Int, pixels: [Float]) {
        self.width = width; self.height = height; self.pixels = pixels
    }

    /// Desenha o `CGImage` num contexto RGB de 8 bits e converte para 0–1.
    public init?(cgImage: CGImage) {
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drew = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }
        var px = [Float](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) {
            px[i * 3] = Float(bytes[i * 4]) / 255
            px[i * 3 + 1] = Float(bytes[i * 4 + 1]) / 255
            px[i * 3 + 2] = Float(bytes[i * 4 + 2]) / 255
        }
        self.init(width: w, height: h, pixels: px)
    }

    /// Muda o tamanho: média por área ao reduzir, interpolação linear ao ampliar.
    public func resized(width newW: Int, height newH: Int) -> RGBImage {
        guard newW > 0, newH > 0, width > 0, height > 0 else { return RGBImage(width: max(newW, 0), height: max(newH, 0), pixels: []) }
        if newW == width && newH == height { return self }
        let xw = RGBImage.weights(src: width, dst: newW)
        let yw = RGBImage.weights(src: height, dst: newH)
        // passo horizontal: width → newW
        var mid = [Float](repeating: 0, count: newW * height * 3)
        for y in 0..<height {
            for x in 0..<newW {
                var r: Float = 0, g: Float = 0, b: Float = 0
                for (sx, wt) in xw[x] {
                    let i = (y * width + sx) * 3
                    r += pixels[i] * wt; g += pixels[i + 1] * wt; b += pixels[i + 2] * wt
                }
                let o = (y * newW + x) * 3
                mid[o] = r; mid[o + 1] = g; mid[o + 2] = b
            }
        }
        // passo vertical: height → newH
        var out = [Float](repeating: 0, count: newW * newH * 3)
        for y in 0..<newH {
            for x in 0..<newW {
                var r: Float = 0, g: Float = 0, b: Float = 0
                for (sy, wt) in yw[y] {
                    let i = (sy * newW + x) * 3
                    r += mid[i] * wt; g += mid[i + 1] * wt; b += mid[i + 2] * wt
                }
                let o = (y * newW + x) * 3
                out[o] = r; out[o + 1] = g; out[o + 2] = b
            }
        }
        return RGBImage(width: newW, height: newH, pixels: out)
    }

    /// Pesos de cada pixel de destino sobre a origem, numa dimensão.
    private static func weights(src: Int, dst: Int) -> [[(Int, Float)]] {
        let r = Double(src) / Double(dst)
        return (0..<dst).map { i in
            if r > 1 {
                let a = Double(i) * r, b = Double(i + 1) * r
                var list: [(Int, Float)] = []
                var s = Int(a.rounded(.down))
                while Double(s) < b && s < src {
                    let overlap = min(b, Double(s + 1)) - max(a, Double(s))
                    if overlap > 0 { list.append((s, Float(overlap / r))) }
                    s += 1
                }
                return list
            }
            let c = (Double(i) + 0.5) * r - 0.5
            let i0 = Int(c.rounded(.down)), f = Float(c - Double(i0))
            let a = min(max(i0, 0), src - 1), b = min(max(i0 + 1, 0), src - 1)
            return [(a, 1 - f), (b, f)]
        }
    }

    /// Recorta a interseção de `r` com a imagem (coordenadas arredondadas); nil se for vazia.
    public func cropped(_ r: CGRect) -> RGBImage? {
        let x0 = max(0, Int(r.minX.rounded())), y0 = max(0, Int(r.minY.rounded()))
        let x1 = min(width, Int(r.maxX.rounded())), y1 = min(height, Int(r.maxY.rounded()))
        guard x1 > x0, y1 > y0 else { return nil }
        let w = x1 - x0, h = y1 - y0
        var out = [Float](repeating: 0, count: w * h * 3)
        for y in 0..<h {
            let from = ((y0 + y) * width + x0) * 3
            out.replaceSubrange((y * w * 3)..<((y + 1) * w * 3), with: pixels[from..<(from + w * 3)])
        }
        return RGBImage(width: w, height: h, pixels: out)
    }
}

/// Onde um pedaço foi achado: centro em pixels da imagem de destino, escala (destino ÷ origem) e semelhança (−1 a 1).
public struct RefMatch: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var scale: Double
    public var score: Double
    public init(x: Double, y: Double, scale: Double, score: Double) {
        self.x = x; self.y = y; self.scale = scale; self.score = score
    }
}

/// Procura um pedaço de imagem dentro de outra por correlação normalizada em RGB.
public enum RefMatcher {
    /// Fração de cada lado ignorada na comparação: só o miolo de 70% conta (as bordas pegam fundo e sombra).
    private static let inset = 0.15
    /// Redução da busca grossa.
    private static let coarseFactor = 4
    /// Folga do refino em resolução cheia, em pixels.
    private static let refineRadius = 6

    /// Os 70% centrais de `r`, para quem precisa do retângulo. `locate` já aplica este miolo por dentro: não recorte antes de chamá-lo.
    public static func core(_ r: CGRect) -> CGRect {
        let dx = r.width * inset, dy = r.height * inset
        return CGRect(x: r.minX + dx, y: r.minY + dy, width: r.width - 2 * dx, height: r.height - 2 * dy)
    }

    /// De 0,40 a 2,50: passos geométricos de ×1,08, o 1,00 exato (a tela da própria referência) e, no fim, o 2,50 exato.
    public static func wideScales() -> [Double] {
        var out: [Double] = []
        var s = 0.40
        while s <= 2.50 + 1e-9 { out.append(s); s *= 1.08 }
        out = including(1.0, in: out, minRatio: 1.04)
        return including(2.50, in: out, minRatio: 1.04)   // fecha o intervalo em 2,50
    }

    /// De s×0,90 a s×1,10 em passos de ×1,02, com o próprio `s` exato.
    public static func narrowScales(around s: Double) -> [Double] {
        var out: [Double] = []
        var f = 0.90
        while f <= 1.10 + 1e-9 { out.append(s * f); f *= 1.02 }
        return including(s, in: out, minRatio: 1.01)
    }

    /// Põe `exact` na lista ordenada e tira os vizinhos a menos de `minRatio` dele (quase repetidos).
    private static func including(_ exact: Double, in list: [Double], minRatio: Double) -> [Double] {
        (list.filter { max($0, exact) / min($0, exact) >= minRatio } + [exact]).sorted()
    }

    /// Como `locate(_:in:scales:)`; se a melhor semelhança ficar abaixo de 0,5 e houver `fallback`,
    /// procura de novo nessas escalas e fica com o melhor dos dois.
    public static func locate(_ patch: RGBImage, in image: RGBImage, scales: [Double], fallback: [Double]?) -> RefMatch? {
        let first = locate(patch, in: image, scales: scales)
        guard let fallback, (first?.score ?? -1) < retryBelow else { return first }
        guard let again = locate(patch, in: image, scales: fallback) else { return first }
        guard let first else { return again }
        return again.score > first.score ? again : first
    }

    /// Semelhança abaixo da qual a busca estreita tenta de novo com as escalas largas.
    public static let retryBelow = 0.5

    /// Acha `patch` em `image` na melhor das `scales`. Nil se nenhuma escala cabe na imagem.
    /// Pedaço liso (sem variação) dá semelhança 0.
    public static func locate(_ patch: RGBImage, in image: RGBImage, scales: [Double]) -> RefMatch? {
        guard patch.width > 0, patch.height > 0, image.width > 0, image.height > 0,
              patch.pixels.count == patch.width * patch.height * 3,
              image.pixels.count == image.width * image.height * 3 else { return nil }
        let full = Plane(image)
        var coarse: Plane?                    // criado só se algum pedaço usar a busca grossa
        var best: (score: Double, scale: Double, u: Int, v: Int, f: Int, cx: Int, cy: Int)?

        for s in scales where s > 0 {
            let pw = Int((Double(patch.width) * s).rounded()), ph = Int((Double(patch.height) * s).rounded())
            guard pw >= 2, ph >= 2, pw <= image.width, ph <= image.height else { continue }
            let scaled = patch.resized(width: pw, height: ph)
            let c = intCore(pw, ph)
            guard c.w > 0, c.h > 0 else { continue }
            let f = min(c.w, c.h) >= 16 ? coarseFactor : 1
            // miolo cortado num múltiplo de f, centrado
            let w4 = c.w / f * f, h4 = c.h / f * f
            let cx = c.x + (c.w - w4) / 2, cy = c.y + (c.h - h4) / 2
            guard var core = scaled.cropped(CGRect(x: cx, y: cy, width: w4, height: h4)) else { continue }
            if f > 1 { core = reduce(core, by: f) }
            guard let tmpl = Template(core) else { continue }
            let plane: Plane
            if f == 1 { plane = full } else {
                if coarse == nil { coarse = Plane(reduce(image, by: f)) }
                plane = coarse!
            }
            guard tmpl.w <= plane.w, tmpl.h <= plane.h else { continue }
            let hit = plane.scan(tmpl, xs: 0...(plane.w - tmpl.w), ys: 0...(plane.h - tmpl.h))
            if best == nil || hit.score > best!.score {
                best = (hit.score, s, hit.x, hit.y, f, cx, cy)
            }
        }
        guard let b = best else { return nil }

        // Refino em resolução cheia, com a melhor escala.
        let pw = Int((Double(patch.width) * b.scale).rounded()), ph = Int((Double(patch.height) * b.scale).rounded())
        let scaled = patch.resized(width: pw, height: ph)
        let c = intCore(pw, ph)
        guard let coreImg = scaled.cropped(CGRect(x: c.x, y: c.y, width: c.w, height: c.h)),
              let tmpl = Template(coreImg), tmpl.w <= full.w, tmpl.h <= full.h else {
            // pedaço liso: não há o que refinar; devolve a posição da busca com semelhança 0
            let cxp = Double(b.u * b.f - b.cx) + Double(pw) / 2, cyp = Double(b.v * b.f - b.cy) + Double(ph) / 2
            return RefMatch(x: cxp, y: cyp, scale: b.scale, score: 0)
        }
        // canto do miolo (cheio) previsto pela busca grossa
        let px = b.u * b.f - b.cx + c.x, py = b.v * b.f - b.cy + c.y
        let xlo = max(0, px - refineRadius), xhi = min(full.w - tmpl.w, px + refineRadius)
        let ylo = max(0, py - refineRadius), yhi = min(full.h - tmpl.h, py + refineRadius)
        let hit: (x: Int, y: Int, score: Double)
        if xlo <= xhi, ylo <= yhi {
            hit = full.scan(tmpl, xs: xlo...xhi, ys: ylo...yhi)
        } else {
            hit = full.scan(tmpl, xs: 0...(full.w - tmpl.w), ys: 0...(full.h - tmpl.h))
        }
        return RefMatch(x: Double(hit.x - c.x) + Double(pw) / 2,
                        y: Double(hit.y - c.y) + Double(ph) / 2,
                        scale: b.scale, score: hit.score)
    }

    /// O miolo em pixels inteiros.
    private static func intCore(_ pw: Int, _ ph: Int) -> (x: Int, y: Int, w: Int, h: Int) {
        let r = core(CGRect(x: 0, y: 0, width: pw, height: ph))
        let x0 = Int(r.minX.rounded()), y0 = Int(r.minY.rounded())
        let x1 = Int(r.maxX.rounded()), y1 = Int(r.maxY.rounded())
        return (x0, y0, x1 - x0, y1 - y0)
    }

    /// Média de blocos f×f (sobras da borda direita e de baixo são descartadas).
    private static func reduce(_ img: RGBImage, by f: Int) -> RGBImage {
        let w = img.width / f, h = img.height / f
        guard w > 0, h > 0 else { return RGBImage(width: 0, height: 0, pixels: []) }
        var out = [Float](repeating: 0, count: w * h * 3)
        let inv = 1 / Float(f * f)
        for y in 0..<h {
            for x in 0..<w {
                var r: Float = 0, g: Float = 0, b: Float = 0
                for dy in 0..<f {
                    var i = ((y * f + dy) * img.width + x * f) * 3
                    for _ in 0..<f { r += img.pixels[i]; g += img.pixels[i + 1]; b += img.pixels[i + 2]; i += 3 }
                }
                let o = (y * w + x) * 3
                out[o] = r * inv; out[o + 1] = g * inv; out[o + 2] = b * inv
            }
        }
        return RGBImage(width: w, height: h, pixels: out)
    }

    /// Pedaço a procurar: valores sem a média, para o produto escalar já dar a covariância.
    private struct Template {
        let w: Int, h: Int
        let values: [Float]
        let sumSquares: Double

        init?(_ img: RGBImage) {
            guard img.width > 0, img.height > 0 else { return nil }
            w = img.width; h = img.height
            var mean: Float = 0
            vDSP_meanv(img.pixels, 1, &mean, vDSP_Length(img.pixels.count))
            var neg = -mean
            var v = [Float](repeating: 0, count: img.pixels.count)
            vDSP_vsadd(img.pixels, 1, &neg, &v, 1, vDSP_Length(v.count))
            var ss: Float = 0
            vDSP_svesq(v, 1, &ss, vDSP_Length(v.count))
            values = v
            sumSquares = Double(ss)
        }
    }

    /// Imagem de destino com somas acumuladas (soma e soma dos quadrados dos três canais) para a variância de cada janela.
    private struct Plane {
        let w: Int, h: Int
        let pixels: [Float]
        private let sum: [Double], sum2: [Double]    // (w+1)×(h+1)

        init(_ img: RGBImage) {
            w = img.width; h = img.height; pixels = img.pixels
            let stride = w + 1
            var s = [Double](repeating: 0, count: stride * (h + 1))
            var s2 = s
            for y in 0..<h {
                var rowS = 0.0, rowS2 = 0.0
                for x in 0..<w {
                    let i = (y * w + x) * 3
                    let a = Double(img.pixels[i]), b = Double(img.pixels[i + 1]), c = Double(img.pixels[i + 2])
                    rowS += a + b + c
                    rowS2 += a * a + b * b + c * c
                    s[(y + 1) * stride + x + 1] = s[y * stride + x + 1] + rowS
                    s2[(y + 1) * stride + x + 1] = s2[y * stride + x + 1] + rowS2
                }
            }
            sum = s; sum2 = s2
        }

        /// Melhor posição (canto superior esquerdo do miolo) e semelhança dentro de xs × ys.
        func scan(_ t: Template, xs: ClosedRange<Int>, ys: ClosedRange<Int>) -> (x: Int, y: Int, score: Double) {
            guard t.sumSquares > 1e-6 else { return (xs.lowerBound, ys.lowerBound, 0) }   // pedaço liso
            let stride = w + 1
            let n = Double(t.w * t.h * 3)
            let rowLen = vDSP_Length(t.w * 3)
            var best = (x: xs.lowerBound, y: ys.lowerBound, score: -2.0)
            pixels.withUnsafeBufferPointer { img in
                t.values.withUnsafeBufferPointer { tv in
                    for y in ys {
                        for x in xs {
                            var dot = 0.0
                            for r in 0..<t.h {
                                var d: Float = 0
                                vDSP_dotpr(img.baseAddress! + ((y + r) * w + x) * 3, 1,
                                           tv.baseAddress! + r * t.w * 3, 1, &d, rowLen)
                                dot += Double(d)
                            }
                            let a = (y + t.h) * stride + x + t.w, b = y * stride + x + t.w
                            let c = (y + t.h) * stride + x, d0 = y * stride + x
                            let s = sum[a] - sum[b] - sum[c] + sum[d0]
                            let s2 = sum2[a] - sum2[b] - sum2[c] + sum2[d0]
                            let variance = max(1e-4, s2 - s * s / n)
                            let score = min(1, max(-1, dot / (variance * t.sumSquares).squareRoot()))
                            if score > best.score { best = (x, y, score) }
                        }
                    }
                }
            }
            return best
        }
    }
}
