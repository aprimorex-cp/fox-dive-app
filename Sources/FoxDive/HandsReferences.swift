import AppKit
import ImageIO
import MaosCore

/// Megabytes com uma casa e vírgula: "12,3".
func megabytesText(_ bytes: Int) -> String {
    String(format: "%.1f", Double(bytes) / 1_048_576).replacingOccurrences(of: ".", with: ",")
}

/// Número com duas casas e vírgula: "0,84".
private func decimalText(_ v: Double) -> String { AlignGeometry.decimal(v) }

/// Biblioteca de referências do Fox: guardar, listar, localizar e apagar.
/// A pasta é do app: o Fox só chega a ela por estas ferramentas.
extension Hands {
    var library: RefLibrary { RefLibrary(dir: AppPaths.references) }

    /// Despacha as ferramentas de referência. Erros da biblioteca viram o texto pronto deles.
    func reference(_ tool: String, _ a: [String: Any]) async throws -> HandsReply {
        do {
            switch tool {
            case "ref_guardar": return try await saveReference(a)
            case "ref_lista": return try listReferences()
            case "ref_localizar": return try await locateInReference(a)
            case "ref_achar": return try await findReference(a)
            case "ref_diferencas": return try await referenceDifferences(a)
            case "ref_apagar": return try await deleteReference(a)
            case "alinhar": return try await align(a)
            default: throw Fail(description: "Ferramenta desconhecida: \(tool).")
            }
        } catch let e as RefError {
            throw Fail(description: e.message)
        }
    }

    /// A imagem guardada da referência, pronta para comparar.
    func referenceImage(_ name: String) throws -> RGBImage {
        let data = try library.image(name)
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let img = RGBImage(cgImage: cg) else {
            throw RefError("Não consegui ler a imagem da referência \(name).")
        }
        return img
    }

    /// Escalas da busca: estreitas em volta da escala da sessão, se houver; senão, as largas.
    func scales(for name: String) -> [Double] {
        if let s = sessionScales[name] { return RefMatcher.narrowScales(around: s) }
        return RefMatcher.wideScales()
    }

    /// Reserva da busca estreita: as largas, para quando a escala da sessão erra (semelhança abaixo de 0,5).
    /// Sem escala da sessão a busca já é a larga: nil.
    func fallbackScales(for name: String) -> [Double]? {
        sessionScales[name] == nil ? nil : RefMatcher.wideScales()
    }

    // MARK: - Ferramentas

    private func saveReference(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        let reason = try text(a, "motivo")
        let origin = try text(a, "origem")
        guard origin == "fox" || origin == "pedido" else {
            throw Fail(description: "A origem tem de ser \"fox\" ou \"pedido\".")
        }
        guard RefLibrary.validName(name) else {
            throw Fail(description: "Nome inválido: use de 1 a 40 caracteres entre letras minúsculas, números e hífen.")
        }
        let rect = CGRect(x: try num(a, "x"), y: try num(a, "y"), width: try num(a, "largura"), height: try num(a, "altura"))
        var grid: [Int]?
        switch (a["colunas"], a["linhas"]) {
        case (nil, nil): grid = nil
        case (.some, .some):
            let c = Int(try num(a, "colunas")), l = Int(try num(a, "linhas"))
            guard c >= 1, l >= 1 else { throw Fail(description: "Colunas e linhas têm de ser pelo menos 1.") }
            grid = [c, l]
        default: throw Fail(description: "Para a grade, passe colunas e linhas juntas.")
        }
        // Checa antes de capturar: nada de um app proibido vai para o disco.
        let front = await MainActor.run { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        if let refusal = Policy.referenceSaveRefusal(frontmostBundleId: front, permissions: permissions()) {
            throw Fail(description: refusal)
        }
        let screen = try await captureScreenImage()
        guard let area = RefAreas.clip(rect, toWidth: screen.width, height: screen.height) else {
            throw Fail(description: "A área fica fora da tela: não guardei nada.")
        }
        let x0 = Int(area.minX.rounded()), y0 = Int(area.minY.rounded())
        let x1 = Int(area.maxX.rounded()), y1 = Int(area.maxY.rounded())
        guard x1 > x0, y1 > y0,
              let crop = screen.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)),
              let jpeg = jpegData(crop, quality: 0.92) else {
            throw Fail(description: "Não consegui recortar a área.")
        }
        let entry = RefEntry(name: name, date: Date(), origin: origin, reason: reason, width: crop.width,
                             height: crop.height, app: front, bytes: jpeg.count, grid: grid)
        // De novo logo antes de gravar: um app proibido pode ter vindo para a frente durante a captura.
        let frontNow = await MainActor.run { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        if let refusal = Policy.referenceSaveRefusal(frontmostBundleId: frontNow, permissions: permissions()) {
            throw Fail(description: refusal)
        }
        let warning = try library.save(entry, jpeg: jpeg)
        onReferenceSaved?(name, reason)
        var reply = "Guardei a referência `\(name)` (\(crop.width)×\(crop.height) pixels)."
        if let warning { reply += " " + warning }
        return HandsReply(text: reply)
    }

