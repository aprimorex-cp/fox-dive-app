import Foundation

/// Detecta fala e silêncio pelo som do microfone (não pelo ditado, que atrasa até 2 s).
/// - speech: começou a falar depois de um silêncio.
/// - pause: silêncio curto (`segmentGap`) depois de falar: hora de fechar um trecho do ditado.
/// - end: silêncio de `endSilence` depois de falar: a frase acabou.
public struct SilenceDetector: Sendable {
    public enum Event: Equatable, Sendable { case speech, pause, end }

    public var segmentGap = 0.6
    public var endSilence = 1.8
    /// Nível do barulho de fundo; acompanha o ambiente.
    public private(set) var floor: Float = 0.003
    public private(set) var speaking = false
    private var heardSpeech = false
    private var paused = false
    private var lastVoice = 0.0
    /// Primeiro meio segundo com o microfone ligado: só mede o barulho de fundo.
    private var calibrationEnd: Double?
    private var calibrated = false

    public init() {}

    var threshold: Float { max(floor * 2.5, 0.008) }

    public mutating func feed(level: Float, at t: Double) -> Event? {
        if calibrationEnd == nil { calibrationEnd = t + 0.5; floor = level }
        if let c = calibrationEnd, !calibrated {
            if t < c {
                floor += (level - floor) * 0.3
                return nil
            }
            calibrated = true
            // Já estava falando ao ligar: o "fundo" medido era a voz. Volta a um fundo baixo e conta como fala.
            if floor > 0.02 {
                floor = 0.005
                speaking = true
                heardSpeech = true
                lastVoice = t
                return .speech
            }
        }
        let loud = level > threshold
        // O fundo desce rápido nas brechas entre palavras e sobe devagar (barulho constante vira fundo em segundos).
        floor += (level - floor) * (loud ? 0.01 : (level < floor ? 0.2 : 0.05))
        if loud {
            lastVoice = t
            paused = false
            if !speaking {
                speaking = true
                heardSpeech = true
                return .speech
            }
            return nil
        }
        speaking = false
        guard heardSpeech else { return nil }
        let quiet = t - lastVoice
        if quiet >= endSilence {
            heardSpeech = false
            paused = false
            return .end
        }
        if quiet >= segmentGap, !paused {
            paused = true
            return .pause
        }
        return nil
    }

    /// Houve fala desde o último fim de frase.
    public var hasSpeech: Bool { heardSpeech }
}

/// Monta o texto da frase a partir dos trechos do ditado, sem perder nada.
/// O ditado da Apple recomeça o texto depois de uma pausa ("Vou lá" vira só "E"): o que já tinha vem junto.
public struct PhraseTranscript: Sendable {
    private var segments: [[String]] = []

    public init() {}

    public mutating func newSegment() -> Int {
        segments.append([""])
        return segments.count - 1
    }

    public mutating func update(_ seg: Int, _ new: String) {
        guard segments.indices.contains(seg) else { return }
        let text = new.trimmingCharacters(in: .whitespaces)
        let old = segments[seg].last ?? ""
        // Repetição de um pedaço já guardado deste trecho (o texto final da Apple faz isso): ignora.
        let earlier = segments[seg].dropLast().map(words)
        if !text.isEmpty, earlier.contains(where: { $0 == words(text) }) { return }
        if isReset(from: old, to: text) {
            segments[seg].append(text)
        } else {
            segments[seg][segments[seg].count - 1] = text
        }
    }

