import AppKit
import Combine
import SwiftUI

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Janela que vai para qualquer área (inclusive apps em tela cheia) e não rouba o foco ao aparecer.
@MainActor
private func floatingPanel(_ size: NSSize) -> KeyPanel {
    let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                     styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    p.level = .screenSaver
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    p.hidesOnDeactivate = false
    return p
}

/// O bichinho (arrastável) e o balão de fala dele.
@MainActor
final class Balloon {
    /// Tamanho do corpo do bichinho.
    static let petSize = NSSize(width: 100, height: 100)
    /// A janela do bichinho é mais alta que ele: o espaço de cima é por onde os emojis sobem.
    static let windowSize = NSSize(width: 140, height: 240)
    let pet: KeyPanel
    let bubble: KeyPanel
    private let bubbleHost: NSHostingController<AnyView>
    private weak var controller: Controller?
    private var watch: AnyCancellable?
    private var dragOffset: CGPoint?

    init(controller: Controller) {
        self.controller = controller
        pet = floatingPanel(Self.windowSize)
        bubble = floatingPanel(NSSize(width: 400, height: 120))
        let petHost = NSHostingView(rootView: AnyView(PetView(balloon: nil).environmentObject(controller)))
        // Dica pelo AppKit, e não pelo .help do SwiftUI: no macOS 27 a dica do SwiftUI
        // derrubou o app ao passar o mouse (falha dentro do SwiftUI, 16/12/2026).
        petHost.toolTip = "Clique para pedir algo · arraste para mudar de lugar · ⌥ Espaço para falar"
        pet.contentView = petHost
        bubbleHost = NSHostingController(rootView: AnyView(BubbleView().environmentObject(controller)))
        bubbleHost.sizingOptions = []
        bubble.contentViewController = bubbleHost
        petHost.rootView = AnyView(PetView(balloon: self).environmentObject(controller))
        pet.setFrameOrigin(savedOrigin())
        pet.orderFrontRegardless()
        // Depois de cada mudança de estado, mede o balão pelo conteúdo e o reposiciona.
        watch = controller.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.layout() } }
        }
    }

    func show(focus: Bool = false) {
        pet.orderFrontRegardless()
        layout()
        guard controller?.mode != .hidden else { return }
        if focus {
            NSApp.activate(ignoringOtherApps: true)
            bubble.makeKeyAndOrderFront(nil)
        } else {
            bubble.orderFrontRegardless()
        }
    }

    /// O bichinho fica; o balão some.
    func hide() { layout() }

    func place() { layout() }

    /// Onde fica o corpo do bichinho, em coordenadas da tela (embaixo e no meio da janela dele).
    private var body: NSRect {
        let f = pet.frame
        return NSRect(x: f.midX - Self.petSize.width / 2, y: f.minY, width: Self.petSize.width, height: Self.petSize.height)
    }

    private func layout() {
        guard let c = controller else { return }
        pet.orderFrontRegardless()
        if c.mode == .hidden {
            bubble.orderOut(nil)
            return
        }
        let fit = bubbleHost.sizeThatFits(in: NSSize(width: 440, height: 2000))
        let size = NSSize(width: max(120, ceil(fit.width)), height: max(60, ceil(fit.height)))
        let screen = (pet.screen ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let b = body
        // Ao lado esquerdo do bichinho, com a pontinha apontando para ele; sem espaço, do lado direito.
        // Ao lado (e não em cima) para não esconder os emojis que sobem dele.
        var x = b.minX - size.width + 10
        let onRight = x < screen.minX + 4
        if onRight { x = b.maxX - 10 }
        var y = b.minY + 6
        x = min(max(x, screen.minX + 4), screen.maxX - size.width - 4)
        y = min(max(y, screen.minY + 4), screen.maxY - size.height - 4)
        if c.bubbleOnRight != onRight { c.bubbleOnRight = onRight }
        bubble.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        if !bubble.isVisible { bubble.orderFrontRegardless() }
    }

    // MARK: Arrastar

    func dragChanged() {
        let m = NSEvent.mouseLocation
        if dragOffset == nil { dragOffset = CGPoint(x: m.x - pet.frame.minX, y: m.y - pet.frame.minY) }
        guard let o = dragOffset else { return }
        pet.setFrameOrigin(CGPoint(x: m.x - o.x, y: m.y - o.y))
        layout()
    }

    func dragEnded() {
        dragOffset = nil
        UserDefaults.standard.set([pet.frame.minX, pet.frame.minY], forKey: "petOrigin")
    }

    private func savedOrigin() -> CGPoint {
        let f = NSScreen.screens.first?.visibleFrame ?? .zero
        let w = Self.windowSize
        if let a = UserDefaults.standard.array(forKey: "petOrigin") as? [Double], a.count == 2,
           NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -40, dy: -40).contains(CGPoint(x: a[0] + w.width / 2, y: a[1] + 50)) }) {
            return CGPoint(x: a[0], y: a[1])
        }
        return CGPoint(x: f.maxX - w.width - 4, y: f.minY + 16)
    }
}

