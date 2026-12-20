import AudioToolbox
import AVFoundation
import MaosCore
import Speech

/// Para onde vai o áudio do microfone: o trecho da frase que está sendo reconhecido agora.
/// O microfone fica ligado a conversa toda. Mede também o som, para saber quando o usuário fala ou para.
/// Entre uma frase e outra o áudio fica guardado (até 3 s): o começo da frase seguinte nunca se perde.
final class AudioFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var sink: ((AVAudioPCMBuffer) -> Void)?
    private var queue: [AVAudioPCMBuffer] = []
    private var queuedSeconds = 0.0
    /// O último meio segundo de áudio. Quando a frase fecha, ele vai junto para a próxima:
    /// uma fala que começou bem na hora do fechamento não perde o começo.
    private var recent: [AVAudioPCMBuffer] = []
    private var recentSeconds = 0.0
    private var detector = SilenceDetector()
    private let clock = Date()
    var onEvent: (@Sendable (SilenceDetector.Event) -> Void)?

    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) {
        set(sink: r.map { req in { req.append($0) } })
    }

    /// Para onde vai o áudio agora; nil guarda o áudio para a próxima frase.
    func set(sink s: ((AVAudioPCMBuffer) -> Void)?) {
        lock.withLock {
            if s == nil, sink != nil {
                queue = recent
                queuedSeconds = recentSeconds
            }
            sink = s
            guard let s else { return }
            for b in queue { s(b) }
            queue = []
            queuedSeconds = 0
        }
    }

    /// Microfone ligado ou desligado: mede o barulho de fundo outra vez e descarta áudio guardado.
    func resetDetector() {
        lock.withLock {
            detector = SilenceDetector()
            queue = []
            queuedSeconds = 0
            recent = []
            recentSeconds = 0
        }
    }

    var heardSpeech: Bool { lock.withLock { detector.hasSpeech } }
    /// O microfone está ouvindo voz agora.
    var speakingNow: Bool { lock.withLock { detector.speaking } }

    func append(_ b: AVAudioPCMBuffer) {
        var level: Float = 0
        if let p = b.floatChannelData?[0], b.frameLength > 0 {
            var sum: Float = 0
            for i in 0..<Int(b.frameLength) { sum += p[i] * p[i] }
            level = (sum / Float(b.frameLength)).squareRoot()
        }
        let t = Date().timeIntervalSince(clock)
        let event: SilenceDetector.Event? = lock.withLock {
            let e = detector.feed(level: level, at: t)
            recent.append(b)
            recentSeconds += Double(b.frameLength) / b.format.sampleRate
            while recentSeconds > 0.5, recent.count > 1 {
                let old = recent.removeFirst()
                recentSeconds -= Double(old.frameLength) / old.format.sampleRate
            }
            if let sink {
                sink(b)
            } else {
                queue.append(b)
                queuedSeconds += Double(b.frameLength) / b.format.sampleRate
                while queuedSeconds > 3, !queue.isEmpty {
                    let old = queue.removeFirst()
                    queuedSeconds -= Double(old.frameLength) / old.format.sampleRate
                }
            }
            return e
        }
        if let event { onEvent?(event) }
    }
}

/// Ditado em pt-BR no próprio Mac.
/// A frase termina com 1,8 s de silêncio no microfone. Cada pausa curta fecha um trecho do ditado
/// (a Apple apaga o começo da frase depois de uma pausa); o texto final junta todos os trechos.
@MainActor
final class Voice {
    /// Sem palavra nova por este tempo, com texto já ouvido: fecha mesmo com barulho (TV alta).
    static let stallSeconds = 3.5

