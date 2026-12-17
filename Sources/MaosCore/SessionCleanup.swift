import Foundation

/// Uma sessão do Fox guardada pelo Claude Code (o .jsonl e a pasta de mesmo nome).
public struct SessionFile: Equatable, Sendable {
    public let id: String
    public let bytes: Int
    public let modified: Date
    public init(id: String, bytes: Int, modified: Date) {
        self.id = id
        self.bytes = bytes
        self.modified = modified
    }
}

/// Quais sessões apagar, das mais velhas para as mais novas, nunca a atual.
/// - limitMB: nil = apagar todas as outras; 0 = sem limite (nada); n = até o total caber em n MB.
public func sessionsToDelete(_ files: [SessionFile], keep: String?, limitMB: Int?) -> [String] {
    let others = files.filter { $0.id != keep }.sorted { $0.modified < $1.modified }
    guard let limitMB else { return others.map(\.id) }
    guard limitMB > 0 else { return [] }
    var total = files.reduce(0) { $0 + $1.bytes }
    var out: [String] = []
    for f in others where total > limitMB * 1_000_000 {
        out.append(f.id)
        total -= f.bytes
    }
    return out
}
