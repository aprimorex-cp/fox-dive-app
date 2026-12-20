import AppKit
import ApplicationServices
import MaosCore
import ScreenCaptureKit

/// Marca os eventos criados pelo app, para a detecção de "o usuário assumiu" ignorá-los.
let syntheticMarker: Int64 = 0x4D41_4F53

/// Executa as ferramentas "mãos" no Mac, depois de passar pelas regras.
final class Hands: @unchecked Sendable {
    let permissions: () -> Permissions
    let confirm: (String) async -> String
    let status: (String) -> Void
    var onStep: (() -> String?)?
    /// Anota uma lição no caderno e devolve a resposta para o Claude.
    var onRemember: ((String, String, String?) async -> HandsReply)?
    /// Lê um tópico da base de conhecimento.
    var onReadTopic: ((String) -> HandsReply)?
    /// Acrescenta uma regra ao vocabulário da voz.
    var onVocabulary: ((String, String) async -> HandsReply)?
    /// Motor de visão: serve a `screenshot` da memória quando o quadro mais recente é fresco.
    var motor: Motor?
    /// Uma referência foi guardada (nome e motivo): o app avisa o usuário no balão e no histórico.
    var onReferenceSaved: ((String, String) -> Void)?

    // Estado lido pelas chamadas (threads do canal) e escrito pela thread principal: sempre sob a trava.
    private let lock = NSLock()
    private var _stopped = false
    private var _mapping: ScreenMapping
    private var _elements: [Int: AXUIElement] = [:]
    private var _appIndex: [String: URL]?
    private var _hold = MouseHold()
    private var holdToken = 0
    private let clock = Date()
    /// Fim da última ação que mexe na tela (mouse, teclado, abrir ou fechar app), no relógio do motor.
    private var _lastActionEnd = Motor.clockNow()
    /// Escala da sessão de cada referência (referência ÷ tela). Só em memória; zerada quando o Fox dorme.
    private var _sessionScales: [String: Double] = [:]
    var stopped: Bool {
        get { lock.withLock { _stopped } }
        set {
            lock.withLock { _stopped = newValue }
            // Esc, mouse do usuário, "para" ou pedido novo: o botão segurado é solto na hora.
            if newValue { releaseHeld(reason: nil) }
        }
    }
    private var now: Double { Date().timeIntervalSince(clock) }
    var mapping: ScreenMapping {
        get { lock.withLock { _mapping } }
        set { lock.withLock { _mapping = newValue } }
    }
    private var elements: [Int: AXUIElement] {
        get { lock.withLock { _elements } }
        set { lock.withLock { _elements = newValue } }
    }
    private var appIndex: [String: URL]? {
        get { lock.withLock { _appIndex } }
        set { lock.withLock { _appIndex = newValue } }
    }
    private var lastActionEnd: Double {
        get { lock.withLock { _lastActionEnd } }
        set { lock.withLock { _lastActionEnd = newValue } }
    }
    var sessionScales: [String: Double] { lock.withLock { _sessionScales } }

    /// Grava (ou apaga, com `nil`) a escala da sessão de uma referência, numa volta só da trava.
    func setSessionScale(_ scale: Double?, for name: String) { lock.withLock { _sessionScales[name] = scale } }
    /// Esquece as escalas da sessão. Chamado quando o Fox dorme.
    func resetReferenceSession() { lock.withLock { _sessionScales = [:] } }

    init(permissions: @escaping () -> Permissions, confirm: @escaping (String) async -> String,
         status: @escaping (String) -> Void) {
        self.permissions = permissions
        self.confirm = confirm
        self.status = status
        let f = NSScreen.screens.first?.frame ?? .init(x: 0, y: 0, width: 1440, height: 900)
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        let (w, h) = ScreenMapping.imageSize(screenPixels: (Int(f.width * scale), Int(f.height * scale)))
        _mapping = ScreenMapping(imageWidth: w, imageHeight: h, screenWidth: f.width, screenHeight: f.height)
    }

