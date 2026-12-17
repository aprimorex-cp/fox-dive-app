import Foundation
import Testing
@testable import MaosCore

// Pedido do usuário: "um comando nas configurações para limpar as sessões antigas ... ou que sejam limpas depois de tantos megas".
private func s(_ id: String, mb: Int, daysAgo: Double) -> SessionFile {
    SessionFile(id: id, bytes: mb * 1_000_000, modified: Date(timeIntervalSinceNow: -daysAgo * 86_400))
}

@Test func deletesOldestUntilUnderTheLimit() {
    let files = [s("novo", mb: 50, daysAgo: 0), s("medio", mb: 100, daysAgo: 1), s("velho", mb: 100, daysAgo: 2)]
    #expect(sessionsToDelete(files, keep: nil, limitMB: 200) == ["velho"])
    #expect(sessionsToDelete(files, keep: nil, limitMB: 100) == ["velho", "medio"])
}

@Test func neverDeletesTheCurrentSession() {
    let files = [s("atual", mb: 500, daysAgo: 3), s("outra", mb: 10, daysAgo: 1)]
    #expect(sessionsToDelete(files, keep: "atual", limitMB: 100) == ["outra"])
}

@Test func noLimitDeletesNothingAndCleanAllKeepsCurrent() {
    let files = [s("a", mb: 900, daysAgo: 1), s("b", mb: 900, daysAgo: 2)]
    #expect(sessionsToDelete(files, keep: nil, limitMB: 0).isEmpty)
    #expect(sessionsToDelete(files, keep: "a", limitMB: nil) == ["b"])
}

@Test func sessionLimitIsSavedAndDefaultsTo300MB() throws {
    #expect(Permissions().sessionLimitMB == 300)
    var p = Permissions()
    p.sessionLimitMB = 0
    let back = try JSONDecoder().decode(Permissions.self, from: JSONEncoder().encode(p))
    #expect(back.sessionLimitMB == 0)
    #expect(try JSONDecoder().decode(Permissions.self, from: Data("{}".utf8)).sessionLimitMB == 300)
}
