import Testing
@testable import MaosCore

/// Ruído colorido determinístico (gerador LCG próprio): grade de valores aleatórios a cada 3 px, interpolada,
/// um canal independente do outro. Parece textura de verdade: igual nunca se repete, mas aguenta mudança de escala.
func noise(w: Int, h: Int, seed: UInt64) -> RGBImage {
    var state = seed &* 0x9E3779B97F4A7C15 &+ 1
    func next() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float((state >> 40) & 0xFFFF) / 65535
    }
    let cell = 3
    let gw = w / cell + 2, gh = h / cell + 2
    var grid = [Float](repeating: 0, count: gw * gh * 3)
    for i in 0..<grid.count { grid[i] = next() }
    var pixels = [Float](repeating: 0, count: w * h * 3)
    for y in 0..<h {
        let gy = y / cell, fy = Float(y % cell) / Float(cell)
        for x in 0..<w {
            let gx = x / cell, fx = Float(x % cell) / Float(cell)
            for c in 0..<3 {
                let a = grid[(gy * gw + gx) * 3 + c], b = grid[(gy * gw + gx + 1) * 3 + c]
                let d = grid[((gy + 1) * gw + gx) * 3 + c], e = grid[((gy + 1) * gw + gx + 1) * 3 + c]
                let top = a + (b - a) * fx, bottom = d + (e - d) * fx
                pixels[(y * w + x) * 3 + c] = top + (bottom - top) * fy
            }
        }
    }
    return RGBImage(width: w, height: h, pixels: pixels)
}
