import Foundation
import MaosCore

/// As sessões do Fox que o Claude Code guarda (conversa, prints e resultados de ferramentas).
@MainActor
enum SessionStore {
    /// A sessão em uso pelo Fox agora: nunca é apagada.
    static var current: String?

    /// ~/.claude/projects/<pasta do cérebro com / trocado por ->
    static var folders: [URL] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return items.filter { $0.lastPathComponent.hasSuffix("FoxDive-cerebro") }
    }

    static func sessions() -> [(file: SessionFile, folder: URL)] {
        let fm = FileManager.default
        return folders.flatMap { folder -> [(file: SessionFile, folder: URL)] in
            let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            return items.filter { $0.pathExtension == "jsonl" }.map { url in
                let id = url.deletingPathExtension().lastPathComponent
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let bytes = size(of: url) + size(of: folder.appendingPathComponent(id))
                return (SessionFile(id: id, bytes: bytes, modified: date), folder)
            }
        }
    }

    static func totalMB() -> Int { sessions().reduce(0) { $0 + $1.file.bytes } / 1_000_000 }

    /// Apaga sessões antigas. limitMB nil = todas menos a atual. Devolve quantas apagou.
    @discardableResult
    static func clean(keep: String?, limitMB: Int?) -> Int {
        let all = sessions()
        let ids = Set(sessionsToDelete(all.map(\.file), keep: keep, limitMB: limitMB))
        for s in all where ids.contains(s.file.id) {
            try? FileManager.default.removeItem(at: s.folder.appendingPathComponent(s.file.id + ".jsonl"))
            try? FileManager.default.removeItem(at: s.folder.appendingPathComponent(s.file.id))
        }
        return ids.count
    }

    private static func size(of url: URL) -> Int {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        var total = 0
        let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey])
        while let f = e?.nextObject() as? URL { total += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return total
    }
}
