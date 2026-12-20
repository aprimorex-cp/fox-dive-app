import Foundation

/// Quando o motor de visão roda: só com o Fox acordado, sem comando parado e com a tela em uso.
public enum MotorSwitch {
    /// Segundos sem comando até o motor parar.
    public static let idleLimit = 120.0

    /// `awake`: balão visível ou conversa ligada. `sleeping`: o Fox cochilou. `stopped`: Esc, mouse assumido ou botão de parar.
    public static func shouldRun(awake: Bool, sleeping: Bool, stopped: Bool, idleSeconds: Double) -> Bool {
        awake && !sleeping && !stopped && idleSeconds < idleLimit
    }

    /// Falso quando o app da frente é proibido: o motor apaga a memória e não guarda quadros.
    public static func keepsFrames(frontmostBundleId: String?, forbidden: Set<String>) -> Bool {
        guard let id = frontmostBundleId else { return true }
        return !forbidden.contains(id)
    }
}

/// Uma leitura do medidor: memória em bytes, quadros por segundo e processador em percentual.
public struct MotorReading: Equatable, Sendable {
    public var bytes: Int
    public var framesPerSecond: Double
    public var cpuPercent: Double

    public init(bytes: Int, framesPerSecond: Double, cpuPercent: Double) {
        self.bytes = bytes
        self.framesPerSecond = framesPerSecond
        self.cpuPercent = cpuPercent
    }
}

/// Medidor do motor: conta quadros e formata as linhas do menu e do registro.
public enum MotorMeter {
    public static let ceilingBytes = 200 * 1024 * 1024

    /// Quadros por segundo no último segundo antes de `now`.
    public static func framesPerSecond(timestamps: [Double], now: Double) -> Double {
        // Tolerância de ponto flutuante: um quadro exatamente no limite do segundo conta uma só vez.
        let eps = 1e-6
        let lo = now - 1 + eps
        let hi = now + eps
        return Double(timestamps.filter { $0 > lo && $0 <= hi }.count)
    }

    /// Linhas do menu: duas com o motor ligado, uma com ele parado.
    public static func menuLines(_ reading: MotorReading?) -> [String] {
        guard let r = reading else { return ["Motor de visão: parado (Fox inativo)"] }
        return [
            "Motor de visão: ligado",
            "  Memória: \(megabytes(r.bytes)) MB · \(whole(r.framesPerSecond)) quadros/s · Processador: \(whole(r.cpuPercent))%",
        ]
    }

    /// Uma linha por leitura: data ISO 8601, memória em MB, quadros por segundo e processador, separados por tabulação.
    public static func logLine(_ reading: MotorReading, at: Date) -> String {
        let when = at.formatted(.iso8601)
        return "\(when)\t\(megabytes(reading.bytes)) MB\t\(whole(reading.framesPerSecond)) q/s\t\(whole(reading.cpuPercent))%\n"
    }

    static func megabytes(_ bytes: Int) -> Int {
        Int((Double(bytes) / 1_048_576).rounded())
    }

    static func whole(_ value: Double) -> Int {
        Int(value.rounded())
    }
}
