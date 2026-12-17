import Foundation

/// Vocabulário da voz: palavras que o ditado erra e como devem ficar.
/// Uma regra por linha: "Claudio, Cloud => Claude". "=> Fox Dive" só ensina a palavra ao ditado.
public struct Vocabulary: Sendable {
    /// (errado, certo), da frase errada mais longa para a mais curta.
    private let rules: [(wrong: String, right: String)]
    /// As palavras certas, para o ditado já preferir reconhecê-las.
    public let terms: [String]

    public init(text: String) {
        var rules: [(String, String)] = []
        var terms: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.hasPrefix("#"), let arrow = t.range(of: "=>") else { continue }
            let right = t[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !right.isEmpty else { continue }
            if !terms.contains(right) { terms.append(right) }
            for w in t[..<arrow.lowerBound].split(separator: ",") {
                let wrong = w.trimmingCharacters(in: .whitespaces)
                if !wrong.isEmpty { rules.append((wrong, right)) }
            }
        }
        self.rules = rules.sorted { $0.0.count > $1.0.count }
        self.terms = terms
    }

    /// Troca as palavras erradas pelas certas, só palavras inteiras, sem ligar para maiúsculas.
    public func correct(_ s: String) -> String {
        var out = s
        for r in rules {
            let words = r.wrong.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
            let pattern = "(?<![\\p{L}\\p{N}])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: r.right))
        }
        return out
    }

    /// O vocabulário com que o app começa: as palavras que o usuário contou que o ditado erra.
    public static let starter = """
    # Vocabulário da voz do Fox
    # Uma regra por linha: palavras que o ditado erra, separadas por vírgula, => como devem ficar.
    # "=> Palavra" sozinho só ensina a palavra ao ditado, sem trocar nada.
    # Vale a partir da próxima frase falada.

    Claudio, Cláudio, Cloud => Claude
    diploide, diplói, deploi => deploy
        => Fox Dive
    => Fox
    """
}

public struct VocabularyError: Error, CustomStringConvertible, Sendable {
    public let description: String
}

extension Vocabulary {
    /// Palavras de comando da voz: uma regra que mexesse nelas mudaria o sentido do que o usuário manda
    /// ("não => sim" viraria aprovação). Nenhuma regra pode tocar nelas, de nenhum lado.
    static let protectedWords: Set<String> = [
        "sim", "não", "nao", "pode", "ok", "okay", "claro", "isso", "manda", "beleza", "confirmo", "confirma", "positivo",
        "fechou", "bora", "certo", "envia", "vai", "nem", "negativo", "cancela", "cancele", "cancelar", "nunca",
        "para", "pára", "pare", "parar", "chega", "espera", "espere", "stop", "tchau", "fox",
    ]
    static let maxRuleWords = 4
    static let maxRuleLength = 40

    /// Acrescenta uma regra ao texto do vocabulário. Recusa regras longas, malformadas ou que mexam em palavras de comando.
    /// - wrong: formas erradas separadas por vírgula (pode ser vazio: só ensina a palavra certa ao ditado).
    public static func adding(wrong: String, right: String, to text: String) throws -> String {
        func check(_ s: String) throws -> String {
            let t = s.trimmingCharacters(in: .whitespaces)
            guard !t.contains("=>"), !t.contains(where: \.isNewline), !t.hasPrefix("#") else {
                throw VocabularyError(description: "Regra inválida: \"\(t)\".")
            }
            guard t.count <= maxRuleLength, t.split(separator: " ").count <= maxRuleWords else {
                throw VocabularyError(description: "Regra longa demais: no máximo \(maxRuleWords) palavras de cada lado.")
            }
            let words = t.lowercased().split { !$0.isLetter }.map(String.init)
            if let w = words.first(where: protectedWords.contains) {
                throw VocabularyError(description: "Não posso mexer em \"\(w)\": é uma palavra de comando da voz.")
            }
            return t
        }
        let r = try check(right)
        guard !r.isEmpty else { throw VocabularyError(description: "Falta a palavra certa.") }
        let wrongs = try wrong.split(separator: ",").map { try check(String($0)) }.filter { !$0.isEmpty }
        let line = (wrongs.isEmpty ? "" : wrongs.joined(separator: ", ") + " ") + "=> " + r
        let base = text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
        return base + line + "\n"
    }
}
