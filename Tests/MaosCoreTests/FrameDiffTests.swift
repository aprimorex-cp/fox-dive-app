import Testing
@testable import MaosCore

private func flat(_ v: UInt8, w: Int = 320, h: Int = 180) -> GrayFrame {
    GrayFrame(width: w, height: h, pixels: .init(repeating: v, count: w * h))
}

@Test func equalFramesHaveNoChange() {
    #expect(FrameDiff.changedCells(flat(100), flat(100)).isEmpty)
    #expect(FrameDiff.changedCells(flat(100), flat(104)).isEmpty)        // abaixo do limite
}

@Test func aChangedBlockMarksItsCells() {
    var b = flat(100)
    for y in 0..<10 { for x in 0..<10 { b.pixels[y * 320 + x] = 250 } }   // canto de cima, à esquerda: célula 0
    let cells = FrameDiff.changedCells(flat(100), b)
    #expect(cells == [0])
    #expect(FrameDiff.bounds(cells) == CellRect(col: 0, row: 0, cols: 1, rows: 1))
}

@Test func differentSizesCountAsEverythingChanged() {
    #expect(FrameDiff.changedCells(flat(1), flat(1, w: 160, h: 90)).count == 32 * 18)
}

@Test func boundsCoverAllChangedCells() {
    let r = FrameDiff.bounds([0, 32 * 17 + 31])
    #expect(r == CellRect(col: 0, row: 0, cols: 32, rows: 18))
    #expect(FrameDiff.bounds([]) == nil)
}

@Test func cellRectBecomesImagePixels() {
    let p = FrameDiff.pixels(CellRect(col: 16, row: 9, cols: 16, rows: 9), imageSize: (1280, 720))
    #expect(p.x == 640 && p.y == 360 && p.width == 640 && p.height == 360)
}

@Test func stillTrackerMeasuresQuietTime() {
    var s = StillTracker()
    #expect(s.stillFor(now: 5) == 0)
    s.note(changed: true, at: 1.0)
    s.note(changed: false, at: 1.1)
    s.note(changed: false, at: 1.5)
    #expect(abs(s.stillFor(now: 1.5) - 0.5) < 0.001)
}

@Test func stillTrackerCollectsChangesUntilMarked() {
    var s = StillTracker()
    s.add([1, 2]); s.add([2, 3])
    #expect(s.cellsSinceMark == [1, 2, 3])
    s.mark()
    #expect(s.cellsSinceMark.isEmpty)
}

// Mudança pequena e forte (letra digitada, caixinha, ícone girando) conta mesmo sem mexer na média da célula.
@Test func aSmallStrongChangeMarksItsCell() {
    var b = flat(100)
    for y in 50..<54 { for x in 50..<54 { b.pixels[y * 320 + x] = 200 } }   // 4×4 dentro da célula col 5, row 5
    #expect(FrameDiff.changedCells(flat(100), b) == [5 * 32 + 5])
}

@Test func uniformWeakNoiseMarksNothing() {
    #expect(FrameDiff.changedCells(flat(100), flat(105)).isEmpty)
}

@Test func threeStrongPixelsAreNotEnough() {
    var b = flat(100)
    for x in 50..<53 { b.pixels[50 * 320 + x] = 200 }
    #expect(FrameDiff.changedCells(flat(100), b).isEmpty)
}

// Abaixo da média da célula (10×10 pixels do quadro cinza), mas com pixels fortes suficientes: conta.
@Test func smallChangesBelowTheMeanStillCount() {
    var weakBlock = flat(100)
    for y in 50..<54 { for x in 50..<54 { weakBlock.pixels[y * 320 + x] = 140 } }   // 4×4 de +40: média 6,4
    #expect(FrameDiff.changedCells(flat(100), weakBlock) == [5 * 32 + 5])
    var tiny = flat(100)
    for y in 50..<52 { for x in 50..<52 { tiny.pixels[y * 320 + x] = 200 } }          // 2×2 de +100: média 4
    #expect(FrameDiff.changedCells(flat(100), tiny) == [5 * 32 + 5])
}
