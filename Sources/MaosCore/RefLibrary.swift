import Foundation
import CoreGraphics

/// Uma referência guardada: a imagem-objetivo com nome, e o que se sabe sobre ela.
public struct RefEntry: Codable, Sendable, Equatable {
    public var name: String
    public var date: Date
    /// `"fox"` ou `"pedido"`.
    public var origin: String
    public var reason: String
    public var width: Int
    public var height: Int
    public var app: String?
    public var bytes: Int
    /// Colunas e linhas, quando a referência é uma grade de peças.
    public var grid: [Int]?
    /// Não vai para o disco: vale `true` quando a imagem sumiu da pasta.
    public var lost: Bool

    public init(name: String, date: Date, origin: String, reason: String, width: Int, height: Int,
                app: String?, bytes: Int, grid: [Int]?, lost: Bool = false) {
        self.name = name; self.date = date; self.origin = origin; self.reason = reason
        self.width = width; self.height = height; self.app = app; self.bytes = bytes
        self.grid = grid; self.lost = lost
    }

    enum CodingKeys: String, CodingKey { case name, date, origin, reason, width, height, app, bytes, grid }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        date = try c.decode(Date.self, forKey: .date)
        origin = try c.decode(String.self, forKey: .origin)
        reason = try c.decode(String.self, forKey: .reason)
        width = try c.decode(Int.self, forKey: .width)
        height = try c.decode(Int.self, forKey: .height)
        app = try c.decodeIfPresent(String.self, forKey: .app)
        bytes = try c.decode(Int.self, forKey: .bytes)
        grid = try c.decodeIfPresent([Int].self, forKey: .grid)
        lost = false
    }
}

/// Erro com texto pronto para o usuário (e para o Fox) ler.
public struct RefError: Error, LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// A biblioteca de referências em disco: `dir/<nome>.jpg` e o índice `dir/referencias.json`.
/// O Fox nunca apaga nem sobrescreve: nome repetido é recusado.
public struct RefLibrary {
    public static let capBytes = 200 * 1024 * 1024
    public static let warnFraction = 0.8
    static let indexName = "referencias.json"

    public let dir: URL
    public init(dir: URL) { self.dir = dir }

    /// `^[a-z0-9-]{1,40}$`.
    public static func validName(_ s: String) -> Bool {
        guard (1...40).contains(s.utf8.count) else { return false }
        return s.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 == 45 }
    }

    private var indexURL: URL { dir.appendingPathComponent(Self.indexName) }
    private func imageURL(_ name: String) -> URL { dir.appendingPathComponent("\(name).jpg") }

    private static let unreadable = RefError("O índice das referências está ilegível: não guardei nada.")

    /// Lê o índice; sem arquivo, a biblioteca está vazia; com arquivo que não decodifica, erro.
    private func readIndex(message: String? = nil) throws -> [RefEntry] {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode([RefEntry].self, from: Data(contentsOf: indexURL)) }
        catch { throw RefError(message ?? Self.unreadable.message) }
    }

    private func writeIndex(_ entries: [RefEntry]) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: indexURL, options: .atomic)
    }

    /// Guarda a imagem e o índice. Devolve o aviso de 80% do teto, ou `nil`.
    public func save(_ entry: RefEntry, jpeg: Data) throws -> String? {
        guard Self.validName(entry.name) else {
            throw RefError("Nome inválido: use de 1 a 40 caracteres entre letras minúsculas, números e hífen.")
        }
        var entries = try readIndex()
        guard !entries.contains(where: { $0.name == entry.name }),
              !FileManager.default.fileExists(atPath: imageURL(entry.name).path) else {
            throw RefError("Já existe uma referência com o nome \(entry.name). Escolha outro nome.")
        }
        let total = totalBytes()
        guard total + jpeg.count <= Self.capBytes else {
            throw RefError("Biblioteca cheia: peça ao usuário para apagar referências")
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try jpeg.write(to: imageURL(entry.name), options: .atomic)
        var stored = entry
        stored.bytes = jpeg.count; stored.lost = false
        entries.append(stored)
        do { try writeIndex(entries) }
        catch {
            try? FileManager.default.removeItem(at: imageURL(entry.name))
            throw error
        }
        let newTotal = total + jpeg.count
        if Double(newTotal) > Self.warnFraction * Double(Self.capBytes) {
            let mb = Int((Double(newTotal) / 1_048_576).rounded())
            return "Atenção: a biblioteca de referências passou de 80% do teto (\(mb) MB de \(Self.capBytes / 1_048_576) MB)."
        }
        return nil
    }

    /// As referências do índice; `lost` marca as que perderam a imagem.
    public func list() throws -> [RefEntry] {
        try readIndex(message: "O índice das referências está ilegível: confira o arquivo referencias.json.").map { e in
            var e = e
            e.lost = !FileManager.default.fileExists(atPath: imageURL(e.name).path)
            return e
        }
    }

    public func image(_ name: String) throws -> Data {
        guard Self.validName(name), let data = try? Data(contentsOf: imageURL(name)) else {
            throw RefError("Não existe imagem para a referência \(name).")
        }
        return data
    }

    public func delete(_ name: String) throws {
        let entries = try readIndex(message: "O índice das referências está ilegível: não apaguei nada.")
        guard Self.validName(name), entries.contains(where: { $0.name == name }) else {
            throw RefError("Não existe referência com esse nome.")
        }
        try writeIndex(entries.filter { $0.name != name })
        try? FileManager.default.removeItem(at: imageURL(name))
    }

    /// Soma dos bytes das imagens guardadas.
    public func totalBytes() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.filter { $0.pathExtension == "jpg" }.reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

/// Áreas pedidas ao `ref_localizar`: lista de `{x, y, width, height}` em pixels da screenshot.
public enum RefAreas {
    public static let maxAreas = 30

    public static func parse(_ value: Any?) throws -> [CGRect] {
        guard let list = value as? [[String: Any]], !list.isEmpty else {
            throw RefError("Passe uma lista de áreas com x, y, width e height.")
        }
        guard list.count <= maxAreas else {
            throw RefError("São no máximo \(maxAreas) áreas por chamada.")
        }
        func number(_ v: Any?) -> Double? {
            if let d = v as? Double { return d }
            if let i = v as? Int { return Double(i) }
            return (v as? NSNumber)?.doubleValue
        }
        return try list.map { a in
            guard let x = number(a["x"]), let y = number(a["y"]),
                  let w = number(a["width"]), let h = number(a["height"]), w > 0, h > 0 else {
                throw RefError("Cada área precisa de x, y, width e height, com largura e altura maiores que zero.")
            }
            return CGRect(x: x, y: y, width: w, height: h)
        }
    }

    /// Recorta a área ao que cabe na imagem; `nil` quando fica totalmente fora.
    public static func clip(_ r: CGRect, toWidth w: Int, height h: Int) -> CGRect? {
        let c = r.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return c.isNull || c.width <= 0 || c.height <= 0 ? nil : c
    }
}
