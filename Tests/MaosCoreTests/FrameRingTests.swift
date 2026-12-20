import Testing
@testable import MaosCore

@Test func ringKeepsOnlyTheLastSeconds() {
    var r = FrameRing<Int>(maxSeconds: 1, maxBytes: 1000)
    for i in 0..<30 { r.append(i, at: Double(i) * 0.1, bytes: 1) }   // 0,0 s … 2,9 s
    #expect(r.latest?.frame == 29)
    #expect(r.timestamps.first! >= 1.9 - 0.0001)
    #expect(r.count == 11)
    #expect(r.bytes == 11)
}

@Test func ringShrinksUnderByteCeiling() {
    var r = FrameRing<Int>(maxSeconds: 10, maxBytes: 250)
    for i in 0..<10 { r.append(i, at: Double(i), bytes: 100) }
    #expect(r.count == 2)
    #expect(r.bytes == 200)
    #expect(r.maxSeconds <= 2)
    #expect(r.latest?.frame == 9)
}

@Test func ringNeverDropsTheNewestFrame() {
    var r = FrameRing<Int>(maxSeconds: 10, maxBytes: 50)
    r.append(7, at: 0, bytes: 100)
    #expect(r.count == 1)
    #expect(r.latest?.frame == 7)
}

@Test func ringClearForgetsEverything() {
    var r = FrameRing<Int>(maxSeconds: 10, maxBytes: 1000)
    r.append(1, at: 0, bytes: 10)
    r.clear()
    #expect(r.count == 0 && r.bytes == 0 && r.latest == nil)
}
