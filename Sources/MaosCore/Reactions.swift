import Foundation

/// O que o bichinho sente, mostrado como emojis que saem dele.
public enum Reaction: String, CaseIterable, Sendable {
    case love, laugh, greet, thinking, typing, done, oops, sleep, listening, question, stop, learned
}

public func emojis(for r: Reaction) -> [String] {
    switch r {
    case .love: return ["❤️", "💖", "🥰"]
    case .laugh: return ["😂", "🤣", "😆"]
    case .greet: return ["👋", "😊"]
    case .thinking: return ["💭", "🤔"]
    case .typing: return ["⌨️", "💻", "✨", "🤓"]
    case .done: return ["👍", "✅", "🎉"]
    case .oops: return ["😵‍💫", "💦"]
    case .sleep: return ["💤"]
    case .listening: return ["👂", "🎵"]
    case .question: return ["❓", "🤔"]
    case .stop: return ["✋"]
    case .learned: return ["📝", "💡"]
    }
}

private let praiseWords: Set<String> = [
    "obrigado", "obrigada", "obrigadão", "valeu", "vlw", "amei", "adorei", "perfeito", "perfeita", "parabéns",
    "incrível", "sensacional", "insano", "insana", "fodido", "fodidamente", "brabo", "braba", "maravilha",
]
private let praisePhrases = ["mandou bem", "muito bom", "muito boa", "show de bola", "ficou top", "muito top", "ficou ótimo"]
private let praiseAlone: Set<String> = ["show", "top", "boa", "ótimo", "lindo", "massa"]
private let greetWords: Set<String> = ["oi", "olá", "ola", "eae", "opa"]
private let greetPhrases = ["bom dia", "boa tarde", "boa noite", "e aí", "e ai"]

private func isLaugh(_ w: String) -> Bool {
    if w.count >= 3, w.allSatisfy({ $0 == "k" }) { return true }
    for unit in ["ha", "he", "rs"] {
        var rest = Substring(w)
        var n = 0
        while rest.hasPrefix(unit) { rest = rest.dropFirst(unit.count); n += 1 }
        if n >= 2, rest.isEmpty || rest == unit.prefix(1) { return true }
    }
    return false
}

/// Reação ao que o usuário disse ou digitou, ou nil para um pedido comum.
public func reaction(forUserText text: String) -> Reaction? {
    let t = text.lowercased()
    if t.contains("😂") || t.contains("🤣") { return .laugh }
    let words = t.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    if words.contains(where: isLaugh) { return .laugh }
    if words.contains(where: praiseWords.contains) || praisePhrases.contains(where: t.contains)
        || (words.count == 1 && praiseAlone.contains(words[0])) {
        return .love
    }
    if let first = words.first, greetWords.contains(first) { return .greet }
    if greetPhrases.contains(where: t.hasPrefix) { return .greet }
    return nil
}