// MARK: - Bichinho e balão

struct PetView: View {
    @EnvironmentObject var c: Controller
    let balloon: Balloon?

    var body: some View {
        ZStack(alignment: .bottom) {
            Particles(items: c.particles)
                .frame(width: Balloon.windowSize.width, height: Balloon.windowSize.height)
                .allowsHitTesting(false)
            Pet(mood: mood)
                .frame(width: Balloon.petSize.width, height: Balloon.petSize.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .onChanged { _ in balloon?.dragChanged() }
                        .onEnded { _ in balloon?.dragEnded() }
                )
                .onTapGesture { c.mode == .hidden ? c.openInput() : c.hide() }
        }
        .frame(width: Balloon.windowSize.width, height: Balloon.windowSize.height, alignment: .bottom)
    }

    var mood: Pet.Mood {
        switch c.mode {
        case .hidden: return c.conversation ? .listening : (c.sleeping ? .sleeping : .idle)
        case .input: return .attentive
        case .listening: return .listening
        case .working: return .typing
        case .confirm: return .asking
        case .answer: return c.isError ? .sad : .happy
        }
    }
}

/// Um emoji que sai do bichinho e sobe até sumir.
struct Particle: Identifiable, Equatable {
    let id = UUID()
    let emoji: String
    let born: Date
    /// Para onde ele deriva de lado, em pontos.
    let drift: Double
    let size: Double
    static let lifetime = 2.4
}

/// Emojis subindo, girando de leve e sumindo. Só anima enquanto há algum na tela.
struct Particles: View {
    let items: [Particle]

    var body: some View {
        if items.isEmpty {
            Color.clear
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                Canvas { ctx, size in
                    let now = tl.date
                    for p in items {
                        let age = now.timeIntervalSince(p.born)
                        guard age >= 0, age < Particle.lifetime else { continue }
                        let k = age / Particle.lifetime
                        // Sai da cabeça, sobe desacelerando e balança de um lado para o outro.
                        let rise = (1 - pow(1 - k, 2)) * (size.height - 110)
                        let x = size.width / 2 + p.drift * k + sin(age * 5 + p.drift) * 6
                        let y = size.height - 70 - rise
                        // Cresce rápido ao nascer e some no fim.
                        let pop = min(1, age / 0.18)
                        let scale = (0.5 + 0.5 * pop) * (1 + 0.15 * sin(age * 8) * (1 - k))
                        let alpha = k < 0.7 ? 1 : max(0, 1 - (k - 0.7) / 0.3)
                        var c = ctx
                        c.opacity = alpha
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .degrees(sin(age * 3 + p.drift) * 12))
                        c.scaleBy(x: scale, y: scale)
                        c.draw(Text(p.emoji).font(.system(size: p.size)), at: .zero)
                    }
                }
            }
        }
    }
}

/// Pontinha do balão de fala, apontando para o lado do bichinho.
struct Tail: Shape {
    var pointsRight: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        if pointsRight {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.midY + r.height * 0.2))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        } else {
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.2))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        }
        p.closeSubpath()
        return p
    }
}

struct BubbleView: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if c.bubbleOnRight { tail }
            Card()
            if !c.bubbleOnRight { tail }
        }
        .padding(EdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 12))
        .fixedSize()
    }

    var tail: some View {
        let right = !c.bubbleOnRight
        return Tail(pointsRight: right).fill(.regularMaterial)
            .overlay(Tail(pointsRight: right).stroke(.orange.opacity(0.45), lineWidth: 1))
            .frame(width: 14, height: 22)
            .offset(x: right ? -1 : 1)
            .padding(.bottom, 28)
    }
}

