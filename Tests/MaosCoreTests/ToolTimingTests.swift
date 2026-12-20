import Foundation
import Testing
@testable import MaosCore

@Test func timingLineHasToolDurationAndError() {
    let at = Date(timeIntervalSince1970: 0)
    let l = ToolTiming.line(tool: "click", at: at, seconds: 0.1234, isError: false)
    #expect(l.hasSuffix("\tclick\t0.123\tok\n"))
    #expect(ToolTiming.line(tool: "zoom", at: at, seconds: 2, isError: true).hasSuffix("\tzoom\t2.000\terro\n"))
}

@Test func summaryCountsLooksAndTime() {
    let at = Date(timeIntervalSince1970: 0)
    let log = ["screenshot", "click", "zoom", "changes", "drag_many"].map {
        ToolTiming.line(tool: $0, at: at, seconds: 0.5, isError: false)
    }.joined()
    let s = ToolTiming.summary(log)
    #expect(s.calls == 5)
    #expect(s.looks == 3)
    #expect(abs(s.seconds - 2.5) < 0.001)
    #expect(s.byTool["click"] == 1)
}

@Test func summaryIgnoresBrokenLines() {
    #expect(ToolTiming.summary("lixo\n\n").calls == 0)
}

@Test func logCapKeepsNewestHalf() {
    let line = Data("0123456789\n".utf8)          // 11 bytes
    var d = Data(); for _ in 0..<10 { d.append(line) }  // 110 bytes
    #expect(LogCap.trimmed(d, max: 200) == d)
    let t = LogCap.trimmed(d, max: 100)
    #expect(t.count <= 55)
    #expect(t.count % 11 == 0)                    // começa no início de uma linha
    #expect(d.suffix(t.count) == t)
}
