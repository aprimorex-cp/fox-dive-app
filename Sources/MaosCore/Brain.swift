import Foundation

/// Mantém um processo do Claude Code vivo e conversa com ele por stream-json.
public final class Brain: @unchecked Sendable {
    let executable: String
    let argumentsFor: (_ resume: String?) -> [String]
    let idleSeconds: Double
    let watchdogSeconds: Double
    let stopGraceSeconds: Double
    let onEvent: (BrainEvent) -> Void
    let workingDirectory: URL

    private let q = DispatchQueue(label: "brain")
    private var process: Process?
    private var stdin: FileHandle?
    private var generation = 0
    private var buffer = Data()
    private var sessionId: String?
    private var sessionStarted: Date?
    private var hadMessage = false
    private var lastActivity = Date()
    private var lastOutput = Date()
    private var stopping = false
    private var _busy = false
    private var timer: DispatchSourceTimer?
    private var closed = false
    /// Pedido feito enquanto o anterior ainda está parando; vai quando a parada terminar.
    private var pending: String?
    private var turn = 0
    private var watchdogPaused = false

    public var busy: Bool { q.sync { _busy } }

    public init(
        executable: String, argumentsFor: @escaping (_ resume: String?) -> [String], idleSeconds: Double = 600,
        watchdogSeconds: Double = 120, stopGraceSeconds: Double = 2,
        workingDirectory: URL = FileManager.default.homeDirectoryForCurrentUser, onEvent: @escaping (BrainEvent) -> Void
    ) {
        self.workingDirectory = workingDirectory
        self.executable = executable
        self.argumentsFor = argumentsFor
        self.idleSeconds = idleSeconds
        self.watchdogSeconds = watchdogSeconds
        self.stopGraceSeconds = stopGraceSeconds
        self.onEvent = onEvent
        let t = DispatchSource.makeTimerSource(queue: q)
        let tick = min(0.25, watchdogSeconds / 4, idleSeconds / 4)
        t.schedule(deadline: .now() + tick, repeating: tick)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    public func warmUp() { q.async { if self.process == nil { self.spawn(resume: nil) } } }

    public func send(_ text: String) {
        q.async {
            if self.stopping {
                self.pending = text
                return
            }
            if self.process == nil { self.spawn(resume: self.resumableSession()) }
            self.write(text)
        }
    }

    public func stop() {
        q.async {
            self.pending = nil
            guard self._busy, !self.stopping else { return }
            self.stopping = true
            try? self.stdin?.write(contentsOf: Data(interruptLine.utf8))
            let stoppedTurn = self.turn
            self.q.asyncAfter(deadline: .now() + self.stopGraceSeconds) {
                guard self.turn == stoppedTurn, self.stopping else { return }
                let resume = self.resumableSession()
                self.kill()
                self.spawn(resume: resume)
                self.stopResolved()
            }
        }
    }

    /// Enquanto o usuário responde uma confirmação, o vigia não conta o tempo.
    public func setWatchdogPaused(_ paused: Bool) {
        q.async {
            self.watchdogPaused = paused
            self.lastOutput = Date()
        }
    }

    public func shutdown() {
        q.sync {
            closed = true
            timer?.cancel()
            kill()
        }
    }

    // MARK: - Interno (sempre na fila q)

    private func write(_ text: String) {
        guard let stdin else { return }
        _busy = true
        stopping = false
        hadMessage = true
        turn += 1
        lastActivity = Date()
        lastOutput = Date()
        try? stdin.write(contentsOf: Data(userMessageLine(text).utf8))
        onEvent(.turnStarted)
    }

    /// O turno interrompido acabou: segue com o pedido que esperava, ou avisa que parou.
    private func stopResolved() {
        if let next = pending {
            pending = nil
            stopping = false
            write(next)
        } else {
            finish(.finished(text: "Parado.", isError: false))
        }
    }

    private func resumableSession() -> String? {
        guard hadMessage, let sid = sessionId, Date().timeIntervalSince(lastActivity) < idleSeconds else { return nil }
        return sid
    }

    private func spawn(resume: String?) {
        guard !closed else { return }
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            onEvent(.finished(text: "Claude Code não encontrado em \(executable).", isError: true))
            return
        }
        generation += 1
        let gen = generation
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = argumentsFor(resume)
        p.currentDirectoryURL = workingDirectory
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/share/fnm/aliases/default/bin"]
        env["PATH"] = (extra + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        p.environment = env
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            self?.q.async { self?.receive(data, gen: gen) }
        }
        p.terminationHandler = { [weak self] _ in
            self?.q.async { self?.terminated(gen: gen) }
        }
        do { try p.run() } catch {
            onEvent(.finished(text: "Não consegui iniciar o Claude Code: \(error.localizedDescription)", isError: true))
            return
        }
        process = p
        stdin = input.fileHandleForWriting
        buffer = Data()
        if resume == nil {
            sessionId = nil
            hadMessage = false
        }
        lastOutput = Date()
    }

    private func kill() {
        generation += 1
        if let p = process, p.isRunning { p.terminate() }
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process = nil
        stdin = nil
        buffer = Data()
    }

    private func receive(_ data: Data, gen: Int) {
        guard gen == generation, !data.isEmpty else { return }
        lastOutput = Date()
        buffer.append(data)
        while let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...nl)
            for event in parseBrainLine(line) { handle(event) }
        }
    }

    private func handle(_ event: BrainEvent) {
        switch event {
        case .started(let sid, _):
            if sessionId != sid { sessionStarted = Date() }
            sessionId = sid
            onEvent(event)
        case .finished:
            if stopping { stopResolved() } else { finish(event) }
        case .tools:
            onEvent(event)
        default:
            if !stopping { onEvent(event) }
        }
    }

    private func finish(_ event: BrainEvent) {
        guard _busy else { return }
        _busy = false
        stopping = false
        lastActivity = Date()
        onEvent(event)
    }

    private func terminated(gen: Int) {
        guard gen == generation else { return }
        process = nil
        stdin = nil
        pending = nil
        finish(.finished(text: "O Claude Code fechou inesperadamente.", isError: true))
    }

    private func tick() {
        guard !closed else { return }
        if watchdogPaused { lastOutput = Date() }
        if _busy, Date().timeIntervalSince(lastOutput) > watchdogSeconds {
            finish(.finished(text: "O Claude não respondeu.", isError: true))
            kill()
            spawn(resume: nil)
            return
        }
        if !_busy, hadMessage, process != nil, Date().timeIntervalSince(lastActivity) > idleSeconds {
            kill()
            sessionId = nil
            hadMessage = false
            spawn(resume: nil)
        }
    }
}
