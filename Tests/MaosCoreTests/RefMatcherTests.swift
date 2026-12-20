import Foundation
import Testing
import CoreGraphics
@testable import MaosCore

@Test func findsPatchAtItsPlace() {
    let ref = noise(w: 400, h: 300, seed: 1)
    let patch = ref.cropped(CGRect(x: 120, y: 80, width: 60, height: 60))!
    let m = RefMatcher.locate(patch, in: ref, scales: [1.0])!
    #expect(abs(m.x - 150) <= 1 && abs(m.y - 110) <= 1)
    #expect(m.score > 0.95)
}

@Test func findsPatchAtScaleTwo() {
    let ref = noise(w: 400, h: 300, seed: 2)
    let small = ref.resized(width: 200, height: 150)
    let patch = small.cropped(CGRect(x: 50, y: 40, width: 40, height: 40))!   // centro (70,60) na pequena
    let m = RefMatcher.locate(patch, in: ref, scales: RefMatcher.wideScales())!
    #expect(abs(m.x - 140) <= 3 && abs(m.y - 120) <= 3)
    #expect(abs(m.scale - 2.0) < 0.1)
}

@Test func findsPatchAtScaleNinetyAndOneTen() {
    for s in [0.9, 1.1] {
        let ref = noise(w: 400, h: 300, seed: 3)
        let big = ref.resized(width: Int(400 / s), height: Int(300 / s))
        let patch = big.cropped(CGRect(x: 100, y: 100, width: 60, height: 60))!
        let m = RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: s))!
        #expect(abs(m.x - 130 * s) <= 3 && abs(m.y - 130 * s) <= 3)
    }
}

@Test func absentPatchGivesLowScore() {
    let m = RefMatcher.locate(noise(w: 60, h: 60, seed: 9), in: noise(w: 400, h: 300, seed: 4), scales: [1.0])
    #expect((m?.score ?? 0) < 0.5)
}

@Test func flatPatchGivesLowScore() {
    let flat = RGBImage(width: 60, height: 60, pixels: .init(repeating: 0.9, count: 60 * 60 * 3))
    let m = RefMatcher.locate(flat, in: noise(w: 400, h: 300, seed: 5), scales: [1.0])
    #expect((m?.score ?? 0) < 0.5)
}

@Test func coreKeepsSeventyPercent() {
    #expect(RefMatcher.core(CGRect(x: 0, y: 0, width: 100, height: 100)) == CGRect(x: 15, y: 15, width: 70, height: 70))
}