    let partial: (String) -> Void
    let final: (String) -> Void
    let failed: (String) -> Void
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    /// Recriado cada vez que o microfone liga: assim pega o aparelho atual (um fone que acabou de entrar, por exemplo).
    private var engine = AVAudioEngine()
    private var configObserver: NSObjectProtocol?
    /// UID do microfone escolhido nas Configurações; vazio = o do sistema.
    var microphoneUID: () -> String = { "" }
    private let feed = AudioFeed()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var tasks: [Int: SFSpeechRecognitionTask] = [:]
    private var pending: Set<Int> = []
    private var segment = -1
    private var phraseId = 0
    private var transcript = PhraseTranscript()
    private var shown = ""
    private var phraseStart = Date()
    private var lastProgress = Date()
    private var ending = false
    /// Quando a fala acabou (finish), para medir quanto o motor leva para terminar de escrever.
    private var finishAt: Date?
    /// Por que a frase terminou (vai para o registro de tempos).
    private var endReason = ""
    /// Frase parada no meio ("E veja se…"): espera até esta hora pelo resto antes de entregar.
    private var holdUntil: Date?
    static let unfinishedExtraSeconds = 1.2
    private var ticker: Task<Void, Never>?
    private var micOn = false
    private var phraseOpen = false
    /// Palavras que o ditado deve preferir (vocabulário do usuário).
    var hints: [String] = []
    /// Motor novo da Apple (macOS 26): formato de áudio dele, ou nil para usar o motor antigo.
    private var modernFormat: AVAudioFormat?
    private var checkedModern = false
    /// Falhas de verdade do motor novo (cancelar uma frase não conta).
    private var engineChoice = EngineChoice()
    /// A frase em andamento no motor novo (ModernDictation).
    private var modern: AnyObject?
    private var streaming = StreamingTranscript()
    private var usingModern: Bool { modern != nil }
    private var currentText: String { usingModern ? streaming.text : transcript.text }

    init(partial: @escaping (String) -> Void, final: @escaping (String) -> Void, failed: @escaping (String) -> Void) {
        self.partial = partial
        self.final = final
        self.failed = failed
        feed.onEvent = { [weak self] e in
            Task { @MainActor in self?.heard(e) }
        }
    }

