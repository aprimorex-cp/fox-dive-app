import CoreGraphics

/// Um arraste, em pixels da última screenshot.
public struct DragMove: Sendable, Equatable {
    public var x1, y1, x2, y2: Double
}

/// Vários arrastes num passo só (`drag_many`), na ordem dada.
public enum DragList {
    public static let maxMoves = 12

    public static func parse(_ value: Any?) throws -> [DragMove] {
        guard let list = value as? [Any], !list.isEmpty else {
            throw KeyComboError(description: "Falta a lista \"moves\" com pelo menos um arraste.")
        }
        guard list.count <= maxMoves else {
            throw KeyComboError(description: "No máximo \(maxMoves) arrastes por vez; confira a tela e mande o resto depois.")
        }
        return try list.enumerated().map { i, item in
            guard let d = item as? [String: Any] else { throw KeyComboError(description: "Arraste \(i + 1) inválido.") }
            func n(_ k: String) throws -> Double {
                if let v = d[k] as? Double { return v }
                if let v = d[k] as? Int { return Double(v) }
                throw KeyComboError(description: "Arraste \(i + 1): falta \"\(k)\".")
            }
            return DragMove(x1: try n("x1"), y1: try n("y1"), x2: try n("x2"), y2: try n("y2"))
        }
    }
}

/// Lupa (`zoom`): um retângulo da última screenshot, em pontos da tela.
public enum ZoomRegion {
    public static let minSide = 20.0

    public static func screenRect(x: Double, y: Double, width: Double, height: Double, mapping: ScreenMapping) throws -> CGRect {
        let iw = Double(mapping.imageWidth), ih = Double(mapping.imageHeight)
        guard width >= minSide, height >= minSide else {
            throw KeyComboError(description: "A lupa precisa de pelo menos \(Int(minSide))×\(Int(minSide)) pixels.")
        }
        let x0 = max(0, min(x, iw)), y0 = max(0, min(y, ih))
        let x1 = min(iw, x + width), y1 = min(ih, y + height)
        guard x1 - x0 >= minSide, y1 - y0 >= minSide else {
            throw KeyComboError(description: "O retângulo da lupa está fora da foto da tela.")
        }
        let sx = mapping.screenWidth / iw, sy = mapping.screenHeight / ih
        return CGRect(x: x0 * sx, y: y0 * sy, width: (x1 - x0) * sx, height: (y1 - y0) * sy)
    }
}
