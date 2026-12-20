import AppKit
import MaosCore

/// Estado lido fora da thread principal (mãos e cérebro), protegido por trava.
final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var _permissions: Permissions
    private var _tools: [String: [String]]
    private var count = 0
    init(_ p: Permissions, _ t: [String: [String]]) { _permissions = p; _tools = t }
    var permissions: Permissions {
        get { lock.withLock { _permissions } }
        set { lock.withLock { _permissions = newValue } }
    }
    var tools: [String: [String]] {
        get { lock.withLock { _tools } }
        set { lock.withLock { _tools = newValue } }
    }
    func resetSteps() { lock.withLock { count = 0 } }
    func nextStep() -> Int { lock.withLock { count += 1; return count } }
}

/// Liga tudo: cérebro (Claude Code), mãos, parada, voz, balão e borda.
@MainActor
final class Controller: ObservableObject {
    enum Mode: Equatable { case hidden, input, listening, working, answer, confirm }

    @Published var mode: Mode = .hidden { didSet { syncMotor() } }
    @Published var lines: [String] = []
    @Published var answer = ""
    @Published var isError = false
    @Published var question = ""
    @Published var draft = ""
    @Published var permissions = Permissions.load(from: AppPaths.settings)
    @Published var history: [String] = []
    /// Modo conversa: o microfone continua ouvindo pedido após pedido.
    @Published var conversation = false { didSet { syncMotor() } }
    @Published var heard = ""
    /// Último pedido, mostrado no alto do bloquinho.
    @Published var lastRequest = ""
    /// O balão está à direita do bichinho (sem espaço à esquerda).
    @Published var bubbleOnRight = false
    /// Emojis saindo do bichinho agora.
    @Published var particles: [Particle] = []
    /// Parado há um tempo: o bichinho dorme.
    @Published var sleeping = false {
        didSet {
            syncMotor()
            // A escala da sessão das referências vale só enquanto o Fox está acordado.
            if sleeping { hands?.resetReferenceSession() }
        }
    }
    private var lastInteraction = Date()
    /// As configurações mudaram durante uma tarefa: recomeça o cérebro quando ela acabar.
    private var restartWhenIdle = false
    private var ambient: Task<Void, Never>?
    private var lastSpeech = Date()
    private var listenStarted = Date()
    private var quickFails = 0
    /// Troca de tarefa pela voz, esperando 2 s: dá tempo de juntar o resto da fala ou de cancelar com ⌥ Espaço.
    private var pendingSwitch: (text: String, task: Task<Void, Never>)?
    /// Junta a frase pendurada com a próxima.
    private var joiner = PhraseJoiner()
    static let switchGrace = 1.5