@Test func cgImageKeepsColorsAndOrientation() {
    // 2×2: cima = vermelho, verde; baixo = azul, branco.
    let bytes: [UInt8] = [255, 0, 0, 255,   0, 255, 0, 255,   0, 0, 255, 255,   255, 255, 255, 255]
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let cg = CGImage(width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
                     space: CGColorSpaceCreateDeviceRGB(),
                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                     provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let img = RGBImage(cgImage: cg)!
    #expect(img.width == 2 && img.height == 2)
    #expect(img.pixels == [1, 0, 0,  0, 1, 0,  0, 0, 1,  1, 1, 1])
}

@Test func cropOutsideTheImageIsNil() {
    let img = noise(w: 20, h: 20, seed: 6)
    #expect(img.cropped(CGRect(x: 30, y: 30, width: 10, height: 10)) == nil)
    #expect(img.cropped(CGRect(x: 10, y: 10, width: 30, height: 30))?.width == 10)
}

@Test func wideScalesCoverTheRange() {
    let s = RefMatcher.wideScales()
    #expect(s.first == 0.40 && s.last == 2.50)
    #expect(zip(s, s.dropFirst()).allSatisfy { $0 < $1 })
}

@Test func findsPatchAtOddOffsetAndScale() {
    let ref = noise(w: 400, h: 300, seed: 7)
    let big = ref.resized(width: 432, height: 324)                     // ×1,08
    let patch = ref.cropped(CGRect(x: 123, y: 77, width: 60, height: 60))!   // centro (153,107)
    let m = RefMatcher.locate(patch, in: big, scales: RefMatcher.narrowScales(around: 1.08))!
    #expect(abs(m.x - 153 * 1.08) <= 2 && abs(m.y - 107 * 1.08) <= 2)
}

// MARK: - Revisão final

/// Imagem de interface: fundo em degradê, retângulos cheios e traços de 1 px escuros (bordas duras, como texto).
private func uiImage(w: Int, h: Int) -> RGBImage {
    var px = [Float](repeating: 0, count: w * h * 3)
    for y in 0..<h {
        for x in 0..<w {
            let i = (y * w + x) * 3
            px[i] = 0.85 + 0.1 * Float(x) / Float(w); px[i + 1] = 0.9; px[i + 2] = 0.95 - 0.1 * Float(y) / Float(h)
        }
    }
    func fill(_ x0: Int, _ y0: Int, _ rw: Int, _ rh: Int, _ c: (Float, Float, Float)) {
        for y in max(0, y0)..<min(h, y0 + rh) {
            for x in max(0, x0)..<min(w, x0 + rw) {
                let i = (y * w + x) * 3
                px[i] = c.0; px[i + 1] = c.1; px[i + 2] = c.2
            }
        }
    }
    for k in 0..<12 {
        fill(20 + (k % 4) * 95, 20 + (k / 4) * 90, 70, 40, (0.2 + 0.05 * Float(k), 0.4, 0.7 - 0.04 * Float(k)))
        for line in 0..<3 { fill(22 + (k % 4) * 95, 66 + (k / 4) * 90 + line * 5, 40 + 7 * line, 1, (0.1, 0.1, 0.1)) }
    }
    return RGBImage(width: w, height: h, pixels: px)
}

@Test func wideScalesIncludeExactlyOne() {
    let s = RefMatcher.wideScales()
    #expect(s.contains(1.0))
    #expect(s.first == 0.40 && s.last == 2.50)
    #expect(zip(s, s.dropFirst()).allSatisfy { $1 / $0 >= 1.02 })    // ordenadas e sem quase-repetidas
}

@Test func narrowScalesIncludeTheCenterExactly() {
    for c in [1.0, 0.85, 1.3] {
        let s = RefMatcher.narrowScales(around: c)
        #expect(s.contains(c))
        #expect(zip(s, s.dropFirst()).allSatisfy { $1 / $0 >= 1.005 })
        #expect(abs(s.first! - c * 0.90) < 1e-9 && s.last! <= c * 1.10 + 1e-9)
    }
}

@Test func unchangedScreenComparesAsEqual() {
    // A referência é um recorte desta mesma tela: tem de ser achada na escala 1 e dar 100%.
    let screen = uiImage(w: 420, h: 300)
    let ref = screen.cropped(CGRect(x: 10, y: 10, width: 390, height: 270))!
    let scales = RefMatcher.wideScales().map { 1 / $0 }.sorted()
        .filter { Double(ref.width) * $0 <= Double(screen.width) && Double(ref.height) * $0 <= Double(screen.height) }
    let m = RefMatcher.locate(ref, in: screen, scales: scales)!
    #expect(m.scale == 1.0)
    let fw = Int((Double(ref.width) * m.scale).rounded()), fh = Int((Double(ref.height) * m.scale).rounded())
    let fx = Int((m.x - Double(fw) / 2).rounded()), fy = Int((m.y - Double(fh) / 2).rounded())
    let found = screen.cropped(CGRect(x: fx, y: fy, width: fw, height: fh))!
    #expect(RefDiff.compare(screen: found, ref: ref.resized(width: found.width, height: found.height)).equalPercent == 100)
}

@Test func narrowMissRetriesWithFallbackScales() {
    // Escala da sessão errada (2,0) para um pedaço na escala 1: a busca estreita erra e a larga acha.
    let ref = noise(w: 400, h: 300, seed: 11)
    let patch = ref.cropped(CGRect(x: 120, y: 80, width: 60, height: 60))!
    let narrow = RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: 2.0))
    #expect((narrow?.score ?? 0) < 0.5)
    let m = RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: 2.0),
                              fallback: RefMatcher.wideScales())!
    #expect(m.score >= 0.5 && abs(m.x - 150) <= 1 && abs(m.y - 110) <= 1)
    // Sem reserva, ou com a estreita boa, nada muda.
    #expect(RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: 2.0), fallback: nil) == narrow)
    let good = RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: 1.0))
    #expect(RefMatcher.locate(patch, in: ref, scales: RefMatcher.narrowScales(around: 1.0),
                              fallback: RefMatcher.wideScales()) == good)
}