    public var text: String {
        segments.flatMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Recomeço: o texto novo é mais curto e não começa como o anterior.
    private func isReset(from old: String, to new: String) -> Bool {
        let o = words(old), n = words(new)
        guard !o.isEmpty, !n.isEmpty, n.count < o.count else { return false }
        return o.first != n.first
    }

    private func words(_ s: String) -> [String] {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

/// Palavras que quase nunca terminam um pedido: artigo, preposição, conjunção ("E veja se…", "manda pra…").
private let danglingWords: Set<String> = [
    "e", "ou", "mas", "se", "que", "porque", "quando", "como", "então", "pra", "para", "pro", "de", "do", "da", "dos", "das",
    "no", "na", "nos", "nas", "em", "o", "a", "os", "as", "um", "uma", "com", "sem", "por", "pelo", "pela", "ao", "à",
    "meu", "minha", "seu", "sua", "esse", "essa", "este", "esta", "aquele", "aquela", "também", "depois", "até",
]

/// A frase parece interrompida no meio: vale esperar um pouco mais antes de entregar.
public func looksUnfinished(_ text: String) -> Bool {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard let last = t.last, !".?!".contains(last) else { return false }
    let words = t.lowercased().split { !$0.isLetter }.map(String.init)
    guard let w = words.last else { return false }
    // Uma palavra só ("E", "Mas") também está pendurada; "para" sozinho é o comando de parar e nunca espera.
    if words.count == 1 { return loneDanglingWords.contains(w) }
    return danglingWords.contains(w)
}

private let loneDanglingWords: Set<String> = ["e", "ou", "mas", "então", "porque", "que", "se", "depois", "também", "aí"]

/// Junta pedaços de fala: uma frase que acabou pendurada ("E", "Volta lá pro Claude e") não vira pedido
/// sozinha; ela espera e vai junto com a próxima frase. Frase completa passa direto, sem espera nenhuma.
public struct PhraseJoiner: Sendable {
    /// Depois disso, o pedaço pendurado é esquecido.
    public static let maxWait = 20.0
    private var held: (text: String, at: Double)?

    public init() {}

    /// Texto a usar agora, ou nil se o pedaço ficou guardado esperando o resto.
    public mutating func take(_ text: String, at t: Double) -> String? {
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.isEmpty { return text }
        // Parar vale na hora e descarta o pedaço.
        if voiceDecision(spoken, busy: true) == .stop { held = nil; return text }
        var joined = spoken
        if let h = held, t - h.at <= Self.maxWait { joined = h.text + " " + spoken }
        held = nil
        if looksUnfinished(joined) { held = (joined, t); return nil }
        return joined
    }
}

/// Texto da frase no motor novo da Apple: os trechos que ele já fechou ficam como estão;
/// o trecho em andamento é substituído a cada palavra nova.
public struct StreamingTranscript: Sendable {
    private var finished: [String] = []
    private var live = ""

    public init() {}

    public mutating func apply(_ piece: String, isFinal: Bool) {
        let clean = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        if isFinal {
            if !clean.isEmpty { finished.append(clean) }
            live = ""
        } else {
            live = clean
        }
    }

    public var text: String {
        var out = ""
        for piece in finished + [live] where !piece.isEmpty {
            let glued = piece.first.map { ".,;:?!".contains($0) } ?? false
            out += (out.isEmpty || glued ? "" : " ") + piece
        }
        return out
    }
}

/// Quanto o motor de ditado levou para terminar de escrever depois do fim da fala.
/// Fica num arquivo pequeno (ditado-tempos.log), só com tempos e número de palavras, sem o texto.
public enum PhraseTiming {
    /// Espera máxima pelas últimas palavras. Com o motor em dia ele termina em menos de 0,1 s.
    public static let finalizeLimit = 3.0
    public static let maxLines = 200

    public static func line(seconds: Double, words: Int, timedOut: Bool) -> String {
        let s = String(format: "%.2f", seconds).replacingOccurrences(of: ".", with: ",")
        return (timedOut ? "LIMITE de \(s) s (frase pode estar cortada)" : "motor terminou em \(s) s") + " | \(words) palavras"
    }

    public static func appending(_ line: String, to text: String) -> String {
        let lines = text.split(separator: "\n").map(String.init) + [line]
        return lines.suffix(maxLines).joined(separator: "\n") + "\n"
    }
}

/// Qual motor de ditado usar. Uma frase cancelada pelo próprio app (Esc, microfone desligado, frase entregue)
/// não é falha do motor novo. Só três falhas de verdade seguidas fazem voltar ao motor antigo.
public struct EngineChoice: Sendable {
    public static let maxFailures = 3
    public private(set) var failures = 0
    public var useNew: Bool { failures < Self.maxFailures }

    public init() {}

    public mutating func ended(failed: Bool, cancelledByUs: Bool) {
        if cancelledByUs { return }
        failures = failed ? failures + 1 : 0
    }
}
