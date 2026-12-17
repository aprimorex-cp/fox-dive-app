import AVFoundation
import Speech

/// Uma frase no motor novo de ditado da Apple (macOS 26), no próprio Mac.
/// Diferente do motor antigo, ele não apaga o começo da frase depois de uma pausa:
/// um só reconhecimento cobre a frase inteira.
@available(macOS 26.0, *)
final class ModernDictation: @unchecked Sendable {
    static let locale = Locale(identifier: "pt-BR")

    /// Formato de áudio que o motor quer, ou nil se o português não estiver instalado no Mac.
    /// Não baixa nada: sem o modelo instalado, o Fox usa o motor antigo.
    static func audioFormat() async -> AVAudioFormat? {
        guard SpeechTranscriber.isAvailable else { return nil }
        let installed = await SpeechTranscriber.installedLocales
        guard installed.contains(where: { $0.identifier(.bcp47) == "pt-BR" }) else { return nil }
        let t = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        return await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t])
    }

    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let input: AsyncStream<AnalyzerInput>
    private let builder: AsyncStream<AnalyzerInput>.Continuation
    private let format: AVAudioFormat
    private let hints: [String]
    private let lock = NSLock()
    private var converter: AVAudioConverter?

    init(format: AVAudioFormat, hints: [String]) {
        self.format = format
        self.hints = hints
        transcriber = SpeechTranscriber(locale: Self.locale, preset: .progressiveTranscription)
        analyzer = SpeechAnalyzer(modules: [transcriber])
        (input, builder) = AsyncStream.makeStream(of: AnalyzerInput.self)
    }

    /// Áudio do microfone, no formato que vier (muda quando um fone entra): converte e entrega ao motor.
    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            if converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: format)
            }
            guard let converter, buffer.frameLength > 0 else { return }
            let ratio = format.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var given = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { builder.yield(AnalyzerInput(buffer: out)) }
        }
    }

    /// Roda o reconhecimento até a frase acabar. `onText` recebe cada pedaço (em andamento ou fechado).
    func run(onText: @escaping @MainActor (String, Bool) -> Void) async throws {
        if !hints.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = hints
            try? await analyzer.setContext(context)
        }
        try await analyzer.start(inputSequence: input)
        for try await r in transcriber.results {
            let text = String(r.text.characters)
            let final = r.isFinal
            await MainActor.run { onText(text, final) }
        }
    }

    /// Fim da fala: o motor entrega as últimas palavras (centésimos de segundo) e encerra.
    func finish() async {
        builder.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
    }

    /// O app cancelou a frase (não foi falha do motor).
    var wasCancelled: Bool { lock.withLock { cancelled } }
    private var cancelled = false

    func cancel() {
        lock.withLock { cancelled = true }
        builder.finish()
        Task { await analyzer.cancelAndFinishNow() }
    }
}