    var hands: Hands!
    var motor: Motor!
    var server: HandsSocketServer?
    var brain: Brain?
    var takeover: Takeover!
    var voice: Voice!
    var balloon: Balloon!
    var border = Border()
    private var confirmReply: CheckedContinuation<ConfirmAnswer, Never>?
    lazy var shared = Shared(permissions, connectorTools)
    private var hideTask: Task<Void, Never>?
    private var connectorTools: [String: [String]] = {
        let url = AppPaths.support.appendingPathComponent("connector-tools.json")
        guard let d = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: d)) ?? [:]
    }()

    let maxSteps = maxStepsPerRequest

    func start() {
        let token = AppPaths.token()
        motor = Motor(permissions: { [shared] in shared.permissions })
        hands = Hands(
            permissions: { [shared] in shared.permissions },
            confirm: { [weak self] q in await self?.ask(q) ?? confirmReplyText(.no(note: nil)) },
            status: { _ in })
        hands.motor = motor
        let maxSteps = maxSteps
        hands.onStep = { [shared] in
            shared.nextStep() > maxSteps
                ? "Limite de \(maxSteps) passos atingido. Pare agora e diga ao usuário o que fez e o que falta."
                : nil
        }
        hands.onRemember = { [weak self] lesson, topic, when in
            await MainActor.run { self?.remember(lesson, topic: topic, when: when) ?? HandsReply(text: "O app fechou.", isError: true) }
        }
        hands.onReferenceSaved = { [weak self] name, reason in
            Task { @MainActor in self?.referenceSaved(name, reason: reason) }
        }
        hands.onReadTopic = { topic in
            HandsReply(text: Knowledge.read(topic, KnowledgeStore.load(starter: Controller.starterLessons)))
        }
        hands.onVocabulary = { [weak self] wrong, right in
            await MainActor.run { self?.addVoiceCorrection(wrong: wrong, right: right) ?? HandsReply(text: "O app fechou.", isError: true) }
        }
        let hands = hands!
        let server = HandsSocketServer(path: AppPaths.socket, token: token) { tool, args in
            await hands.perform(tool: tool, args: args)
        }
        do { try server.start() } catch { show(error: "Não consegui abrir o canal das mãos: \(error)") }
        self.server = server
        takeover = Takeover { [weak self] in self?.stop(reason: "Parei: você assumiu o controle.") }
        voice = Voice(
            partial: { [weak self] t in
                self?.heard = self?.vocabulary.correct(t) ?? t
                self?.lastSpeech = Date()
            },
            final: { [weak self] t in self?.voiceFinished(punctuateQuestion(self?.vocabulary.correct(t) ?? t)) },
            failed: { [weak self] msg in self?.show(error: msg) })
        voice.microphoneUID = { [shared] in shared.permissions.microphone }
        balloon = Balloon(controller: self)
        if !Permits.accessibility(prompt: true) { Permits.openAccessibility() }
        if !Permits.screenRecording() { Permits.openScreenRecording() }
        makeBrain()
        cleanOldSessions()
        startAmbient()
    }

    // MARK: - Vocabulário da voz

    private var vocabulary = Controller.loadVocabulary()

    static func loadVocabulary() -> Vocabulary {
        let url = AppPaths.vocabulary
        if let s = try? String(contentsOf: url, encoding: .utf8) { return Vocabulary(text: s) }
        try? Vocabulary.starter.write(to: url, atomically: true, encoding: .utf8)
        return Vocabulary(text: Vocabulary.starter)
    }

    /// O Fox ensina uma palavra ao ditado, pela ferramenta própria (a pasta do app continua proibida para ele).
    func addVoiceCorrection(wrong: String, right: String) -> HandsReply {
        _ = Self.loadVocabulary()
        let current = (try? String(contentsOf: AppPaths.vocabulary, encoding: .utf8)) ?? Vocabulary.starter
        do {
            let updated = try Vocabulary.adding(wrong: wrong, right: right, to: current)
            try updated.write(to: AppPaths.vocabulary, atomically: true, encoding: .utf8)
            vocabulary = Vocabulary(text: updated)
            voice.hints = vocabulary.terms
            let shown = wrong.trimmingCharacters(in: .whitespaces).isEmpty ? right : "\(wrong) → \(right)"
            lines = Array((lines + ["📖 Aprendi a palavra: \(shown)"]).suffix(4))
            history.append("📖 Aprendi a palavra: \(shown)")
            react(.learned, count: 2)
            return HandsReply(text: "Regra acrescentada ao vocabulário da voz. Vale a partir da próxima frase falada.")
        } catch {
            return HandsReply(text: "\(error)", isError: true)
        }
    }

    /// Mantém as sessões antigas do Fox abaixo do limite das Configurações (prints e conversas ocupam espaço).
    func cleanOldSessions() {
        let limit = shared.permissions.sessionLimitMB
        guard limit > 0 else { return }
        Task.detached(priority: .background) {
            await MainActor.run { _ = SessionStore.clean(keep: SessionStore.current, limitMB: limit) }
        }
    }

    func openVocabulary() {
        _ = Self.loadVocabulary()
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([AppPaths.vocabulary], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Caderno de lições

    /// Lições com que o Fox começa: o que aprendemos nos primeiros testes.
    static let starterLessons = [
        "Para fechar um app, use quit_app com o nome que aparece no Mac (o Notes se chama Notas) ou cmd+q com ele na frente. Nunca clique no botão verde da janela: ele põe em tela cheia.",
        "Antes de digitar, confira na screenshot qual app está na frente e clique dentro da janela certa. Um clique fora dela faz o texto ir para o app errado.",
        "Para preencher uma grade (Sudoku, planilha), clique na primeira casa e mande a linha inteira numa chamada só de key, por exemplo \"5 right 3 right right 8\". Cada chamada custa segundos.",
        "Textos longos (uma página, um jogo em HTML) vão inteiros numa chamada só de type.",
        "No TextEdit, antes de salvar um arquivo .html, use cmd+shift+t (Converter em Texto Simples); senão ele salva como documento formatado.",
        "Jogos em tempo real, como a cobrinha, não dá para jogar: cada olhada na tela leva 2 a 3 segundos. Ofereça criar o jogo para o usuário jogar.",
        "Se o usuário mexer no mouse ou disser para, pare na hora e não retome sozinho; espere um pedido novo.",
    ]

    /// O Fox aprendeu algo: anota no tópico certo da base de conhecimento e mostra no balão.
    /// Só acrescenta: nunca apaga nem reescreve lições.
    func remember(_ lesson: String, topic: String, when: String?) -> HandsReply {
        let topics = KnowledgeStore.load(starter: Self.starterLessons)
        do {
            let r = try Knowledge.adding(lesson: lesson, slug: topic, existing: topics.first { $0.slug == topic },
                                         when: when, topicCount: topics.count)
            try KnowledgeStore.write(topic, r.text)
            lines = Array((lines + ["📝 Aprendi (\(topic)): \(r.lesson)"]).suffix(4))
            history.append("📝 Aprendi (\(topic)): \(r.lesson)")
            react(.learned, count: 2)
            return HandsReply(text: "Anotado no tópico \(topic).")
        } catch {
            if "\(error)".contains("encheu") {
                lines = Array((lines + ["📒 O tópico \(topic) encheu: organize quando puder."]).suffix(4))
            }
            return HandsReply(text: "\(error)", isError: true)
        }
    }

    /// O Fox guardou uma referência: o app avisa no balão e no histórico, como as lições.
    func referenceSaved(_ name: String, reason: String) {
        let line = "🖼️ Guardei a referência `\(name)`: \(reason)"
        lines = Array((lines + [line]).suffix(4))
        history.append(line)
    }

    /// Linha do menu: quantas referências há e quanto ocupam.
    func referenceLibraryLine() -> String {
        let library = RefLibrary(dir: AppPaths.references)
        let count = (try? library.list().count).map(String.init) ?? "?"
        return "Referências: \(count) · \(megabytesText(library.totalBytes())) MB"
    }

    /// Abre a pasta da base de conhecimento no Finder (um documento por assunto, editável no TextEdit).
    func openNotebook() {
        _ = KnowledgeStore.load(starter: Self.starterLessons)
        NSWorkspace.shared.open(AppPaths.knowledge)
    }

    // MARK: - Reações do bichinho

    /// Demonstração das reações, sem chamar o Claude (abra o app com --demo).
    func runDemo() {
        Task { [weak self] in
            func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            guard let self else { return }
            self.sleeping = true
            self.react(.sleep, count: 3)
            await wait(3.2)
            self.sleeping = false
            self.react(.greet)
            self.mode = .listening
            self.conversation = true
            self.heard = "abre a Calculadora e faz 12 vezes 8"
            self.react(.listening, count: 2)
            await wait(3)
            self.conversation = false
            self.lastRequest = "abre a Calculadora e faz 12 vezes 8"
            self.lines = ["Abrindo Calculadora…", "Digitando 12 × 8 ="]
            self.mode = .working
            self.react(.thinking)
            for _ in 0..<3 { await wait(1.1); self.react(.typing) }
            await wait(1)
            self.question = "Posso enviar o resultado por e-mail para a Ana?"
            self.mode = .confirm
            self.react(.question)
            await wait(3)
            self.answer = "Pronto: 12 × 8 = 96. A Calculadora está aberta."
            self.isError = false
            self.mode = .answer
            self.react(.done, count: 3)
            await wait(3.2)
            self.lastRequest = "valeu, ficou top!"
            self.answer = "De nada! 🧡"
            self.react(.love, count: 4)
            await wait(3.2)
            self.lastRequest = "kkkkk que bagulho insano"
            self.answer = "Haha, tamo junto!"
            self.react(.laugh, count: 3)
            await wait(3.2)
            self.lastRequest = "abre o app Xpto"
            self.answer = "Não encontrei o app \"Xpto\"."
            self.isError = true
            self.react(.oops, count: 2)
            await wait(3.2)
            self.isError = false
            self.mode = .hidden
            self.lastRequest = ""
        }
    }

    /// Solta emojis da reação, um atrás do outro.
    func react(_ r: Reaction, count: Int = 1) {
        let pool = emojis(for: r)
        for i in 0..<count {
            let p = Particle(emoji: pool[i % pool.count], born: Date().addingTimeInterval(Double(i) * 0.22),
                             drift: Double.random(in: -28...28), size: r == .sleep ? 18 : 26)
            particles.append(p)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((Particle.lifetime + Double(i) * 0.22 + 0.1) * 1_000_000_000))
                self?.particles.removeAll { $0.id == p.id }
            }
        }
    }

    /// Acordou: alguém falou com ele.
    private func touch() {
        lastInteraction = Date()
        if sleeping { sleeping = false }
    }

    // MARK: - Motor de visão

    /// Liga ou desliga o motor de visão conforme o estado do Fox. Chamado a cada mudança de `mode`,
    /// `conversation`, `sleeping` e `hands.stopped`, e a cada tique das reações de fundo (conta a inatividade).
    private func syncMotor() {
        guard let motor, let hands else { return }
        // Executando uma tarefa (ou esperando a confirmação no meio dela), o Fox está recebendo comandos:
        // não conta como inatividade.
        let idle = mode == .working || mode == .confirm ? 0 : Date().timeIntervalSince(lastInteraction)
        motor.update(awake: conversation || mode != .hidden, sleeping: sleeping, stopped: hands.stopped, idleSeconds: idle)
    }

    /// Leitura do medidor para o menu; `nil` com o motor parado.
    func motorReading() -> MotorReading? { motor?.reading() }

    /// Reações de fundo: digita enquanto trabalha, ouve, e dorme quando fica parado.
    private func startAmbient() {
        ambient = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                guard let self else { return }
                self.syncMotor()
                switch self.mode {
                case .working:
                    if Bool.random() { self.react(.typing) }
                case .listening:
                    if Int.random(in: 0..<3) == 0 { self.react(.listening) }
                case .hidden where self.conversation:
                    if Int.random(in: 0..<3) == 0 { self.react(.listening) }
                case .hidden:
                    let idle = Date().timeIntervalSince(self.lastInteraction)
                    if idle > 25 {
                        if !self.sleeping { self.sleeping = true }
                        self.react(.sleep)
                    }
                default:
                    break
                }
            }
        }
    }

    // MARK: - Cérebro

    func makeBrain() {
        brain?.shutdown()
        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let b = Brain(
            executable: AppPaths.claudeExecutable(),
            argumentsFor: { [shared] resume in
                let perms = shared.permissions
                let tools = shared.tools
                let cfg = mcpConfig(handsExecutable: exe, userServers: Self.userServers(), permissions: perms)
                if let d = try? JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted]) {
                    try? d.write(to: AppPaths.mcpConfig, options: .atomic)
                }
                return brainArguments(permissions: perms, connectorTools: tools, mcpConfigPath: AppPaths.mcpConfig.path,
                                      resume: resume, model: nil, memory: Knowledge.promptSection(KnowledgeStore.load(starter: Self.starterLessons)))
            },
            workingDirectory: AppPaths.brainFolder,
            onEvent: { [weak self] e in DispatchQueue.main.async { self?.handle(e) } })
        brain = b
        b.warmUp()
    }

    static func userServers() -> [String: Any] {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o["mcpServers"] as? [String: Any] ?? [:]
    }

    private func handle(_ e: BrainEvent) {
        switch e {
        case .started(let sid, let ok):
            SessionStore.current = sid
            if !ok, mode == .working { lines.append("As mãos não conectaram ao Claude Code.") }
        case .tools(let byServer):
            let changed = byServer != connectorTools.filter { byServer.keys.contains($0.key) }
            connectorTools.merge(byServer) { $1 }
            shared.tools = connectorTools
            if let d = try? JSONEncoder().encode(connectorTools) {
                try? d.write(to: AppPaths.support.appendingPathComponent("connector-tools.json"))
            }
            // A lista liberada depende dos nomes das ferramentas; recomeça para aplicá-la.
            if changed, !(brain?.busy ?? true) { makeBrain() }
        case .status(let s):
            lines = Array((lines + [s]).suffix(4))
            history.append("· \(s)")
        case .turnStarted:
            // Só agora as mãos voltam: o resto da tarefa interrompida não pode mais clicar nada.
            hands.stopped = false
            syncMotor()
        case .text(let t):
            answer = t
        case .finished(let text, let err):
            // Tarefa acabou (ou deu erro) com o botão do mouse apertado: solta.
            hands.releaseHeld(reason: "a tarefa terminou")
            if restartWhenIdle {
                restartWhenIdle = false
                DispatchQueue.main.async { [weak self] in self?.makeBrain() }
            }
            takeover.disarm()
            border.hide()
            answer = text.isEmpty ? answer : text
            isError = err
            mode = .answer
            history.append((err ? "⚠︎ " : "Claude: ") + answer)
            touch()
            if err { react(.oops, count: 2) } else if text != "Parado." { react(.done, count: 3) }
            balloon.show()
            scheduleHide()
            cleanOldSessions()
        }
    }

    // MARK: - Pedidos

    func request(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { hide(); return }
        if ["para", "pare", "parar", "cancela", "cancelar"].contains(t.lowercased().trimmingCharacters(in: .punctuationCharacters)) {
            stop(reason: "Parado.")
            return
        }
        hideTask?.cancel()
        shared.resetSteps()
        answer = ""
        isError = false
        lines = ["Pensando…"]
        mode = .working
        history.append("Você: \(t)")
        lastRequest = t
        touch()
        if let r = reaction(forUserText: t) { react(r, count: r == .love ? 4 : 3) } else { react(.thinking) }
        balloon.show()
        if permissions.mouseKeyboard { takeover.arm() }
        border.show()
        brain?.send(t)
    }

    /// Começa do zero, mesmo no meio de um pedido.
    func newConversation() {
        hands.stopped = true
        syncMotor()
        confirmReply?.resume(returning: .no(note: nil))
        confirmReply = nil
        takeover.disarm()
        border.hide()
        makeBrain()
        answer = "Nova conversa."
        isError = false
        mode = .answer
        balloon.show()
        scheduleHide()
    }

    /// Um pedido novo no meio de uma tarefa: para o que está fazendo na hora e faz o novo.
    func interrupt(with text: String) {
        hands.stopped = true
        syncMotor()
        confirmReply?.resume(returning: .no(note: nil))
        confirmReply = nil
        brain?.stop()
        react(.stop)
        request(text)
    }

    func stop(reason: String) {
        hands.stopped = true
        syncMotor()
        confirmReply?.resume(returning: .no(note: nil))
        confirmReply = nil
        takeover.disarm()
        border.hide()
        brain?.stop()
        react(.stop)
        answer = reason
        isError = false
        mode = .answer
        scheduleHide()
    }

    // MARK: - Confirmação

    func ask(_ q: String) async -> String {
        // Uma pergunta nova substitui a anterior, que vira "não".
        confirmReply?.resume(returning: .no(note: nil))
        confirmReply = nil
        takeover.disarm()
        brain?.setWatchdogPaused(true)
        question = q
        mode = .confirm
        react(.question)
        balloon.show()
        // Responde "não" antes que o canal das mãos desista (60 s).
        let timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000_000)
            guard !Task.isCancelled, let self, self.confirmReply != nil else { return }
            self.answerConfirm(false)
            self.lines = ["Sem resposta: considerei não."]
        }
        let answer = await withCheckedContinuation { c in confirmReply = c }
        timeout.cancel()
        brain?.setWatchdogPaused(false)
        if mode == .confirm { mode = .working }
        if permissions.mouseKeyboard, brain?.busy == true { takeover.arm() }
        return confirmReplyText(answer)
    }

    /// Botões Sim e Não do balão.
    func answerConfirm(_ yes: Bool) { answerConfirm(yes ? .yes(note: nil) : .no(note: nil)) }

    func answerConfirm(_ a: ConfirmAnswer) {
        guard a != .ignore else { return }
        confirmReply?.resume(returning: a)
        confirmReply = nil
        switch a {
        case .yes(nil): lines = ["Você disse sim."]
        case .yes(let n?): lines = ["Você disse sim, com ressalva: \(n)"]
        case .no(nil): lines = ["Você disse não."]
        case .no(let n?): lines = ["Você disse não: \(n)"]
        case .other(let t): lines = ["Você disse: \(t)"]
        case .ignore: break
        }
        if case .other(let t) = a { history.append("Você: \(t)") }
        mode = .working
    }

    // MARK: - Voz e texto

    /// "E aí, Siri, liga o Fox" (foxdive://ouvir): liga o modo conversa, sem desligar se já estiver ouvindo.
    func startVoice() {
        if conversation { balloon.show(); return }
        toggleVoice()
    }

    func toggleVoice() {
        if conversation { endConversation(); return }
        conversation = true
        touch()
        react(.listening)
        lastSpeech = Date()
        quickFails = 0
        hideTask?.cancel()
        if mode == .hidden || mode == .answer { mode = .listening; lines = [] }
        balloon.show()
        listen()
    }

    private func listen() {
        guard conversation else { return }
        heard = ""
        listenStarted = Date()
        // Relê o vocabulário a cada frase: uma edição do usuário vale já na próxima.
        vocabulary = Self.loadVocabulary()
        voice.hints = vocabulary.terms
        voice.start()
    }

    /// Troca de tarefa pela voz, depois de uma pequena espera.
    private func scheduleSwitch(_ t: String) {
        pendingSwitch?.task.cancel()
        lines = ["Vou trocar para: “\(t)”", "⌥ Espaço cancela e continuo a tarefa."]
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.switchGrace * 1_000_000_000))
            guard !Task.isCancelled, let self, let p = self.pendingSwitch else { return }
            self.pendingSwitch = nil
            if self.brain?.busy ?? false { self.interrupt(with: p.text) } else { self.request(p.text) }
        }
        pendingSwitch = (t, task)
        balloon.show()
    }

    /// Cancela a troca que estava esperando. Devolve true se havia uma.
    @discardableResult
    private func cancelSwitch() -> Bool {
        guard let p = pendingSwitch else { return false }
        p.task.cancel()
        pendingSwitch = nil
        return true
    }

    /// ⌥ Espaço: só desliga o microfone. A tarefa continua.
    func endConversation() {
        if cancelSwitch() { lines = ["Não troquei: continuo a tarefa."] }
        conversation = false
        heard = ""
        joiner = PhraseJoiner()
        voice.shutdown()
        if mode == .listening { hide() } else { balloon.show(); scheduleHide() }
    }

    private func voiceFinished(_ text: String) {
        heard = ""
        // Desligou o microfone no meio da frase: descarta o que foi ouvido.
        guard conversation || mode == .confirm else { return }
        // Frase pendurada ("E", "Volta lá pro Claude e") espera e vai junto com a próxima.
        if let joined = joiner.take(text, at: Date().timeIntervalSince1970) {
            act(onPhrase: joined)
        } else {
            lines = Array((lines + ["… \(text)"]).suffix(4))
            balloon.show()
        }
        afterPhrase(text)
    }

    private func act(onPhrase text: String) {
        if mode == .confirm {
            // Frase inteira: sim, não, sim com ressalva, ou outro pedido (que nunca vale como sim).
            answerConfirm(confirmAnswer(text))
        } else {
            switch voiceDecision(text, busy: brain?.busy ?? false) {
            case .request(let t):
                request(t)
            case .stop:
                cancelSwitch()
                stop(reason: "Parado.")
            case .interrupt(let t):
                // Já havia uma troca esperando: este pedaço é a continuação dela.
                scheduleSwitch(pendingSwitch.map { $0.text + " " + text } ?? t)
            case .endConversation: endConversation()
            case .ignore: break
            }
        }
    }

    private func afterPhrase(_ text: String) {
        guard conversation else { return }
        // Erros seguidos sem ouvir nada (microfone ocupado, por exemplo) encerram o modo conversa.
        quickFails = (text.isEmpty && Date().timeIntervalSince(listenStarted) < 1) ? quickFails + 1 : 0
        if quickFails >= 5 { endConversation(); show(error: "O microfone parou de responder."); return }
        if quickFails > 0 {
            // Falha rápida: espera um pouco antes de tentar de novo, para não girar em falso.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.listen()
            }
            return
        }
        if Date().timeIntervalSince(lastSpeech) > 120, !(brain?.busy ?? false) { endConversation(); return }
        // A próxima frase começa na hora: o microfone nunca desligou.
        listen()
    }

    func openInput() {
        if sleeping { react(.greet) }
        touch()
        hideTask?.cancel()
        draft = ""
        mode = .input
        balloon.show(focus: true)
    }

    func hide() {
        if mode == .input || mode == .answer || mode == .listening { mode = .hidden }
        if mode == .hidden { lastRequest = "" }
        balloon.hide()
    }

    private func show(error: String) {
        answer = error
        isError = true
        mode = .answer
        balloon.show()
        scheduleHide()
    }

    /// A resposta fica no bloquinho até o usuário fechar ou fazer outro pedido.
    private func scheduleHide() {
        hideTask?.cancel()
    }

    // MARK: - Permissões

    func save(_ p: Permissions) {
        let micChanged = p.microphone != shared.permissions.microphone
        defer { if micChanged { voice.microphoneChanged() } }
        permissions = p
        shared.permissions = p
        try? p.save(to: AppPaths.settings)
        if !(brain?.busy ?? false) { makeBrain() } else { restartWhenIdle = true }
    }

    func quit() {
        brain?.shutdown()
        server?.stop()
    }
}
