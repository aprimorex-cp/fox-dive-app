import Testing
@testable import MaosCore

@Test func parsesCombos() throws {
    #expect(try KeyCombo.parse("cmd+space") == KeyCombo(keyCode: 49, flags: 0x100000))
    #expect(try KeyCombo.parse("cmd+shift+4") == KeyCombo(keyCode: 21, flags: 0x120000))
    #expect(try KeyCombo.parse("enter") == KeyCombo(keyCode: 36, flags: 0))
    #expect(try KeyCombo.parse("Esc").keyCode == 53)
    #expect(try KeyCombo.parse("ctrl+alt+t") == KeyCombo(keyCode: 17, flags: 0xC0000))
    #expect(try KeyCombo.parse("command + option + escape") == KeyCombo(keyCode: 53, flags: 0x180000))
    #expect(throws: KeyComboError.self) { try KeyCombo.parse("cmd+banana") }
    do { _ = try KeyCombo.parse("cmd+banana") } catch { #expect("\(error)".contains("banana")) }
}