struct Card: View {
    @EnvironmentObject var c: Controller
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Spacer()
                if c.mode == .working {
                    Button { c.stop(reason: "Parado.") } label: { Image(systemName: "stop.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Parar (Esc)")
                }
                if c.mode == .answer {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(c.answer, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Copiar resposta")
                }
                Button { c.hide() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Fechar o bloquinho")
            }
            if !c.lastRequest.isEmpty, c.mode != .input {
                Text("“\(c.lastRequest)”").font(.system(size: 12)).italic().foregroundStyle(.secondary).lineLimit(2)
            }
            content
            if c.conversation {
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill").foregroundStyle(.orange)
                    Text(c.heard.isEmpty ? "Ouvindo… (⌥ Espaço ou \"tchau\" para desligar)" : c.heard)
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.orange.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    var answerText: some View {
        Text(c.answer)
            .font(.system(size: 13))
            .foregroundStyle(c.isError ? .red : .primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    var title: String {
        switch c.mode {
        case .input: return "Pedido"
        case .listening: return "Ouvindo"
        case .working: return "Trabalhando"
        case .confirm: return "Posso?"
        case .answer: return c.isError ? "Deu problema" : "Resposta"
        case .hidden: return ""
        }
    }

    @ViewBuilder var content: some View {
        switch c.mode {
        case .input:
            TextField("Peça algo ao Claude…", text: $c.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...5)
                .focused($typing)
                .onSubmit { c.request(c.draft) }
                .onExitCommand { c.hide() }
                .onAppear { typing = true }
        case .confirm:
            Text(c.question).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Não") { c.answerConfirm(false) }.keyboardShortcut(.cancelAction)
                Button("Sim") { c.answerConfirm(true) }.keyboardShortcut(.defaultAction)
            }
        case .answer:
            // Respostas longas rolam numa caixa de altura fixa; curtas ficam do tamanho do texto.
            if c.answer.count > 500 || c.answer.filter({ $0 == "\n" }).count > 12 {
                ScrollView { answerText }.frame(height: 320)
            } else {
                answerText
            }
        case .working, .listening:
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(c.lines.enumerated()), id: \.offset) { i, l in
                    Text(l).font(.system(size: 12))
                        .foregroundStyle(i == c.lines.count - 1 ? .primary : .secondary)
                }
            }
        case .hidden:
            EmptyView()
        }
    }
}

// MARK: - O bichinho

/// Bichinho desenhado em SwiftUI: uma bolinha laranja com orelhas, olhos e um notebook.
struct Pet: View {
    enum Mood { case idle, sleeping, attentive, listening, typing, asking, happy, sad }
    let mood: Mood

    var body: some View {
        // Parado, poucos quadros (economiza bateria); em ação, animação fluida.
        TimelineView(.periodic(from: .now, by: (mood == .idle || mood == .sleeping) ? 1.0 / 3 : 1.0 / 20)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in draw(&ctx, size, t) }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let w = size.width, h = size.height
        let orange = Color(red: 0.95, green: 0.52, blue: 0.22)
        let dark = Color(red: 0.18, green: 0.13, blue: 0.11)
        let sleeping = mood == .sleeping
        // Respiração e pulinhos conforme o humor.
        let bob: Double = {
            switch mood {
            case .idle, .sleeping: return 0
            case .typing: return abs(sin(t * 9)) * -2.5
            case .happy: return abs(sin(t * 4)) * -5
            case .listening: return sin(t * 3) * 2
            default: return sin(t * 2) * 1.5
            }
        }()
        let cx = w / 2, bodyW = w * 0.62, bodyH = h * 0.56
        let bodyY = h * 0.30 + bob
        let body = CGRect(x: cx - bodyW / 2, y: bodyY, width: bodyW, height: bodyH)

        // Sombra no chão.
        ctx.fill(Path(ellipseIn: CGRect(x: cx - bodyW * 0.45, y: h * 0.9, width: bodyW * 0.9, height: h * 0.07)),
                 with: .color(.black.opacity(0.18)))

        // Orelhas: em pé ouvindo, caídas tristes.
        let earLift: Double = mood == .listening ? -6 + sin(t * 6) * 1.5 : (mood == .sad ? 6 : 0)
        for side in [-1.0, 1.0] {
            var ear = Path()
            let bx = cx + side * bodyW * 0.28
            ear.move(to: CGPoint(x: bx - 9, y: bodyY + 8))
            ear.addLine(to: CGPoint(x: bx + side * 6, y: bodyY - 14 + earLift))
            ear.addLine(to: CGPoint(x: bx + 9, y: bodyY + 6))
            ear.closeSubpath()
            ctx.fill(ear, with: .color(orange))
        }

        // Corpo.
        ctx.fill(Path(roundedRect: body, cornerRadius: bodyW * 0.42), with: .color(orange))
        ctx.fill(Path(ellipseIn: body.insetBy(dx: bodyW * 0.22, dy: bodyH * 0.28).offsetBy(dx: 0, dy: bodyH * 0.12)),
                 with: .color(.white.opacity(0.22)))

        // Olhos: piscam; olham para baixo digitando; fechados dormindo.
        let blink = t.truncatingRemainder(dividingBy: 4.2) < 0.13
        let eyeY = bodyY + bodyH * (mood == .typing ? 0.40 : 0.34)
        for side in [-1.0, 1.0] {
            let ex = cx + side * bodyW * 0.18
            if sleeping {
                var lid = Path()
                lid.move(to: CGPoint(x: ex - 5, y: eyeY))
                lid.addQuadCurve(to: CGPoint(x: ex + 5, y: eyeY), control: CGPoint(x: ex, y: eyeY + 4))
                ctx.stroke(lid, with: .color(dark), lineWidth: 2)
            } else if mood == .happy {
                var arc = Path()
                arc.move(to: CGPoint(x: ex - 5, y: eyeY + 2))
                arc.addQuadCurve(to: CGPoint(x: ex + 5, y: eyeY + 2), control: CGPoint(x: ex, y: eyeY - 5))
                ctx.stroke(arc, with: .color(dark), lineWidth: 2.4)
            } else {
                let eh: Double = blink ? 1.5 : 9
                ctx.fill(Path(ellipseIn: CGRect(x: ex - 4, y: eyeY - eh / 2, width: 8, height: eh)), with: .color(dark))
                if !blink {
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - 1, y: eyeY - 3, width: 3, height: 3)), with: .color(.white))
                }
            }
        }

