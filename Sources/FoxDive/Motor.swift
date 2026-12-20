import AppKit
import CoreMedia
import Darwin
import MaosCore
import ScreenCaptureKit

/// O Olho do motor de visão: recebe a tela principal ao vivo pelo ScreenCaptureKit e guarda os últimos
/// segundos na RAM. Só roda com o Fox acordado; nada vai para o disco além da linha de consumo.
///
/// Relógio único: todos os tempos do motor (quadro capturado, fim da última ação, agora) são segundos do
/// relógio do host (`Motor.clockNow()`), o mesmo dos carimbos de tempo dos quadros do ScreenCaptureKit.
final class Motor: NSObject, @unchecked Sendable, SCStreamOutput, SCStreamDelegate {
    private enum State { case off, starting, on }

    private let permissions: () -> Permissions
    private let queue = DispatchQueue(label: "fox.motor", qos: .userInitiated)
    private static let logQueue = DispatchQueue(label: "fox.motor-log", qos: .utility)
    private static let ringSeconds = 1.0
    /// Sem quadro (completo ou "sem mudança") por mais que isto, wait_still e changes não confiam no que têm.
    private static let maxFrameSilence = 0.5
    private static let logEvery = 10.0
    /// Tamanho do quadro cinza que a percepção compara.
    private static let grayWidth = 320, grayHeight = 180
    private static let allCells = Set(0..<(FrameDiff.columns * FrameDiff.rows))

    // Estado lido pela fila da transmissão, pelas threads do canal e pela thread principal: sempre sob a trava.
    private let lock = NSLock()
    private var state = State.off
    /// Muda a cada liga e desliga: um início que terminou atrasado sabe que já não vale.
    private var generation = 0
    private var stream: SCStream?
    /// Tela e tamanho com que a transmissão foi ligada. Se a tela principal ou a resolução mudar, o motor
    /// desliga e o próximo `update` religa com a geometria nova.
    private var streamDisplay: (id: CGDirectDisplayID, size: (Int, Int))?
    private var ring = Motor.emptyRing()
    /// Último quadro "sem mudança" (status idle): a tela ainda era igual ao quadro mais recente nesse momento.
    private var unchangedAt: Double?
    /// Percepção: o quadro cinza anterior e há quanto tempo a tela está parada / o que mudou desde a última olhada.
    /// Zerada junto com a memória, para mudança velha nunca vazar.
    private var previousGray: GrayFrame?
    private var tracker = StillTracker()
    /// Muda a cada vez que a percepção é zerada: uma comparação feita fora da trava sabe que já não vale.
    private var perceptionEpoch = 0
    /// Quando chegou o último quadro aceito, completo ou "sem mudança" (relógio do motor).
    private var lastFrameSeenAt: Double?
    /// App da frente, lido só na thread principal.
    private var frontmost: String?
    private var cpuSample: (cpu: Double, at: Double)?
    private var logTimer: DispatchSourceTimer?
    private var activationObserver: NSObjectProtocol?
    private var screensObserver: NSObjectProtocol?