    /// Liga o microfone (se preciso) e começa a ouvir uma frase.
    func start() {
        if micOn { beginPhrase(); return }
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.final("")
                    self.failed("Falta a permissão de Reconhecimento de Fala. Libere em Ajustes do Sistema → Privacidade.")
                    return
                }
                if !self.checkedModern {
                    self.checkedModern = true
                    if #available(macOS 26.0, *) { self.modernFormat = await ModernDictation.audioFormat() }
                }
                self.turnMicOn()
            }
        }
    }

    private func turnMicOn() {
        guard !micOn else { beginPhrase(); return }
        let oldEngineOK = recognizer.map { $0.isAvailable && $0.supportsOnDeviceRecognition } ?? false
        guard modernFormat != nil || oldEngineOK else {
            final("")
            failed("O ditado em português no Mac não está disponível. Use Control+Espaço para digitar.")
            return
        }
        engine = AVAudioEngine()
        let input = engine.inputNode
        // Microfone escolhido, se estiver conectado; senão o do sistema.
        if let mic = chooseMicrophone(saved: microphoneUID(), available: AudioDevices.inputs()),
           var dev = AudioDevices.deviceID(uid: mic.uid), let unit = input.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &dev, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        input.removeTap(onBus: 0)
        let feed = self.feed
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            final("")
            failed("Nenhum microfone disponível. Confira o microfone em Configurações.")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in feed.append(buf) }
        // Fone conectado ou desconectado no meio da conversa: o macOS para o motor de áudio.
        // Liga de novo com o aparelho novo, sem perder a frase em andamento.
        configObserver.map(NotificationCenter.default.removeObserver)
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartMic() }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            final("")
            failed("Não consegui usar o microfone: \(error.localizedDescription)")
            return
        }
        micOn = true
        feed.resetDetector()
        // Aparelho trocado no meio da frase: o resto vai num trecho novo, com o formato novo.
        // (O motor novo converte o formato novo sozinho; o antigo abre um trecho novo.)
        if phraseOpen { if !usingModern { startSegment() } } else { beginPhrase() }
    }

    private func beginPhrase() {
        guard micOn, !phraseOpen else { return }
        phraseId += 1
        transcript = PhraseTranscript()
        shown = ""
        ending = false
        holdUntil = nil
        pending = []
        phraseOpen = true
        phraseStart = Date()
        lastProgress = Date()
        streaming = StreamingTranscript()
        if !startModern() { startSegment() }
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                self?.tick()
            }
        }
    }

    /// A frase inteira no motor novo da Apple. Devolve false se ele não estiver disponível.
    private func startModern() -> Bool {
        guard #available(macOS 26.0, *), let fmt = modernFormat, engineChoice.useNew else { return false }
        let session = ModernDictation(format: fmt, hints: hints)
        modern = session
        feed.set(sink: { session.feed($0) })
        let id = phraseId
        Task { [weak self] in
            var failed = false
            do {
                try await session.run { text, isFinal in self?.modernText(text, isFinal: isFinal, phrase: id) }
            } catch {
                failed = true
            }
            guard let self else { return }
            // Frase cancelada pelo app (Esc, microfone desligado, já entregue) não é falha do motor.
            // Antes, qualquer cancelamento mandava o resto do dia para o motor antigo, que corta nas pausas.
            self.engineChoice.ended(failed: failed, cancelledByUs: session.wasCancelled)
            self.modernEnded(phrase: id)
        }
        return true
    }

    private func modernText(_ text: String, isFinal: Bool, phrase: Int) {
        guard phrase == phraseId, phraseOpen else { return }
        streaming.apply(text, isFinal: isFinal)
        let now = streaming.text
        if now != shown {
            shown = now
            lastProgress = Date()
            partial(now)
        }
    }

    private func modernEnded(phrase: Int) {
        guard phrase == phraseId, phraseOpen else { return }
        if ending { deliver() } else { finish("o motor encerrou") }
    }

    /// Um trecho novo do ditado dentro da mesma frase. O anterior termina sozinho e entrega o texto final dele.
    private func startSegment() {
        guard phraseOpen, !ending, let recognizer else { return }
        let old = request
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.contextualStrings = hints
        // Pontuação automática no próprio Mac: vírgulas, pontos e "?" pela entonação.
        req.addsPunctuation = true
        let seg = transcript.newSegment()
        segment = seg
        pending.insert(seg)
        request = req
        feed.set(req)
        old?.endAudio()
        let id = phraseId
        tasks[seg] = recognizer.recognitionTask(with: req) { result, error in
            Task { @MainActor in self.recognized(result, error, seg: seg, phrase: id) }
        }
    }

    private func recognized(_ result: SFSpeechRecognitionResult?, _ error: Error?, seg: Int, phrase: Int) {
        guard phrase == phraseId, phraseOpen else { return }
        if let result {
            transcript.update(seg, result.bestTranscription.formattedString)
            let now = transcript.text
            if now != shown {
                shown = now
                lastProgress = Date()
                partial(now)
            }
        }
        let done = (result?.isFinal ?? false) || (result == nil && error != nil)
        guard done else { return }
        pending.remove(seg)
        tasks[seg] = nil
        // O ditado encerrou o trecho por conta própria (limite de tempo dele): a frase segue num trecho novo.
        if seg == segment, !ending { startSegment() }
        if ending, pending.isEmpty { deliver() }
    }

    /// Fala e silêncio medidos no microfone.
    private func heard(_ e: SilenceDetector.Event) {
        guard phraseOpen, !ending else { return }
        switch e {
        case .speech:
            lastProgress = Date()
            holdUntil = nil
        case .pause:
            if !usingModern { startSegment() }
        case .end:
            // Só espera a mais quando a frase claramente não acabou; pedido completo sai na hora.
            if looksUnfinished(currentText) {
                holdUntil = Date().addingTimeInterval(Self.unfinishedExtraSeconds)
            } else {
                finish("silêncio")
            }
        }
    }

    private func tick() {
        guard phraseOpen, !ending else { return }
        let now = Date()
        // Ainda falando: o ditado pode estar atrasado, mas a frase não acabou.
        if feed.speakingNow { lastProgress = now }
        if let h = holdUntil, now >= h { finish("silêncio depois de frase pendurada"); return }
        let empty = currentText.isEmpty
        // Ninguém falou em 8 s: fecha a frase vazia (o controlador decide se continua ouvindo).
        if empty, !feed.heardSpeech, now.timeIntervalSince(phraseStart) > 8 { finish("ninguém falou"); return }
        // Barulho que não deixa o silêncio chegar: sem palavra nova há 3,5 s, a frase acabou.
        if !empty, now.timeIntervalSince(lastProgress) > Self.stallSeconds { finish("sem palavra nova em 3,5 s"); return }
        if now.timeIntervalSince(phraseStart) > 120 { finish("limite de 2 min") }
    }

    /// Fecha a frase: espera o ditado entregar as últimas palavras (centésimos de segundo) e entrega o texto.
    /// O áudio que chega depois fica guardado para a próxima frase.
    func finish(_ why: String = "pedido") {
        guard phraseOpen, !ending else { return }
        ending = true
        endReason = why
        finishAt = Date()
        feed.set(nil)
        let id = phraseId
        // O motor novo escreve com atraso: espera ele terminar (normalmente < 0,1 s; até 3 s se estiver atrasado),
        // em vez de cortar as últimas palavras. O motor antigo continua com 0,5 s.
        var limit = 0.5
        if #available(macOS 26.0, *), let session = modern as? ModernDictation {
            limit = PhraseTiming.finalizeLimit
            Task { await session.finish() }
        } else {
            request?.endAudio()
            request = nil
            if pending.isEmpty { deliver(); return }
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
            guard let self, self.phraseId == id, self.phraseOpen else { return }
            self.deliver(timedOut: true)
        }
    }

    private func deliver(timedOut: Bool = false) {
        guard phraseOpen else { return }
        if let t = finishAt {
            let words = currentText.split(whereSeparator: \.isWhitespace).count
            logTiming(usingModern
                ? PhraseTiming.line(seconds: Date().timeIntervalSince(t), words: words, timedOut: timedOut) + " | fim: \(endReason)"
                : "motor ANTIGO (pode cortar nas pausas) | \(words) palavras | fim: \(endReason)")
        }
        finishAt = nil
        phraseOpen = false
        ending = false
        ticker?.cancel()
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        pending = []
        let text = currentText
        cancelModern()
        final(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func cancelModern() {
        if #available(macOS 26.0, *), let session = modern as? ModernDictation { session.cancel() }
        modern = nil
    }

    private func logTiming(_ line: String) {
        let url = AppPaths.support.appendingPathComponent("ditado-tempos.log")
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime])
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? PhraseTiming.appending("\(stamp) \(line)", to: old).write(to: url, atomically: true, encoding: .utf8)
    }

    /// O aparelho de áudio mudou: desliga o motor e liga de novo, mantendo a frase.
    private func restartMic() {
        guard micOn else { return }
        micOn = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        turnMicOn()
    }

    /// Troca de microfone nas Configurações: vale já, se o microfone estiver ligado.
    func microphoneChanged() { restartMic() }

    /// Desliga o microfone de vez (fim do modo conversa). Descarta a frase em andamento.
    func shutdown() {
        phraseOpen = false
        ending = false
        phraseId += 1
        ticker?.cancel()
        feed.set(nil)
        request?.endAudio()
        request = nil
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        pending = []
        cancelModern()
        feed.resetDetector()
        configObserver.map(NotificationCenter.default.removeObserver)
        configObserver = nil
        guard micOn else { return }
        micOn = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }
}