    private func listReferences() throws -> HandsReply {
        let entries = try library.list()
        let day = DateFormatter()
        day.dateFormat = "dd/MM"
        var lines = entries.map { e in
            let kb = Int((Double(e.bytes) / 1024).rounded())
            return "\(e.name) · \(e.origin) · \(day.string(from: e.date)) · \(e.width)×\(e.height) · \(kb) KB · \(e.reason)"
                + (e.lost ? " · imagem perdida" : "")
        }
        if lines.isEmpty { lines = ["Nenhuma referência guardada."] }
        lines.append("Total: \(megabytesText(library.totalBytes())) MB de \(RefLibrary.capBytes / 1_048_576) MB")
        return HandsReply(text: lines.joined(separator: "\n"))
    }

    private func locateInReference(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        guard let entry = try library.list().first(where: { $0.name == name }) else {
            throw Fail(description: "Não existe referência com esse nome.")
        }
        // As áreas chegam com largura e altura em português; a leitura das áreas usa width e height.
        let raw = (a["areas"] as? [[String: Any]])?.map { area -> [String: Any] in
            var d = area
            if d["width"] == nil { d["width"] = d["largura"] }
            if d["height"] == nil { d["height"] = d["altura"] }
            return d
        }
        let areas: [CGRect]
        do { areas = try RefAreas.parse(raw) } catch let e as RefError {
            throw Fail(description: e.message.replacingOccurrences(of: "width", with: "largura")
                .replacingOccurrences(of: "height", with: "altura"))
        }
        let ref = try referenceImage(name)
        let cg = try await captureScreenImage()
        guard let screen = RGBImage(cgImage: cg) else { throw Fail(description: "Não consegui ler a tela.") }
        let scales = scales(for: name), fallback = fallbackScales(for: name)
        var lines: [String] = []
        var matches: [RefMatch] = []
        for (i, r) in areas.enumerated() {
            if stopped { throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.") }
            guard let area = RefAreas.clip(r, toWidth: screen.width, height: screen.height) else {
                lines.append("área \(i + 1): fora da tela")
                continue
            }
            guard let patch = screen.cropped(area),
                  let m = RefMatcher.locate(patch, in: ref, scales: scales, fallback: fallback) else {
                lines.append("área \(i + 1): pequena demais para comparar")
                continue
            }
            matches.append(m)
            var line = "área \(i + 1): ponto (\(Int(m.x.rounded())), \(Int(m.y.rounded()))) na referência, escala \(decimalText(m.scale)), semelhança \(decimalText(m.score))"
            if let g = entry.grid, g.count == 2, g[0] > 0, g[1] > 0 {
                let col = min(max(Int((m.x / (Double(ref.width) / Double(g[0]))).rounded(.down)) + 1, 1), g[0])
                let row = min(max(Int((m.y / (Double(ref.height) / Double(g[1]))).rounded(.down)) + 1, 1), g[1])
                line += " · linha \(row), coluna \(col)"
            }
            lines.append(line)
        }
        if let s = RefRuler.sessionScale(matches) { setSessionScale(s, for: name) }
        return HandsReply(text: lines.joined(separator: "\n"))
    }

    /// Escalas para procurar a referência dentro da tela: os inversos das escalas da busca (tela → referência), do menor ao maior.
    private func reciprocalScales(for name: String) -> [Double] {
        scales(for: name).map { 1 / $0 }.sorted()
    }

    /// Os inversos da reserva (`fallbackScales`), do menor ao maior.
    private func reciprocalFallback(for name: String) -> [Double]? {
        fallbackScales(for: name).map { $0.map { 1 / $0 }.sorted() }
    }

    private func findReference(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        guard try library.list().contains(where: { $0.name == name }) else {
            throw Fail(description: "Não existe referência com esse nome.")
        }
        let keys = ["recorte_x", "recorte_y", "recorte_largura", "recorte_altura"]
        let given = keys.filter { a[$0] != nil }
        guard given.isEmpty || given.count == keys.count else {
            throw Fail(description: "Para o recorte, passe recorte_x, recorte_y, recorte_largura e recorte_altura juntos, ou nenhum deles.")
        }
        let ref = try referenceImage(name)
        var crop = CGRect(x: 0, y: 0, width: ref.width, height: ref.height)
        if given.count == keys.count {
            let r = CGRect(x: try num(a, "recorte_x"), y: try num(a, "recorte_y"),
                           width: try num(a, "recorte_largura"), height: try num(a, "recorte_altura"))
            guard let c = RefAreas.clip(r, toWidth: ref.width, height: ref.height) else {
                throw Fail(description: "O recorte fica fora da referência (\(ref.width)×\(ref.height) pixels).")
            }
            crop = c
        }
        guard let patch = ref.cropped(crop) else {
            throw Fail(description: "O recorte é pequeno demais para comparar.")
        }
        let cg = try await captureScreenImage()
        guard let screen = RGBImage(cgImage: cg) else { throw Fail(description: "Não consegui ler a tela.") }
        guard let m = RefMatcher.locate(patch, in: screen, scales: reciprocalScales(for: name),
                                        fallback: reciprocalFallback(for: name)) else {
            throw Fail(description: "A referência é grande demais para caber na tela nessas escalas.")
        }
        guard m.score >= 0.5 else {
            return HandsReply(text: "Não encontrei `\(name)` na tela (melhor semelhança \(decimalText(m.score))).")
        }
        // O centro do miolo é o centro do recorte inteiro; o tamanho vem do recorte × a escala achada.
        let w = Int((crop.width * m.scale).rounded()), h = Int((crop.height * m.scale).rounded())
        let x = Int((m.x - Double(w) / 2).rounded()), y = Int((m.y - Double(h) / 2).rounded())
        return HandsReply(text: "Achei em \(x), \(y), \(w)×\(h) (pixels da última screenshot), semelhança \(decimalText(m.score)).")
    }

    private func referenceDifferences(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        guard try library.list().contains(where: { $0.name == name }) else {
            throw Fail(description: "Não existe referência com esse nome.")
        }
        let wanted = CGRect(x: try num(a, "x"), y: try num(a, "y"), width: try num(a, "largura"), height: try num(a, "altura"))
        guard wanted.width > 0, wanted.height > 0 else { throw Fail(description: "A área precisa de largura e altura maiores que zero.") }
        let ref = try referenceImage(name)
        let cg = try await captureScreenImage()
        guard let screen = RGBImage(cgImage: cg) else { throw Fail(description: "Não consegui ler a tela.") }
        guard let area = RefAreas.clip(wanted, toWidth: screen.width, height: screen.height) else {
            throw Fail(description: "A área fica fora da tela.")
        }
        let ax = max(0, Int(area.minX.rounded())), ay = max(0, Int(area.minY.rounded()))
        guard let areaImg = screen.cropped(area) else { throw Fail(description: "A área é pequena demais para comparar.") }
        // Só as escalas em que a referência inteira cabe na área.
        func fits(_ s: Double) -> Bool {
            Double(ref.width) * s <= Double(areaImg.width) && Double(ref.height) * s <= Double(areaImg.height)
        }
        let fitting = reciprocalScales(for: name).filter(fits)
        let fittingFallback = reciprocalFallback(for: name)?.filter(fits)
        guard !fitting.isEmpty || !(fittingFallback ?? []).isEmpty else {
            return HandsReply(text: "A referência não cabe nessa área: peça uma área maior.")
        }
        guard let m = RefMatcher.locate(ref, in: areaImg, scales: fitting, fallback: fittingFallback) else {
            return HandsReply(text: "A referência não cabe nessa área: peça uma área maior.")
        }
        guard m.score >= 0.5 else {
            return HandsReply(text: "Não encontrei `\(name)` nessa área (melhor semelhança \(decimalText(m.score))).")
        }
        let fw = max(1, Int((Double(ref.width) * m.scale).rounded())), fh = max(1, Int((Double(ref.height) * m.scale).rounded()))
        let fx = max(0, min(areaImg.width - fw, Int((m.x - Double(fw) / 2).rounded())))
        let fy = max(0, min(areaImg.height - fh, Int((m.y - Double(fh) / 2).rounded())))
        guard let found = areaImg.cropped(CGRect(x: fx, y: fy, width: fw, height: fh)) else {
            throw Fail(description: "Não consegui recortar a parte achada.")
        }
        let result = RefDiff.compare(screen: found, ref: ref.resized(width: found.width, height: found.height))
        // Do recorte achado para pixels da screenshot: soma os deslocamentos da área e do achado.
        let rects = result.rects.map {
            CGRect(x: $0.minX + Double(fx + ax), y: $0.minY + Double(fy + ay), width: $0.width, height: $0.height)
        }
        var text = "Igual em \(result.equalPercent)%."
        if rects.isEmpty {
            text += " Nenhuma diferença encontrada."
        } else {
            let list = rects.map { "\(Int($0.minX.rounded())),\(Int($0.minY.rounded())) \(Int($0.width.rounded()))×\(Int($0.height.rounded()))" }
            text += " Ainda difere em: " + list.joined(separator: "; ") + "."
        }
        let image = outlinedImage(areaImg, rects: rects.map { $0.offsetBy(dx: -Double(ax), dy: -Double(ay)) })
        return HandsReply(text: text, imageJPEGBase64: image.flatMap { jpegData($0, quality: 0.7) }?.base64EncodedString())
    }

    /// A área com cada retângulo em contorno vermelho de 2 px, reduzida para no máximo 640 px no lado maior.
    private func outlinedImage(_ img: RGBImage, rects: [CGRect]) -> CGImage? {
        let w = img.width, h = img.height
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            for c in 0..<3 { bytes[i * 4 + c] = UInt8(max(0, min(255, (img.pixels[i * 3 + c] * 255).rounded()))) }
        }
        func paint(_ x: Int, _ y: Int) {
            guard x >= 0, x < w, y >= 0, y < h else { return }
            let o = (y * w + x) * 4
            bytes[o] = 255; bytes[o + 1] = 0; bytes[o + 2] = 0
        }
        for r in rects {
            let x0 = Int(r.minX.rounded()), y0 = Int(r.minY.rounded())
            let x1 = Int(r.maxX.rounded()) - 1, y1 = Int(r.maxY.rounded()) - 1
            guard x1 >= x0, y1 >= y0 else { continue }
            for t in 0..<2 {
                for x in x0...x1 { paint(x, y0 + t); paint(x, y1 - t) }
                for y in y0...y1 { paint(x0 + t, y); paint(x1 - t, y) }
            }
        }
        let full: CGImage? = bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        guard let full else { return nil }
        let longest = max(w, h)
        guard longest > 640 else { return full }
        let k = 640 / Double(longest)
        let nw = max(1, Int((Double(w) * k).rounded())), nh = max(1, Int((Double(h) * k).rounded()))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return full }
        ctx.interpolationQuality = .high
        ctx.draw(full, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? full
    }