        // Boca.
        let my = bodyY + bodyH * 0.56
        var mouth = Path()
        switch mood {
        case .happy:
            mouth.move(to: CGPoint(x: cx - 7, y: my))
            mouth.addQuadCurve(to: CGPoint(x: cx + 7, y: my), control: CGPoint(x: cx, y: my + 8))
        case .sad:
            mouth.move(to: CGPoint(x: cx - 6, y: my + 4))
            mouth.addQuadCurve(to: CGPoint(x: cx + 6, y: my + 4), control: CGPoint(x: cx, y: my - 3))
        case .asking, .listening:
            mouth.addEllipse(in: CGRect(x: cx - 3, y: my, width: 6, height: 6))
        default:
            mouth.move(to: CGPoint(x: cx - 4, y: my + 1))
            mouth.addQuadCurve(to: CGPoint(x: cx + 4, y: my + 1), control: CGPoint(x: cx, y: my + 4))
        }
        ctx.stroke(mouth, with: .color(dark), lineWidth: 2)

        // Notebook e mãozinhas digitando.
        if mood == .typing || mood == .attentive {
            let lap = CGRect(x: cx - bodyW * 0.42, y: bodyY + bodyH * 0.68, width: bodyW * 0.84, height: bodyH * 0.30)
            ctx.fill(Path(roundedRect: lap, cornerRadius: 3), with: .color(Color(white: 0.82)))
            ctx.fill(Path(roundedRect: lap.insetBy(dx: 3, dy: 3), cornerRadius: 2), with: .color(Color(white: 0.25)))
            if mood == .typing {
                // Linhas de "código" aparecendo na tela.
                for i in 0..<3 {
                    let len = (0.3 + 0.5 * abs(sin(t * 2 + Double(i)))) * (lap.width - 12)
                    ctx.fill(Path(CGRect(x: lap.minX + 6, y: lap.minY + 5 + Double(i) * 4, width: len, height: 1.6)),
                             with: .color(.green.opacity(0.85)))
                }
            }
            for side in [-1.0, 1.0] {
                let tap = mood == .typing ? abs(sin(t * 12 + (side > 0 ? 1.6 : 0))) * 4 : 0
                ctx.fill(Path(ellipseIn: CGRect(x: cx + side * bodyW * 0.22 - 6, y: lap.minY - 4 - tap, width: 12, height: 9)),
                         with: .color(orange))
            }
        }

        // Ondinhas do microfone ouvindo.
        if mood == .listening {
            for i in 0..<3 {
                let phase = (t * 1.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let r = 10 + phase * 18
                var wave = Path()
                wave.addArc(center: CGPoint(x: cx + bodyW * 0.5, y: bodyY + 4), radius: r,
                            startAngle: .degrees(-60), endAngle: .degrees(20), clockwise: false)
                ctx.stroke(wave, with: .color(orange.opacity(1 - phase)), lineWidth: 2)
            }
        }

        // Interrogação quando pergunta; "zzz" dormindo.
        if mood == .asking {
            ctx.draw(Text("?").font(.system(size: 22, weight: .heavy)).foregroundColor(orange),
                     at: CGPoint(x: cx + bodyW * 0.55, y: bodyY - 6 + sin(t * 3) * 2))
        }
    }
}
