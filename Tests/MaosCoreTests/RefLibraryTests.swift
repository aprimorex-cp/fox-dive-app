import Testing
import Foundation
@testable import MaosCore

private func tmp() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private func entry(_ name: String) -> RefEntry {
    RefEntry(name: name, date: Date(), origin: "fox", reason: "teste", width: 10, height: 10, app: nil, bytes: 0, grid: nil)
}

@Test func savesListsAndDeletes() throws {
    let lib = RefLibrary(dir: tmp())
    #expect(try lib.save(entry("quebra-1"), jpeg: Data(count: 1000)) == nil)
    #expect(try lib.list().map(\.name) == ["quebra-1"])
    try lib.delete("quebra-1"); #expect(try lib.list().isEmpty)
}

@Test func rejectsBadAndRepeatedNames() throws {
    let lib = RefLibrary(dir: tmp())
    #expect(!RefLibrary.validName("Quebra 1") && !RefLibrary.validName(String(repeating: "a", count: 41)))
    _ = try lib.save(entry("a"), jpeg: Data(count: 10))
    #expect(throws: (any Error).self) { try lib.save(entry("a"), jpeg: Data(count: 10)) }
}

@Test func capRefusesAndWarns() throws {
    let lib = RefLibrary(dir: tmp())
    #expect(try lib.save(entry("grande"), jpeg: Data(count: Int(Double(RefLibrary.capBytes) * 0.85))) != nil)
    #expect(throws: (any Error).self) { try lib.save(entry("outra"), jpeg: Data(count: RefLibrary.capBytes / 5)) }
}

@Test func corruptIndexRefusesSaveAndKeepsFile() throws {
    let d = tmp(); try Data("{lixo".utf8).write(to: d.appendingPathComponent("referencias.json"))
    #expect(throws: (any Error).self) { try RefLibrary(dir: d).save(entry("x"), jpeg: Data(count: 10)) }
    #expect(try String(contentsOf: d.appendingPathComponent("referencias.json"), encoding: .utf8) == "{lixo")
    #expect(!FileManager.default.fileExists(atPath: d.appendingPathComponent("x.jpg").path))
}

@Test func missingImageIsListedAsLost() throws {
    let d = tmp(); let lib = RefLibrary(dir: d)
    _ = try lib.save(entry("some"), jpeg: Data(count: 10))
    try FileManager.default.removeItem(at: d.appendingPathComponent("some.jpg"))
    #expect(try lib.list().first?.lost == true)
}

@Test func areasOutsideTheImageAreClipped() throws {
    #expect(RefAreas.clip(CGRect(x: 1250, y: 0, width: 100, height: 50), toWidth: 1280, height: 800) == CGRect(x: 1250, y: 0, width: 30, height: 50))
    #expect(RefAreas.clip(CGRect(x: 2000, y: 0, width: 10, height: 10), toWidth: 1280, height: 800) == nil)
    #expect(throws: (any Error).self) { try RefAreas.parse(Array(repeating: ["x": 0, "y": 0, "width": 10, "height": 10], count: 31)) }
}

@Test func imageReturnsSavedBytesAndDeleteUnknownThrows() throws {
    let lib = RefLibrary(dir: tmp())
    _ = try lib.save(entry("img"), jpeg: Data([1, 2, 3]))
    #expect(try lib.image("img") == Data([1, 2, 3]))
    #expect(try lib.list().first?.bytes == 3 && lib.totalBytes() == 3)
    #expect(throws: (any Error).self) { try lib.delete("nao-existe") }
}

@Test func parseReadsAreas() throws {
    let r = try RefAreas.parse([["x": 1, "y": 2, "width": 3.5, "height": 4]])
    #expect(r == [CGRect(x: 1, y: 2, width: 3.5, height: 4)])
    #expect(throws: (any Error).self) { try RefAreas.parse(nil) }
    #expect(throws: (any Error).self) { try RefAreas.parse([["x": 1]]) }
}

@Test func corruptIndexListSaysWhatToCheck() throws {
    let d = tmp(); try Data("{lixo".utf8).write(to: d.appendingPathComponent("referencias.json"))
    #expect(throws: RefError("O índice das referências está ilegível: confira o arquivo referencias.json.")) {
        try RefLibrary(dir: d).list()
    }
}