    private func deleteReference(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        let entries: [RefEntry]
        do { entries = try library.list() } catch {
            throw Fail(description: "O índice das referências está ilegível: não apaguei nada.")
        }
        guard entries.contains(where: { $0.name == name }) else {
            throw Fail(description: "Não existe referência com esse nome.")
        }
        let answer = await confirm("Apagar a referência \"\(name)\"? Não dá para desfazer.")
        // Só o "Sim." puro apaga; com ressalva ou qualquer outra resposta, guarda e devolve o que o usuário disse.
        if let refusal = Policy.referenceDeleteRefusal(reply: answer) { return HandsReply(text: refusal) }
        try library.delete(name)
        setSessionScale(nil, for: name)
        return HandsReply(text: "Apaguei a referência `\(name)`.")
    }

    // MARK: - alinhar

    /// Lado do recorte em volta da peça e de cada âncora, em pixels da screenshot.
    private static let pieceSide = 90.0
    private static let anchorSide = 70.0
    /// Folga da busca de uma âncora na nova captura.
    private static let anchorSearchMargin = 60.0

    /// Leva a peça em x,y ao lugar que a referência mostra, com as âncoras de régua, e corrige até 3 vezes.
    private func align(_ a: [String: Any]) async throws -> HandsReply {
        let name = try text(a, "nome")
        let x = try num(a, "x"), y = try num(a, "y")
        let anchorPoints = try AlignInput.anchors(a["ancoras"])
        guard try library.list().contains(where: { $0.name == name }) else {
            throw Fail(description: "Não existe referência com esse nome.")
        }
        let ref = try referenceImage(name)
        guard let first = RGBImage(cgImage: try await captureScreenImage()) else {
            throw Fail(description: "Não consegui ler a tela.")
        }
        let w = first.width, h = first.height
        let scales = scales(for: name), fallback = fallbackScales(for: name)

        // A peça: onde ela fica na referência.
        guard let pieceBox = AlignGeometry.box(centerX: x, centerY: y, side: Self.pieceSide, width: w, height: h),
              let piece = first.cropped(pieceBox) else {
            throw Fail(description: "A peça fica fora da tela.")
        }
        let pieceMatch = RefMatcher.locate(piece, in: ref, scales: scales, fallback: fallback)
        guard let pm = pieceMatch, pm.score >= 0.5 else {
            throw Fail(description: "Não achei essa peça na referência (semelhança \(decimalText(pieceMatch?.score ?? 0))).")
        }
        // Recorte cortado na borda: o centro dele não é o ponto pedido. Guarda a diferença.
        let offX = x - pieceBox.midX, offY = y - pieceBox.midY

        // As âncoras: cada uma vira um par tela → referência; as não achadas ficam de fora.
        var anchors: [(box: CGRect, patch: RGBImage)] = []
        var pairs: [(screenX: Double, screenY: Double, refX: Double, refY: Double)] = []
        for p in anchorPoints {
            guard let box = AlignGeometry.box(centerX: p.x, centerY: p.y, side: Self.anchorSide, width: w, height: h),
                  let patch = first.cropped(box),
                  let m = RefMatcher.locate(patch, in: ref, scales: scales, fallback: fallback), m.score >= 0.5 else { continue }
            anchors.append((box, patch))
            pairs.append((box.midX, box.midY, m.x, m.y))
        }
        let sessionScale = sessionScales[name]
        guard !pairs.isEmpty else {
            throw Fail(description: "Não achei as âncoras na referência: confira se elas estão no lugar.")
        }
        // Régua conferida: escala plausível e cada âncora a poucos pixels dela; senão, não arrasta.
        guard let ruler = RefRuler.checkedFit(pairs: pairs, sessionScale: sessionScale, fallbackScale: pm.scale) else {
            throw Fail(description: "Régua inconsistente: as âncoras não combinam com a referência. Confira se elas estão no lugar.")
        }
        let weak = pairs.count == 1 && sessionScale == nil ? " (régua fraca: uma âncora e sem escala da sessão)" : ""
        let t = ruler.toScreen(refX: pm.x, refY: pm.y)
        let targetX = t.x + offX, targetY = t.y + offY
        guard targetX >= 0, targetY >= 0, targetX <= Double(w), targetY <= Double(h) else {
            throw Fail(description: "O lugar da peça cai fora da tela (\(Int(targetX.rounded())), \(Int(targetY.rounded()))): confira as âncoras.")
        }

        try stillAllowed()
        try drag(from: try mapping.toScreen(x: x, y: y), to: try mapping.toScreen(x: targetX, y: targetY))

        let lostPiece = HandsReply(text: "Arrastei, mas não achei a peça depois: confira a tela.", isError: true)
        var nudges = 0
        var residual = 0.0
        while true {
            guard let motor, await motor.waitStill(quiet: 0.4, timeout: 2, stopped: { self.stopped }) != nil else {
                if stopped { throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.") }
                if nudges == 0 { return HandsReply(text: "Motor parado: arrastei sem conferir." + weak) }
                let adjustments = nudges == 1 ? "1 ajuste" : "\(nudges) ajustes"
                return HandsReply(text: "Motor parado depois de \(adjustments): confira a tela." + weak)
            }
            if stopped { throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.") }
            guard let now = RGBImage(cgImage: try await captureScreenImage()) else {
                throw Fail(description: "Não consegui ler a tela.")
            }
            // Quanto cada âncora se mexeu: o recorte da primeira captura, procurado perto do lugar dela.
            let distances: [Double?] = anchors.map { an in
                findNear(an.patch, box: an.box, margin: Self.anchorSearchMargin, in: now)
                    .flatMap { $0.score >= 0.5 ? hypot($0.x - an.box.midX, $0.y - an.box.midY) : nil }
            }
            guard let anchorsMoved = AlignGeometry.anchorsMoved(distances) else {
                if stopped { throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.") }
                return HandsReply(text: "Parei: não achei as âncoras depois do arraste (podem ter se mexido junto com a peça). Confira a tela." + weak)
            }
            // Onde a peça está agora: o recorte dela, procurado em volta do alvo.
            let targetBox = CGRect(x: targetX - offX - pieceBox.width / 2, y: targetY - offY - pieceBox.height / 2,
                                   width: pieceBox.width, height: pieceBox.height)
            guard let found = findNear(piece, box: targetBox, margin: max(Self.pieceSide, residual) + 60, in: now) else {
                return lostPiece
            }
            let curX = found.x + offX, curY = found.y + offY
            let errX = targetX - curX, errY = targetY - curY
            residual = hypot(errX, errY)
            switch AlignDecision.next(errorX: errX, errorY: errY, anchorsMoved: anchorsMoved, pieceScore: found.score,
                                      nudgesDone: nudges, stopped: stopped) {
            case .stopped:
                throw Fail(description: "O usuário assumiu o controle. Pare e espere um novo pedido.")
            case .joined:
                return HandsReply(text: "Encaixou (grudou nas âncoras)." + weak)
            case .done(let r):
                let adjustments = nudges == 1 ? "1 ajuste" : "\(nudges) ajustes"
                return HandsReply(text: "Alinhei: erro final \(Int(r.rounded())) px, \(adjustments), semelhança \(decimalText(pm.score))." + weak)
            case .gaveUp(let r):
                return HandsReply(text: "Não bateu: erro de \(Int(r.rounded())) px depois de \(AlignDecision.maxNudges) ajustes." + weak)
            case .lostPiece:
                return lostPiece
            case .tooFar(let r):
                return HandsReply(text: "Não bateu: erro de \(Int(r.rounded())) px, grande demais para ajustar; confira a tela." + weak)
            case .nudge:
                try stillAllowed()
                try drag(from: try mapping.toScreen(x: curX, y: curY), to: try mapping.toScreen(x: targetX, y: targetY))
                nudges += 1
            }
        }
    }

    /// Procura `patch` só na escala 1, numa janela de `margin` em volta de `box`. Devolve o centro achado
    /// em pixels da screenshot e a semelhança (quem chama decide o mínimo), ou nil se não deu para procurar.
    private func findNear(_ patch: RGBImage, box: CGRect, margin: Double, in image: RGBImage) -> (x: Double, y: Double, score: Double)? {
        guard let win = AlignGeometry.window(around: box, margin: margin, width: image.width, height: image.height),
              let area = image.cropped(win),
              let m = RefMatcher.locate(patch, in: area, scales: [1.0]) else { return nil }
        // `cropped` arredonda a origem da janela.
        return (m.x + max(0, win.minX.rounded()), m.y + max(0, win.minY.rounded()), m.score)
    }
}
