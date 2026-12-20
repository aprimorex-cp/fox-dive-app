import CoreGraphics
import Foundation

/// Entrada do `alinhar`: as âncoras, peças já no lugar que servem de régua.
public enum AlignInput {
    public static let maxAnchors = 4

    /// Lê `ancoras` como lista de `{x, y}` em pixels da screenshot, de 1 a 4.
    public static func anchors(_ value: Any?) throws -> [(x: Double, y: Double)] {
        let list = value as? [[String: Any]] ?? []
        guard !list.isEmpty else { throw RefError("Sem âncora: solte a primeira peça com drag.") }
        guard list.count <= maxAnchors else { throw RefError("No máximo \(maxAnchors) âncoras.") }
        func number(_ v: Any?) -> Double? {
            if let d = v as? Double { return d }
            if let i = v as? Int { return Double(i) }
            return (v as? NSNumber)?.doubleValue
        }
        return try list.map { a in
            guard let x = number(a["x"]), let y = number(a["y"]) else {
                throw RefError("Cada âncora precisa de x e y.")
            }
            return (x, y)
        }
    }
}

/// Contas de recorte do `alinhar`, em pixels da screenshot.
public enum AlignGeometry {
    /// Quadrado de lado `side` centrado no ponto, cortado ao que cabe na tela; nil se ficar todo fora.
    public static func box(centerX: Double, centerY: Double, side: Double, width: Int, height: Int) -> CGRect? {
        RefAreas.clip(CGRect(x: centerX - side / 2, y: centerY - side / 2, width: side, height: side),
                      toWidth: width, height: height)
    }

    /// Janela de busca: `box` com `margin` a mais de cada lado, cortada à tela.
    public static func window(around box: CGRect, margin: Double, width: Int, height: Int) -> CGRect? {
        RefAreas.clip(box.insetBy(dx: -margin, dy: -margin), toWidth: width, height: height)
    }

    /// Quanto as âncoras se mexeram depois de um arraste: o maior deslocamento, em pixels.
    /// Uma âncora não achada de novo (nil) pode ter ido junto com a peça: aí a resposta é nil, e o `alinhar` para.
    public static func anchorsMoved(_ distances: [Double?]) -> Double? {
        var most = 0.0
        for d in distances {
            guard let d else { return nil }
            most = max(most, d)
        }
        return most
    }

    /// Número com duas casas e vírgula: "0,84".
    public static func decimal(_ v: Double) -> String {
        String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }
}
