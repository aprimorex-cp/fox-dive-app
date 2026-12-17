import Foundation
import MaosCore

/// Os documentos da base de conhecimento, na pasta conhecimento/ (um arquivo .md por assunto).
enum KnowledgeStore {
    static func url(_ slug: String) -> URL { AppPaths.knowledge.appendingPathComponent(slug + ".md") }

    /// Lê todos os tópicos. Na primeira vez, cria a pasta com as lições do caderno antigo em gerais.md
    /// (o caderno antigo fica intacto).
    static func load(starter: [String]) -> [KnowledgeTopic] {
        let fm = FileManager.default
        if !fm.fileExists(atPath: AppPaths.knowledge.path) {
            try? fm.createDirectory(at: AppPaths.knowledge, withIntermediateDirectories: true)
            let old = (try? String(contentsOf: AppPaths.notebook, encoding: .utf8)).map { Notebook(text: $0).lessons } ?? starter
            let text = "# Gerais\nQuando usar: Vale para qualquer tarefa; vai sempre junto em todo pedido.\n\n## Como agir\n"
                + old.map { "- \($0)\n" }.joined()
            try? text.write(to: url(Knowledge.general), atomically: true, encoding: .utf8)
        }
        let files = (try? fm.contentsOfDirectory(at: AppPaths.knowledge, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" }.compactMap { f in
            let slug = f.deletingPathExtension().lastPathComponent
            guard Knowledge.isValidSlug(slug), let text = try? String(contentsOf: f, encoding: .utf8) else { return nil }
            return KnowledgeTopic(slug: slug, text: text)
        }
    }

    static func write(_ slug: String, _ text: String) throws {
        try text.write(to: url(slug), atomically: true, encoding: .utf8)
    }
}