    /// Checa de novo no meio de uma ação longa: o usuário pode ter assumido ou um app proibido pode ter vindo para a frente.
    func stillAllowed() throws {
        if stopped { throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.") }
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, permissions().forbiddenApps.contains(front) {
            throw Fail(description: "Ação interrompida: o app da frente (\(front)) é proibido.")
        }
    }

    func perform(tool: String, args: [String: Any]) async -> HandsReply {
        let started = Date()
        let clock = ContinuousClock.now
        let reply = await performUntimed(tool: tool, args: args)
        if Permissions.handsTools[tool] == .input || tool == "open_app" || tool == "quit_app" {
            lastActionEnd = Motor.clockNow()
        }
        let d = ContinuousClock.now - clock
        let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        Self.logTiming(tool: tool, at: started, seconds: seconds, isError: reply.isError)
        return reply
    }

    /// Acrescenta a linha de tempo ao registro. Qualquer falha aqui é ignorada: o registro nunca derruba a ferramenta.
    private static func logTiming(tool: String, at: Date, seconds: Double, isError: Bool) {
        timingQueue.async {
            let url = AppPaths.toolTimes
            let line = Data(ToolTiming.line(tool: tool, at: at, seconds: seconds, isError: isError).utf8)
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

    private static let timingQueue = DispatchQueue(label: "fox.tool-timing", qos: .utility)

    private func performUntimed(tool: String, args: [String: Any]) async -> HandsReply {
        let front = await MainActor.run { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        if let refusal = Policy.check(tool: tool, args: args, frontmostBundleId: front,
                                      permissions: permissions(), stopped: stopped) {
            return HandsReply(text: refusal, isError: true)
        }
        if lock.withLock({ _hold.expired(now: now) }) {
            releaseHeld(reason: "passou de 60 s")
        }
        if isHolding, !MouseHold.allowedWhileHeld.contains(tool) {
            releaseHeld(reason: nil)
            return HandsReply(text: "Com o botão apertado só dá para screenshot, zoom, changes, wait, wait_still, mouse_move e mouse_up. Soltei o botão onde ele estava; confira a tela.", isError: true)
        }
        if let budget = onStep?() {
            releaseHeld(reason: nil)
            return HandsReply(text: budget, isError: true)
        }
        do {
            return try await run(tool, args)
        } catch {
            // Erro com o botão apertado: solta na hora, para nada ficar preso.
            let wasHeld = isHolding
            releaseHeld(reason: nil)
            return HandsReply(text: "\(error)" + (wasHeld ? " Soltei o botão do mouse." : ""), isError: true)
        }
    }

    // MARK: - Botão segurado em etapas

    var isHolding: Bool { lock.withLock { _hold.isHeld } }

    /// Solta o botão, se estiver apertado. Chamado no fim da tarefa, em erro, ao parar e depois de 60 s.
    func releaseHeld(reason: String?) {
        let at: CGPoint? = lock.withLock {
            holdToken += 1
            return try? _hold.up()
        }
        guard let at else { return }
        post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: at, mouseButton: .left))
        lastActionEnd = Motor.clockNow()
        if let reason { status("Soltei o botão do mouse sozinho: \(reason).") }
    }

    private func mouseDown(at p: CGPoint) throws -> HandsReply {
        try lock.withLock { try _hold.down(at: p, now: now) }
        move(to: p)
        do { try stillAllowed() } catch { lock.withLock { _ = try? _hold.up() }; throw error }
        post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left))
        usleep(120_000)
        let token = lock.withLock { holdToken += 1; return holdToken }
        DispatchQueue.global().asyncAfter(deadline: .now() + MouseHold.maxSeconds + 0.5) { [weak self] in
            guard let self, self.lock.withLock({ self.holdToken == token }) else { return }
            self.releaseHeld(reason: "passou de 60 s")
        }
        return HandsReply(text: "Botão apertado. Leve com mouse_move, confira com screenshot ou zoom e solte com mouse_up (solto sozinho em 60 s).")
    }

