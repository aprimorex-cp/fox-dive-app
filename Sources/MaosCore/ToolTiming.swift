import Foundation

/// Resumo do registro de tempos das ferramentas.
public struct ToolTimingSummary: Equatable {
    public var calls: Int = 0
    /// Chamadas de `screenshot`, `zoom` e `changes`.
    public var looks: Int = 0
    /// Soma das durações, em segundos.
    public var seconds: Double = 0
    public var byTool: [String: Int] = [:]
}

/// Uma linha por chamada: data ISO 8601, ferramenta, segundos e `ok`/`erro`, separados por tabulação.
public enum ToolTiming {
    static let lookTools: Set<String> = ["screenshot", "zoom", "changes"]

    public static func line(tool: String, at: Date, seconds: Double, isError: Bool) -> String {
        let when = at.formatted(.iso8601)
        return "\(when)\t\(tool)\t\(String(format: "%.3f", seconds))\t\(isError ? "erro" : "ok")\n"
    }

    public static func summary(_ log: String) -> ToolTimingSummary {
        var s = ToolTimingSummary()
        for raw in log.split(separator: "\n") {
            let f = raw.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 4, let secs = Double(f[2]) else { continue }
            let tool = String(f[1])
            s.calls += 1
            s.seconds += secs
            s.byTool[tool, default: 0] += 1
            if lookTools.contains(tool) { s.looks += 1 }
        }
        return s
    }
}

/// Limite de tamanho dos registros novos.
public enum LogCap {
    public static let maxBytes = 1_048_576

    /// Devolve `data` se couber; senão, a metade final, começando no início de uma linha.
    public static func trimmed(_ data: Data, max: Int = maxBytes) -> Data {
        guard data.count > max else { return data }
        let tail = Data(data.suffix(max / 2))
        guard let nl = tail.firstIndex(of: 0x0A) else { return Data() }
        let start = tail.index(after: nl)
        // Se o corte já caiu no início de uma linha, o byte anterior à cauda é uma quebra.
        let cutAtLineStart = data[data.index(data.endIndex, offsetBy: -tail.count - 1)] == 0x0A
        return Data(cutAtLineStart ? tail : tail[start...])
    }
}
