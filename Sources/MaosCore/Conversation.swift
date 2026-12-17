import Foundation

public enum VoiceAction: Equatable, Sendable {
    case request(String)
    /// Um pedido novo no meio de uma tarefa: interrompe e faz este.
    case interrupt(String)
    case stop
    case endConversation
    case ignore
}

private let stopWords: Set<String> = ["para", "pára", "pare", "parar", "chega", "espera", "espere", "cancela", "cancele",
                                       "cancelar", "stop"]
/// Palavras de chamada que podem vir antes da ordem ("Fox, para", "ei, para", "pode parar").
private let callWords: Set<String> = ["fox", "ei", "ô", "ó", "hey", "pode", "por", "favor"]
private let fillerWords: Set<String> = ["tudo", "aí", "ai", "agora", "já", "isso", "com", "disso", "favor", "por", "fox"]
private let farewells = ["tchau", "até mais", "ate mais", "pode parar de ouvir", "parar de ouvir", "para de ouvir",
                         "desliga o microfone", "desligar o microfone", "é só isso", "e só isso", "só isso"]

/// No modo conversa, decide o que fazer com cada frase ouvida.
public func voiceDecision(_ text: String, busy: Bool) -> VoiceAction {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let t = clean.lowercased()
    let bare = t.trimmingCharacters(in: .punctuationCharacters)
    if bare.isEmpty { return .ignore }
    if farewells.contains(where: { bare.hasPrefix($0) }) { return .endConversation }
    let words = t.split { !$0.isLetter }.map(String.init)
    let spoken = Array(words.drop { callWords.contains($0) })
    // A ordem começa com uma palavra de parada: "para", "para de jogar", "Fox, para", "pare com isso".
    let startsWithStop = spoken.first.map(stopWords.contains) ?? false
    // Só palavras de parada e enchimento: "para para", "para tudo", "espera aí".
    let onlyStop = !spoken.isEmpty && spoken.allSatisfy { stopWords.contains($0) || fillerWords.contains($0) }
    if busy {
        if startsWithStop { return .stop }
        // Uma palavra solta (barulho, "ok", "hum") não derruba a tarefa.
        return words.count >= 2 ? .interrupt(clean) : .ignore
    }
    if onlyStop { return .ignore }
    return .request(clean)
}

/// Começos de pergunta em português falado.
private let questionStarts = ["o que", "o quê", "como", "qual", "quais", "quando", "onde", "aonde", "por que",
                              "por quê", "pra que", "para que", "quem", "quanto", "quanta", "quantos", "quantas", "será que",
                              "tem como", "dá pra", "dá para", "da pra", "você pode", "você consegue", "vc pode", "consegue",
                              "cadê", "e se", "é possível", "posso", "pode me"]

/// Põe "?" no fim de uma frase falada que começa como pergunta e terminou sem pontuação (ou com ponto final).
/// Reforça a pontuação automática da Apple, que às vezes não percebe a entonação.
public func punctuateQuestion(_ text: String) -> String {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard let last = t.last, !["?", "!", "…"].contains(last) else { return text }
    var words = t.lowercased().split { !$0.isLetter }.map(String.init)
    // "Fox, qual é…": o nome dele no começo não conta.
    if words.first == "fox" { words.removeFirst() }
    let start = words.prefix(2).joined(separator: " ")
    let isQuestion = questionStarts.contains { q in
        start == q || start.hasPrefix(q + " ") || words.first == q
    }
    guard isQuestion else { return text }
    let body = last == "." ? String(t.dropLast()) : t
    return body + "?"
}


// MARK: - Resposta a uma confirmação

public enum ConfirmAnswer: Equatable, Sendable {
    case yes(note: String?)
    case no(note: String?)
    /// Nem sim nem não: uma instrução nova. Nunca conta como aprovação.
    case other(String)
    case ignore
}

private let yesWords: Set<String> = ["sim", "pode", "ok", "okay", "claro", "isso", "manda", "beleza", "confirmo", "confirma",
                                     "positivo", "fechou", "bora", "certo", "envia", "vai"]
private let noWords: Set<String> = ["não", "nao", "nem", "negativo", "cancela", "nunca"]
/// Palavras que só reforçam o sim ou o não ("pode enviar", "não, não").
private let echoWords: Set<String> = ["sim", "pode", "enviar", "mandar", "manda", "envia", "fazer", "faz", "vai", "ok", "não",
                                      "nao", "claro", "isso", "certo", "obrigado", "valeu"]

/// Entende a resposta falada a uma pergunta de sim ou não, inclusive com ressalva ou com outro pedido.
public func confirmAnswer(_ text: String) -> ConfirmAnswer {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let words = clean.lowercased().split { !$0.isLetter }.map(String.init)
    guard let first = words.first else { return .ignore }
    let isYes = yesWords.contains(first) || clean.lowercased().hasPrefix("com certeza") || clean.lowercased().hasPrefix("tá bom")
    let isNo = noWords.contains(first)
    guard isYes || isNo else { return words.count >= 2 ? .other(clean) : .ignore }
    // O resto depois da primeira palavra, sem pontuação no começo.
    var rest = Substring(clean)
    if let r = clean.range(of: first, options: [.caseInsensitive]) { rest = clean[r.upperBound...] }
    let note = rest.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
    let noteWords = note.lowercased().split { !$0.isLetter }.map(String.init)
    let meaningful = noteWords.contains { !echoWords.contains($0) }
    let n: String? = meaningful ? note : nil
    return isYes ? .yes(note: n) : .no(note: n)
}

/// O texto que o Fox recebe como resposta da ferramenta confirm.
public func confirmReplyText(_ a: ConfirmAnswer) -> String {
    switch a {
    case .yes(nil): return "Sim."
    case .yes(let note?): return "Sim, com esta ressalva do usuário: \"\(note)\". Faça a ação levando isso em conta."
    case .no(nil): return "Não. Não faça isso."
    case .no(let note?): return "Não. Não faça isso. O usuário disse: \"\(note)\". Siga o que ele disse."
    case .other(let t):
        return "O usuário não disse sim nem não. Ele disse: \"\(t)\". Não faça a ação que você perguntou; siga o que ele disse."
    case .ignore: return "Não. Não faça isso."
    }
}


/// Quanto silêncio encerra a frase falada.
/// - recognizerFinal: o ditado já fechou um trecho; só espera um instante caso a fala continue.
public func phraseEndDelay(words: Int, recognizerFinal: Bool) -> Double {
    if recognizerFinal { return 0.7 }
    return words > 12 ? 2.2 : 1.8
}