    private func mouseMove(to p: CGPoint) throws -> HandsReply {
        let from = try lock.withLock { try _hold.move(to: p) }
        // O trajeto começa com passos de menos de 1 ponto: a página entende que é um arraste, não um clique.
        for q in MouseHold.path(from: from, to: p) {
            try stillAllowed()
            post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: q, mouseButton: .left))
            usleep(16_000)
        }
        usleep(100_000)
        return HandsReply(text: "Segurando em \(Int(p.x)),\(Int(p.y)) (pontos da tela). Confira antes de soltar.")
    }

    private func mouseUp(at p: CGPoint) throws -> HandsReply {
        guard isHolding else { throw Fail(description: "Nenhum botão apertado. Use mouse_down primeiro.") }
        let from = lock.withLock { _hold.position ?? p }
        if hypot(p.x - from.x, p.y - from.y) > 1 { _ = try mouseMove(to: p) }
        usleep(80_000)
        let at: CGPoint? = lock.withLock { holdToken += 1; return try? _hold.up() }
        post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: at ?? p, mouseButton: .left))
        usleep(150_000)
        return HandsReply(text: "Soltei. Confira se encaixou.")
    }

    struct Fail: Error, CustomStringConvertible { let description: String }

    func num(_ args: [String: Any], _ k: String) throws -> Double {
        if let d = args[k] as? Double { return d }
        if let i = args[k] as? Int { return Double(i) }
        if let n = args[k] as? NSNumber { return n.doubleValue }
        throw Fail(description: "Falta o número \"\(k)\".")
    }

    func text(_ args: [String: Any], _ k: String) throws -> String {
        guard let s = args[k] as? String, !s.isEmpty else { throw Fail(description: "Falta o texto \"\(k)\".") }
        return s
    }

    private func run(_ tool: String, _ a: [String: Any]) async throws -> HandsReply {
        switch tool {
        case "screenshot":
            // Marca antes de capturar: o que mudar durante a captura aparece no próximo changes (contar duas vezes
            // não faz mal; perder uma mudança faz).
            motor?.markLook()
            return try await screenshot()
        case "zoom":
            let rect = try ZoomRegion.screenRect(x: try num(a, "x"), y: try num(a, "y"),
                                                 width: try num(a, "width"), height: try num(a, "height"), mapping: mapping)
            // A lupa vê só um pedaço: não conta como olhada, senão esconderia mudanças no resto da tela.
            return try await zoom(rect)
        case "wait_still":
            return try await waitStill(timeout: max(0.5, min(10, (try? num(a, "timeout")) ?? 3)))
        case "changes": return try changes()
        case "ui_elements": return try uiElements()
        case "press": return try press(Int(try num(a, "id")))
        case "click":
            let p = try mapping.toScreen(x: try num(a, "x"), y: try num(a, "y"))
            let right = (a["button"] as? String) == "right"
            let count = (a["count"] as? Int) ?? 1
            try click(at: p, right: right, count: max(1, min(2, count)))
            return HandsReply(text: "Cliquei em \(Int(p.x)),\(Int(p.y)) (pontos da tela).")
        case "type":
            try typeText(try text(a, "text"))
            return HandsReply(text: "Digitado.")
        case "key":
            let seq = try KeyCombo.parseSequence(try text(a, "combo"))
            settleFocus()
            for k in seq {
                try stillAllowed()
                pressKey(k)
            }
            return HandsReply(text: seq.count == 1 ? "Tecla enviada." : "\(seq.count) teclas enviadas.")
        case "scroll":
            if a["x"] != nil, a["y"] != nil {
                move(to: try mapping.toScreen(x: try num(a, "x"), y: try num(a, "y")))
            }
            try stillAllowed()
            scroll(dy: Int32(max(-50, min(50, try num(a, "dy")))))
            return HandsReply(text: "Rolado.")
        case "drag":
            let p1 = try mapping.toScreen(x: try num(a, "x1"), y: try num(a, "y1"))
            let p2 = try mapping.toScreen(x: try num(a, "x2"), y: try num(a, "y2"))
            try drag(from: p1, to: p2)
            return HandsReply(text: "Arrastado.")
        case "mouse_down":
            return try mouseDown(at: try mapping.toScreen(x: try num(a, "x"), y: try num(a, "y")))
        case "mouse_move":
            return try mouseMove(to: try mapping.toScreen(x: try num(a, "x"), y: try num(a, "y")))
        case "mouse_up":
            return try mouseUp(at: try mapping.toScreen(x: try num(a, "x"), y: try num(a, "y")))
        case "drag_many":
            let moves = try DragList.parse(a["moves"])
            for (i, m) in moves.enumerated() {
                let p1 = try mapping.toScreen(x: m.x1, y: m.y1)
                let p2 = try mapping.toScreen(x: m.x2, y: m.y2)
                do { try drag(from: p1, to: p2) } catch {
                    return HandsReply(text: "Fiz \(i) de \(moves.count) arrastes e parei: \(error)", isError: true)
                }
                usleep(250_000)  // a página assenta a peça (encaixe, animação) antes do próximo
            }
            return HandsReply(text: "\(moves.count) arrastes feitos. Confira a tela.")
        case "open_app": return try await openApp(try text(a, "name"))
        case "quit_app": return try await quitApp(try text(a, "name"))
        case "apps": return await apps()
        case "wait":
            let s = max(0.1, min(5, (try? num(a, "seconds")) ?? 1))
            try await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
            return HandsReply(text: "Esperei \(s) s.")
        case "remember":
            guard let r = onRemember else { throw Fail(description: "A base de conhecimento não está disponível.") }
            return await r(try text(a, "lesson"), try text(a, "topic"), a["when"] as? String)
        case "read_topic":
            guard let r = onReadTopic else { throw Fail(description: "A base de conhecimento não está disponível.") }
            return r(try text(a, "topic"))
        case "add_voice_correction":
            guard let v = onVocabulary else { throw Fail(description: "O vocabulário não está disponível.") }
            return await v((a["wrong"] as? String) ?? "", try text(a, "right"))
        case "confirm":
            return HandsReply(text: await confirm(try text(a, "question")))
        case "ref_guardar", "ref_lista", "ref_localizar", "ref_achar", "ref_diferencas", "ref_apagar", "alinhar":
            return try await reference(tool, a)
        default:
            throw Fail(description: "Ferramenta desconhecida: \(tool).")
        }
    }

    // MARK: - Tela

    /// Lupa: um pedaço da tela em resolução cheia (até 1280 pixels no lado maior). Não muda `mapping`.
    private func zoom(_ rect: CGRect) async throws -> HandsReply {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw Fail(description: "Não encontrei a tela principal.")
        }
        let me = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        let scale = Double(filter.pointPixelScale)
        let (w, h) = ScreenMapping.imageSize(screenPixels: (Int(rect.width * scale), Int(rect.height * scale)))
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = w
        config.height = h
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let jpeg = jpegData(image) else { throw Fail(description: "Não consegui gerar a foto da lupa.") }
        let px = Double(mapping.imageWidth) / mapping.screenWidth
        let ox = rect.minX * px, oy = rect.minY * px
        let k = rect.width * px / Double(image.width)
        let note = String(format: "Lupa: %d×%d pixels. Para clicar ou arrastar, converta: x = %.0f + x_lupa × %.3f; y = %.0f + y_lupa × %.3f (pixels da última screenshot).",
                          image.width, image.height, ox, k, oy, k)
        return HandsReply(text: note, imageJPEGBase64: jpeg.base64EncodedString())
    }

    private func screenshot() async throws -> HandsReply {
        let image = try await captureDisplay(cursor: true, motorFastPath: true)
        guard let jpeg = jpegData(image) else { throw Fail(description: "Não consegui gerar a foto.") }
        return HandsReply(text: "Foto da tela: \(image.width)×\(image.height) pixels.", imageJPEGBase64: jpeg.base64EncodedString())
    }

    /// Captura para as referências: tela inteira nos pixels da screenshot, sempre direta e sem o cursor
    /// (os quadros do motor trazem o cursor). Atualiza `mapping`. Não marca olhada: quem marca é a `screenshot`.
    func captureScreenImage() async throws -> CGImage {
        try await captureDisplay(cursor: false, motorFastPath: false, hideForbiddenApps: true)
    }

    /// Captura a tela principal nos pixels da screenshot e atualiza `mapping`.
    /// Com `motorFastPath`, serve o quadro fresco do motor quando há um.
    /// Com `hideForbiddenApps` (as referências), as janelas dos apps proibidos não entram na imagem, nem atrás de outra.
    private func captureDisplay(cursor: Bool, motorFastPath: Bool, hideForbiddenApps: Bool = false) async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            Permits.openScreenRecording()
            throw Fail(description: "Falta a permissão de Gravação de Tela para o Fox Dive. Abri os Ajustes; peça para o usuário ligar e tentar de novo.")
        }
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw Fail(description: "Não encontrei a tela principal.")
        }
        let hidden: Set<String> = hideForbiddenApps
            ? Policy.referenceCaptureExclusions(running: content.applications.map(\.bundleIdentifier),
                                                ownBundleId: Bundle.main.bundleIdentifier, permissions: permissions())
            : Set([Bundle.main.bundleIdentifier].compactMap { $0 })
        let excluded = content.applications.filter { hidden.contains($0.bundleIdentifier) }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let pointsW = Double(display.width), pointsH = Double(display.height)
        let scale = Double(filter.pointPixelScale)
        let (w, h) = ScreenMapping.imageSize(screenPixels: (Int(pointsW * scale), Int(pointsH * scale)))
        // Motor ligado com um quadro fresco do mesmo tamanho: serve da memória, sem esperar a captura.
        if motorFastPath, let image = motor?.freshFrame(lastActionEnd: lastActionEnd, expected: (w, h)) {
            mapping = ScreenMapping(imageWidth: image.width, imageHeight: image.height, screenWidth: pointsW, screenHeight: pointsH)
            return image
        }
        let config = SCStreamConfiguration()
        config.width = w
        config.height = h
        config.showsCursor = cursor
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        mapping = ScreenMapping(imageWidth: image.width, imageHeight: image.height, screenWidth: pointsW, screenHeight: pointsH)
        return image
    }

    /// Espera a tela parar de mudar pelo motor de visão. Com o motor parado, espera até 1 s, como uma wait curta.
    /// Esc ou o mouse do usuário no meio: volta na hora com o aviso de que ele assumiu.
    private func waitStill(timeout: Double) async throws -> HandsReply {
        let start = Motor.clockNow()
        let userTookOver = Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.")
        if let motor, let r = await motor.waitStill(quiet: 0.4, timeout: timeout, stopped: { self.stopped }) {
            if stopped { throw userTookOver }
            return HandsReply(text: String(format: r.still ? "A tela parou depois de %.1f s (um detalhe pequeno ainda pode estar mudando)." : "A tela ainda mudava depois de %.1f s.", r.waited))
        }
        let limit = min(timeout, 1)
        while !stopped, Motor.clockNow() - start < limit {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        if stopped { throw userTookOver }
        return HandsReply(text: String(format: "Motor de visão parado: esperei %.1f s.", Motor.clockNow() - start))
    }

    /// Só o pedaço da tela que mudou desde a última olhada, em pixels da última screenshot.
    private func changes() throws -> HandsReply {
        let m = mapping
        guard let c = motor?.changesSinceLook(expected: (m.imageWidth, m.imageHeight)) else {
            return HandsReply(text: "Motor de visão parado: use screenshot.")
        }
        guard let r = c.rect else { return HandsReply(text: "Nada mudou desde a sua última olhada (mudanças muito pequenas podem não aparecer).") }
        if r.width * r.height * 2 > m.imageWidth * m.imageHeight {
            return HandsReply(text: "Mudou quase toda a tela: use screenshot.")
        }
        // A olhada já foi marcada pelo motor, na mesma trava que leu as mudanças.
        guard let crop = c.crop, let jpeg = jpegData(crop) else { throw Fail(description: "Não consegui gerar o recorte.") }
        return HandsReply(text: "Mudou \(r.x),\(r.y) \(r.width)×\(r.height) (pixels da última screenshot).",
                          imageJPEGBase64: jpeg.base64EncodedString())
    }

    /// JPEG da imagem. As fotos para o Claude usam 0,7; as referências guardadas, 0,92.
    func jpegData(_ image: CGImage, quality: Double = 0.7) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    // MARK: - Acessibilidade

    private static let clickable: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXTextArea",
        "AXSearchField", "AXLink", "AXMenuItem", "AXComboBox", "AXSlider", "AXDisclosureTriangle", "AXTab",
        "AXCell", "AXRow", "AXIncrementor", "AXSecureTextField",
    ]

    private func attr<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
        return v as? T
    }

    private func frame(_ e: AXUIElement) -> CGRect? {
        guard let pv: AXValue = attr(e, kAXPositionAttribute), let sv: AXValue = attr(e, kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv, .cgPoint, &p)
        AXValueGetValue(sv, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }

    private func uiElements() throws -> HandsReply {
        guard Permits.accessibility(prompt: true) else {
            throw Fail(description: "Falta a permissão de Acessibilidade para o Fox Dive. Abri os Ajustes; peça para o usuário ligar e tentar de novo.")
        }
        guard let app = NSWorkspace.shared.frontmostApplication else { throw Fail(description: "Nenhum app na frente.") }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let start: AXUIElement = attr(root, kAXFocusedWindowAttribute) ?? root
        elements = [:]
        var lines: [String] = []
        var queue: [(AXUIElement, Int)] = [(start, 0)]
        let sx = Double(mapping.imageWidth) / mapping.screenWidth, sy = Double(mapping.imageHeight) / mapping.screenHeight
        while !queue.isEmpty, elements.count < 150 {
            let (e, depth) = queue.removeFirst()
            let role: String = attr(e, kAXRoleAttribute) ?? ""
            if Self.clickable.contains(role), let f = frame(e), f.width > 0, f.height > 0 {
                let title = [attr(e, kAXTitleAttribute) as String?, attr(e, kAXDescriptionAttribute) as String?,
                             attr(e, kAXValueAttribute) as String?, attr(e, kAXHelpAttribute) as String?]
                    .compactMap { $0 }.first { !$0.isEmpty } ?? ""
                let id = elements.count + 1
                elements[id] = e
                let cx = Int((f.midX * sx).rounded()), cy = Int((f.midY * sy).rounded())
                lines.append("\(id) | \(role.dropFirst(2)) | \(title.prefix(60)) | \(cx),\(cy)")
            }
            if depth < 25, let kids: [AXUIElement] = attr(e, kAXChildrenAttribute) {
                queue += kids.map { ($0, depth + 1) }
            }
        }
        let header = "\(app.localizedName ?? "App"): \(lines.count) elementos (id | papel | título | centro em pixels da screenshot)"
        return HandsReply(text: ([header] + lines).joined(separator: "\n"))
    }

    private func press(_ id: Int) throws -> HandsReply {
        guard let e = elements[id] else { throw Fail(description: "Elemento não existe mais; chame ui_elements de novo.") }
        if AXUIElementPerformAction(e, kAXPressAction as CFString) == .success { return HandsReply(text: "Acionado.") }
        guard let f = frame(e) else { throw Fail(description: "Não consegui acionar o elemento.") }
        try click(at: CGPoint(x: f.midX, y: f.midY), right: false, count: 1)
        return HandsReply(text: "Cliquei no centro do elemento.")
    }

    // MARK: - Mouse e teclado

    private func post(_ e: CGEvent?) {
        guard let e else { return }
        e.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
        e.post(tap: .cghidEventTap)
    }

    private func move(to p: CGPoint) {
        post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left))
        usleep(30_000)
    }

    private func click(at p: CGPoint, right: Bool, count: Int) throws {
        move(to: p)
        try stillAllowed()
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) =
            right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        for n in 1...count {
            for type in [down, up] {
                let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                post(e)
            }
            usleep(40_000)
        }
        lastClick = Date()
    }

    /// Arraste como de uma pessoa: segura a peça antes de mover, anda em etapas e para antes de soltar.
    /// Páginas que desenham num quadro só (jogos, quebra-cabeças) ignoram um arraste instantâneo.
    func drag(from a: CGPoint, to b: CGPoint) throws {
        move(to: a)
        try stillAllowed()
        post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: a, mouseButton: .left))
        usleep(120_000)
        // Um empurrãozinho de 3 pontos: a página percebe que é um arraste, não um clique.
        for d in [1.0, 2.0, 3.0] {
            let len = max(1, hypot(b.x - a.x, b.y - a.y))
            let p = CGPoint(x: a.x + (b.x - a.x) / len * d, y: a.y + (b.y - a.y) / len * d)
            post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: p, mouseButton: .left))
            usleep(20_000)
        }
        for i in 1...30 {
            if (try? stillAllowed()) == nil {
                post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: a, mouseButton: .left))
                try stillAllowed()
            }
            let t = Double(i) / 30
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: p, mouseButton: .left))
            usleep(16_000)
        }
        usleep(100_000)
        post(CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: b, mouseButton: .left))
        usleep(60_000)
    }

    private func scroll(dy: Int32) {
        post(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -dy, wheel2: 0, wheel3: 0))
    }

    /// Fonte própria para o teclado: sem ela, o primeiro evento logo depois de um clique
    /// às vezes se perde, e os eventos herdam modificadores apertados no momento.
    private let keySource = CGEventSource(stateID: .privateState)
    private var lastClick = Date.distantPast

    /// Depois de um clique, o app ainda está trocando o foco: espera ele assentar antes de digitar.
    private func settleFocus() {
        let since = Date().timeIntervalSince(lastClick)
        if since < 0.25 { usleep(useconds_t((0.25 - since) * 1_000_000)) }
    }

    private func pressKey(_ k: KeyCombo) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: keySource, virtualKey: k.keyCode, keyDown: down)
            e?.flags = CGEventFlags(rawValue: k.flags)
            post(e)
        }
        usleep(25_000)
    }

    private func typeText(_ s: String) throws {
        settleFocus()
        for step in typingPlan(s) {
            try stillAllowed()
            switch step {
            case .key(let code):
                pressKey(KeyCombo(keyCode: code, flags: 0))
            case .text(let units):
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: keySource, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    e?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    post(e)
                }
                usleep(8_000)
            }
        }
    }

    // MARK: - Apps

    private func findApp(_ name: String) -> URL? {
        let fm = FileManager.default
        if appIndex == nil {
            var idx: [String: URL] = [:]
            let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                        "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
            for d in dirs {
                for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") {
                    let url = URL(fileURLWithPath: d).appendingPathComponent(f)
                    idx[String(f.dropLast(4)).lowercased()] = url
                    var display = fm.displayName(atPath: url.path)
                    if display.hasSuffix(".app") { display.removeLast(4) }
                    idx[display.lowercased()] = url
                }
            }
            appIndex = idx
        }
        var n = name.lowercased().trimmingCharacters(in: .whitespaces)
        if n.hasSuffix(".app") { n.removeLast(4) }
        if let url = appIndex?[n] { return url }
        if name.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
        return appIndex?.first { $0.key.hasPrefix(n) }?.value
    }

    private func openApp(_ name: String) async throws -> HandsReply {
        let ws = NSWorkspace.shared
        if Policy.isWebURL(name), let url = URL(string: name) {
            ws.open(url)
            return HandsReply(text: "Abri \(name) no navegador.")
        }
        if name.contains("://") || name.lowercased().hasPrefix("file:") {
            throw Fail(description: "Ação recusada: só abro endereços http ou https.")
        }
        if name.hasPrefix("/") || name.hasPrefix("~") {
            let url = URL(fileURLWithPath: (name as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath()
            let path = url.path
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { throw Fail(description: "Não existe: \(path)") }
            let bundleId = path.lowercased().hasSuffix(".app") ? Bundle(url: url)?.bundleIdentifier : nil
            let opener = ws.urlForApplication(toOpen: url).flatMap { Bundle(url: $0)?.bundleIdentifier }
            let info = PathInfo(isDirectory: isDir.boolValue && bundleId == nil, appBundleId: bundleId,
                                isExecutable: !isDir.boolValue && FileManager.default.isExecutableFile(atPath: path),
                                opensWithBundleId: isDir.boolValue ? nil : opener)
            if path.lowercased().hasSuffix(".app"), bundleId == nil {
                throw Fail(description: "Ação recusada: não reconheci o app em \(path).")
            }
            if let refusal = Policy.openPathRefusal(path: path, info: info, permissions: permissions()) {
                throw Fail(description: refusal)
            }
            ws.open(url)
            return HandsReply(text: "Abri \(path).")
        }
        guard let url = findApp(name) else { throw Fail(description: "Não encontrei o app \"\(name)\". Use apps para ver os abertos.") }
        if let id = Bundle(url: url)?.bundleIdentifier, permissions().forbiddenApps.contains(id) {
            throw Fail(description: "Ação recusada: abrir \(name) é proibido.")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let app = try await ws.openApplication(at: url, configuration: config)
        try await Task.sleep(nanoseconds: 600_000_000)
        return HandsReply(text: "\(app.localizedName ?? name) aberto e na frente.")
    }

    private func running(_ name: String) -> NSRunningApplication? {
        var n = name.lowercased().trimmingCharacters(in: .whitespaces)
        if n.hasSuffix(".app") { n.removeLast(4) }
        let apps = NSWorkspace.shared.runningApplications
        if let hit = apps.first(where: { $0.localizedName?.lowercased() == n || $0.bundleIdentifier?.lowercased() == n }) {
            return hit
        }
        // Nome em outro idioma ("Notes" × "Notas"): acha o app instalado e compara pelo id.
        if let url = findApp(name), let id = Bundle(url: url)?.bundleIdentifier {
            return apps.first { $0.bundleIdentifier == id }
        }
        return apps.first { ($0.bundleURL?.deletingPathExtension().lastPathComponent.lowercased()) == n }
    }

    private func quitApp(_ name: String) async throws -> HandsReply {
        guard let app = running(name) else { throw Fail(description: "\"\(name)\" não está aberto.") }
        guard app.terminate() else { throw Fail(description: "\(name) não aceitou fechar.") }
        return HandsReply(text: "Pedi para \(app.localizedName ?? name) fechar.")
    }

    private func apps() async -> HandsReply {
        let ws = NSWorkspace.shared
        let front = ws.frontmostApplication?.bundleIdentifier
        let list = ws.runningApplications.filter { $0.activationPolicy == .regular }.map {
            ($0.bundleIdentifier == front ? "* " : "  ") + ($0.localizedName ?? "?") + " (\($0.bundleIdentifier ?? "-"))"
        }
        return HandsReply(text: "Apps abertos (* = na frente):\n" + list.joined(separator: "\n"))
    }
}
