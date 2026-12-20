import Testing
import Foundation
@testable import MaosCore

@Test func equalImagesAreAllEqual() {
    let a = noise(w: 320, h: 180, seed: 7)
    let r = RefDiff.compare(screen: a, ref: a)
    #expect(r.equalPercent == 100 && r.rects.isEmpty)
}

@Test func oneChangedBlockGivesOneRect() {
    let a = noise(w: 320, h: 180, seed: 7); var b = a
    for y in 0..<20 { for x in 0..<20 { for c in 0..<3 { b.pixels[(y * 320 + x) * 3 + c] = 1 } } }
    let r = RefDiff.compare(screen: b, ref: a)
    #expect(r.rects.count == 1 && r.rects[0].contains(CGPoint(x: 5, y: 5)) && r.equalPercent < 100)
}

@Test func separateBlocksGiveSeparateRectsBiggestFirst() {
    let a = noise(w: 320, h: 180, seed: 7); var b = a
    func paint(_ x0: Int, _ y0: Int, _ s: Int) {
        for y in y0..<(y0 + s) { for x in x0..<(x0 + s) { for c in 0..<3 { b.pixels[(y * 320 + x) * 3 + c] = 1 } } }
    }
    paint(0, 0, 10); paint(200, 100, 40)
    let r = RefDiff.compare(screen: b, ref: a)
    #expect(r.rects.count == 2 && r.rects[0].contains(CGPoint(x: 210, y: 110)))
}

@Test func differentSizesCoverWholeScreen() {
    let r = RefDiff.compare(screen: noise(w: 320, h: 180, seed: 1), ref: noise(w: 160, h: 90, seed: 1))
    #expect(r.equalPercent == 0 && r.rects == [CGRect(x: 0, y: 0, width: 320, height: 180)])
}