    init(permissions: @escaping () -> Permissions) {
        self.permissions = permissions
        super.init()
        if Thread.isMainThread { frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontmostChanged(app?.bundleIdentifier)
        }
        // Monitor plugado, tela principal trocada ou resolução mudada: desliga já; o próximo `update` religa.
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.stop()
        }
    }

    deinit {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let screensObserver { NotificationCenter.default.removeObserver(screensObserver) }
    }

    /// Segundos do relógio do host, o mesmo dos quadros do ScreenCaptureKit.
    static func clockNow() -> Double {
        CMClockGetTime(CMClockGetHostTimeClock()).seconds
    }

    private static func emptyRing() -> FrameRing<CGImage> {
        FrameRing(maxSeconds: ringSeconds, maxBytes: MotorMeter.ceilingBytes)
    }

    var isRunning: Bool { lock.withLock { state == .on } }

    /// Liga ou desliga conforme `MotorSwitch.shouldRun`. Chamar na thread principal, a cada mudança de estado
    /// do Fox e a cada tique do temporizador do Controller. Nunca lança erro nem mostra alerta.
    func update(awake: Bool, sleeping: Bool, stopped: Bool, idleSeconds: Double) {
        if Thread.isMainThread { frontmostChanged(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) }
        if MotorSwitch.shouldRun(awake: awake, sleeping: sleeping, stopped: stopped, idleSeconds: idleSeconds) {
            start()
        } else {
            stop()
        }
    }

    /// O quadro mais recente, se `FrameFreshness.isFresh`; senão `nil`.
    /// `lastActionEnd` está no relógio do motor (`Motor.clockNow()`).
    /// Se a tela principal ou o tamanho esperado já não são os da transmissão, devolve `nil` e desliga o motor,
    /// para o próximo `update` religar com a geometria nova.
    func freshFrame(lastActionEnd: Double, expected: (Int, Int)) -> CGImage? {
        let mainID = CGMainDisplayID()
        var staleStream: SCStream?
        let image: CGImage? = lock.withLock {
            guard state == .on, let display = streamDisplay else { return nil }
            guard display.id == mainID, display.size == expected else {
                staleStream = resetLocked()
                return nil
            }
            guard let latest = ring.latest else { return nil }
            let seenAt = max(latest.at, unchangedAt ?? latest.at)
            let fresh = FrameFreshness.isFresh(capturedAt: seenAt, lastActionEnd: lastActionEnd, now: Self.clockNow(),
                                               size: (latest.frame.width, latest.frame.height), expected: expected)
            return fresh ? latest.frame : nil
        }
        staleStream?.stopCapture { _ in }
        return image
    }

    // MARK: - Percepção para o Claude

    /// Espera a tela ficar parada por `quiet` segundos, até `timeout`. `nil` com o motor parado.
    /// O tempo parado só conta dentro da espera: logo depois de uma ação, a tela pode ainda nem ter começado a mudar.
    /// Volta na hora, com `still` falso, se `stopped` virar verdadeiro (Esc ou mouse do usuário).
    func waitStill(quiet: Double, timeout: Double, stopped: () -> Bool) async -> (still: Bool, waited: Double)? {
        let start = Self.clockNow()
        while true {
            let now = Self.clockNow()
            let stillFor: Double? = lock.withLock {
                guard state == .on, framesAreCurrentLocked(now: now) else { return nil }
                return tracker.stillFor(now: now)
            }
            guard let stillFor else { return nil }
            let waited = now - start
            if min(stillFor, waited) >= quiet { return (true, waited) }
            if waited >= timeout || stopped() { return (false, waited) }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// Retângulo, em pixels da foto, de tudo que mudou desde a última olhada, e o recorte; `nil` com o motor parado,
    /// sem quadro guardado ou com o quadro de tamanho diferente de `expected` (o da última screenshot).
    /// Quando devolve um recorte (mudança de até metade da tela), marca a olhada na mesma trava que leu as mudanças:
    /// um quadro que chegue logo depois entra na próxima resposta, nunca se perde.
    func changesSinceLook(expected: (Int, Int)) -> (rect: (x: Int, y: Int, width: Int, height: Int)?, crop: CGImage?)? {
        let now = Self.clockNow()
        return lock.withLock {
            guard state == .on, framesAreCurrentLocked(now: now), let latest = ring.latest else { return nil }
            let frame = latest.frame
            guard frame.width == expected.0, frame.height == expected.1 else { return nil }
            guard let cells = FrameDiff.bounds(tracker.cellsSinceMark) else { return (nil, nil) }
            let r = FrameDiff.pixels(cells, imageSize: (frame.width, frame.height))
            // Mais da metade da tela: o Claude vai precisar de uma screenshot; não marca olhada.
            guard r.width * r.height * 2 <= frame.width * frame.height else { return (r, nil) }
            let crop = frame.cropping(to: CGRect(x: r.x, y: r.y, width: r.width, height: r.height))
            if crop != nil { tracker.mark() }
            return (r, crop)
        }
    }

    /// Chamado quando o Claude olha a tela inteira: antes de capturar a `screenshot`. (`changes` marca sozinho.)
    func markLook() {
        lock.withLock { tracker.mark() }
    }

    /// `nil` com o motor parado.
    func reading() -> MotorReading? {
        let cpuNow = Self.processCPUSeconds()
        let now = Self.clockNow()
        return lock.withLock {
            guard state == .on else { return nil }
            // Processador do processo inteiro do Fox (não só do motor): diferença de `proc_pid_rusage`
            // entre esta leitura e a anterior, dividida pelo tempo que passou. É o que o sistema entrega sem
            // instrumentar cada fila. A memória é a do anel de quadros, o que o motor acrescenta ao app.
            var cpuPercent = 0.0
            if let cpuNow {
                if let last = cpuSample, now > last.at {
                    cpuPercent = max(0, (cpuNow - last.cpu) / (now - last.at) * 100)
                }
                cpuSample = (cpuNow, now)
            }
            return MotorReading(bytes: ring.bytes,
                                framesPerSecond: MotorMeter.framesPerSecond(timestamps: ring.timestamps, now: now),
                                cpuPercent: cpuPercent)
        }
    }

    // MARK: - Liga e desliga

    private func start() {
        let gen: Int? = lock.withLock {
            guard state == .off else { return nil }
            state = .starting
            generation += 1
            return generation
        }
        guard let gen else { return }
        // Sem a permissão de Gravação de Tela, fica parado em silêncio (sem pedir nada ao usuário).
        guard CGPreflightScreenCaptureAccess() else { failedStart(gen); return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let mainID = CGMainDisplayID()
                guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
                    self.failedStart(gen)
                    return
                }
                let me = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
                let scale = Double(filter.pointPixelScale)
                let (w, h) = ScreenMapping.imageSize(screenPixels: (Int(Double(display.width) * scale), Int(Double(display.height) * scale)))
                let config = SCStreamConfiguration()
                config.width = w
                config.height = h
                config.showsCursor = true
                config.minimumFrameInterval = CMTime(value: 1, timescale: 12)
                config.queueDepth = 3
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.colorSpaceName = CGColorSpace.sRGB
                let s = SCStream(filter: filter, configuration: config, delegate: self)
                try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                let current = self.lock.withLock {
                    guard self.generation == gen else { return false }
                    self.stream = s
                    return true
                }
                guard current else { return }
                try await s.startCapture()
                let started: Bool = self.lock.withLock {
                    guard self.generation == gen, self.stream === s else { return false }
                    self.state = .on
                    self.streamDisplay = (display.displayID, (w, h))
                    self.cpuSample = Self.processCPUSeconds().map { ($0, Self.clockNow()) }
                    self.logTimer = self.makeLogTimer()
                    return true
                }
                // Desligado enquanto ligava: a transmissão nova não fica rodando.
                if !started { try? await s.stopCapture() }
            } catch {
                self.failedStart(gen)
            }
        }
    }

    /// O início falhou: volta a parado, sem erro nem alerta.
    private func failedStart(_ gen: Int) {
        let s: SCStream? = lock.withLock {
            guard generation == gen else { return nil }
            return resetLocked()
        }
        s?.stopCapture { _ in }
    }

    private func stop() {
        let s: SCStream? = lock.withLock {
            guard state != .off else { return nil }
            return resetLocked()
        }
        s?.stopCapture { _ in }
    }

    /// Marca parado e apaga a memória inteira. Devolve a transmissão a encerrar fora da trava.
    private func resetLocked() -> SCStream? {
        state = .off
        generation += 1
        let s = stream
        stream = nil
        streamDisplay = nil
        // Anel novo: apaga os quadros e devolve a janela de tempo cheia, se o teto a tinha encolhido.
        ring = Self.emptyRing()
        unchangedAt = nil
        resetPerceptionLocked()
        cpuSample = nil
        logTimer?.cancel()
        logTimer = nil
        return s
    }

    // MARK: - Quadros

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, lock.withLock({ self.stream === stream }) else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw) else {
            // Sem saber o que é o quadro, o guardado não pode ser dado como a tela de agora.
            lock.withLock { if self.stream === stream { clearFramesLocked() } }
            return
        }
        let pts = sampleBuffer.presentationTimeStamp
        // O carimbo do quadro é do relógio do host. Fora do esperado, não dá para saber quando a tela foi
        // capturada: apaga a memória em vez de arriscar servir uma foto de antes da última ação.
        guard pts.isValid, abs(pts.seconds - Self.clockNow()) < 1 else {
            lock.withLock { clearFramesLocked() }
            return
        }
        let at = pts.seconds

        // O app da frente é conferido dentro da mesma trava que guarda: se um app proibido vier para a frente
        // no meio, ou a memória já foi apagada e nada entra, ou o quadro entra e é apagado logo em seguida.
        let forbidden = forbiddenForFrames()
        // App proibido na frente: apaga e nem copia nem reduz o quadro. A conferência se repete na trava que guarda.
        let allowed: Bool = lock.withLock {
            guard self.stream === stream else { return false }
            guard MotorSwitch.keepsFrames(frontmostBundleId: frontmost, forbidden: forbidden) else {
                clearFramesLocked()
                return false
            }
            return true
        }
        guard allowed else { return }

        switch status {
        case .complete:
            guard let pixels = sampleBuffer.imageBuffer, let (image, bytes) = Self.ownedImage(pixels) else {
                // Quadro novo perdido: o que está guardado já não é a tela; apaga para não servir foto velha.
                lock.withLock { clearFramesLocked() }
                return
            }
            // Percepção na fila da transmissão, fora da trava: reduz para cinza e compara com o anterior.
            let gray = Self.grayFrame(image)
            let (previous, epoch) = lock.withLock { (previousGray, perceptionEpoch) }
            let cells: Set<Int>? = if let gray, let previous { FrameDiff.changedCells(previous, gray) } else { nil }
            lock.withLock {
                guard self.stream === stream else { return }
                guard MotorSwitch.keepsFrames(frontmostBundleId: frontmost, forbidden: forbidden) else {
                    clearFramesLocked()
                    return
                }
                ring.append(image, at: at, bytes: bytes)
                unchangedAt = nil
                lastFrameSeenAt = Self.clockNow()
                // Sem quadro anterior (início, memória apagada no meio) não dá para saber o que mudou: conta a tela inteira.
                let changed = epoch == perceptionEpoch ? cells ?? Self.allCells : Self.allCells
                tracker.note(changed: !changed.isEmpty, at: at)
                tracker.add(changed)
                previousGray = gray
            }
        case .idle:
            lock.withLock {
                guard self.stream === stream else { return }
                guard MotorSwitch.keepsFrames(frontmostBundleId: frontmost, forbidden: forbidden) else {
                    clearFramesLocked()
                    return
                }
                // Tela parada conta mesmo com a memória vazia (logo depois de apagada): wait_still não espera à toa.
                tracker.note(changed: false, at: at)
                lastFrameSeenAt = Self.clockNow()
                guard ring.latest != nil else { return }
                unchangedAt = at
            }
        default:
            // Tela em branco, transmissão suspensa e outros: o quadro guardado já não é a tela de agora.
            lock.withLock { if self.stream === stream { clearFramesLocked() } }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock {
            guard self.stream === stream else { return }
            _ = resetLocked()
        }
    }

    /// App da frente mudou (lido na thread principal). Se for proibido, apaga a memória na hora.
    private func frontmostChanged(_ bundleId: String?) {
        let forbidden = forbiddenForFrames()
        lock.withLock {
            frontmost = bundleId
            if !MotorSwitch.keepsFrames(frontmostBundleId: bundleId, forbidden: forbidden) { clearFramesLocked() }
        }
    }

    /// Apps proibidos que apagam a memória. O próprio Fox fica de fora: as janelas dele já são excluídas de
    /// todo quadro pelo filtro da transmissão, e ele está na lista para não agir sobre si mesmo, não para esconder pixels.
    private func forbiddenForFrames() -> Set<String> {
        var forbidden = Set(permissions().forbiddenApps)
        if let me = Bundle.main.bundleIdentifier { forbidden.remove(me) }
        return forbidden
    }

    private func clearFramesLocked() {
        ring.clear()
        unchangedAt = nil
        resetPerceptionLocked()
    }

    private func resetPerceptionLocked() {
        previousGray = nil
        tracker = StillTracker()
        perceptionEpoch += 1
        lastFrameSeenAt = nil
    }

    /// O último quadro (completo ou "sem mudança") chegou há pouco: dá para confiar em "parada" e "o que mudou".
    private func framesAreCurrentLocked(now: Double) -> Bool {
        guard let seen = lastFrameSeenAt else { return false }
        return now - seen <= Self.maxFrameSilence
    }

    /// Reduz o quadro para cinza 320×180 (linha 0 em cima), para a comparação.
    private static func grayFrame(_ image: CGImage) -> GrayFrame? {
        let w = grayWidth, h = grayHeight
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? GrayFrame(width: w, height: h, pixels: pixels) : nil
    }

    /// Copia o quadro para uma imagem própria: o buffer do ScreenCaptureKit volta para ele na hora.
    private static func ownedImage(_ pixels: CVPixelBuffer) -> (CGImage, Int)? {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixels)
        let bytes = bytesPerRow * height
        let data = Data(bytes: base, count: bytes)
        guard let provider = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                  space: space, bitmapInfo: info, provider: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return (image, bytes)
    }

    // MARK: - Medidor

    /// Tempo de processador gasto pelo processo do Fox até agora, em segundos.
    private static func processCPUSeconds() -> Double? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0) }
        }
        guard result == 0 else { return nil }
        // Os tempos vêm em unidades do relógio do Mach (no Apple Silicon, não são nanossegundos).
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        return ticks * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    private static let timebase: mach_timebase_info_data_t = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return tb
    }()

    /// A cada 10 s ligado, uma linha de consumo em `motor-consumo.log`.
    private func makeLogTimer() -> DispatchSourceTimer {
        let t = DispatchSource.makeTimerSource(queue: Self.logQueue)
        t.schedule(deadline: .now() + Self.logEvery, repeating: Self.logEvery)
        t.setEventHandler { [weak self] in
            guard let self, let r = self.reading() else { return }
            Self.appendLog(MotorMeter.logLine(r, at: Date()))
        }
        t.resume()
        return t
    }

    /// Acrescenta a linha ao registro (fila do registro). Qualquer falha aqui é ignorada: o registro nunca derruba o motor.
    private static func appendLog(_ text: String) {
        let url = AppPaths.motorLog
        let line = Data(text.utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line)
        } else {
            try? line.write(to: url)
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > LogCap.maxBytes, let data = try? Data(contentsOf: url) {
            try? LogCap.trimmed(data).write(to: url, options: .atomic)
        }
    }
}
