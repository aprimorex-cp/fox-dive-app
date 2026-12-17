import Foundation
public struct KeyComboError: Error, CustomStringConvertible, Sendable {
    public let description: String
}

public struct KeyCombo: Equatable, Sendable {
    public var keyCode: UInt16
    public var flags: UInt64

    public init(keyCode: UInt16, flags: UInt64) {
        self.keyCode = keyCode
        self.flags = flags
    }

    static let modifiers: [String: UInt64] = [
        "cmd": 0x100000, "command": 0x100000, "shift": 0x20000,
        "alt": 0x80000, "option": 0x80000, "opt": 0x80000,
        "ctrl": 0x40000, "control": 0x40000, "fn": 0x800000,
    ]

    // Códigos de tecla virtuais ANSI do macOS (kVK_*).
    static let keys: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98,
        "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111, "home": 115, "pageup": 116,
        "forwarddelete": 117, "end": 119, "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    public static func parse(_ s: String) throws -> KeyCombo {
        let parts = s.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, !last.isEmpty else { throw KeyComboError(description: "Combinação de teclas vazia") }
        var flags: UInt64 = 0
        for m in parts.dropLast() {
            guard let f = modifiers[m] else { throw KeyComboError(description: "Modificador desconhecido: \"\(m)\"") }
            flags |= f
        }
        guard let code = keys[last] else { throw KeyComboError(description: "Tecla desconhecida: \"\(last)\"") }
        return KeyCombo(keyCode: code, flags: flags)
    }
}

extension KeyCombo {
    /// Máximo de teclas numa chamada só.
    public static let maxSequence = 200

    /// Várias teclas numa chamada, separadas por espaço: "5 right 3 down cmd+a enter".
    /// "tecla*N" repete N vezes: "right*3".
    public static func parseSequence(_ s: String) throws -> [KeyCombo] {
        var t = s
        while t.contains(" +") || t.contains("+ ") {
            t = t.replacingOccurrences(of: " +", with: "+").replacingOccurrences(of: "+ ", with: "+")
        }
        var out: [KeyCombo] = []
        for token in t.split(whereSeparator: \.isWhitespace) {
            var part = String(token)
            var times = 1
            if let star = part.lastIndex(of: "*"), star != part.startIndex, let n = Int(part[part.index(after: star)...]) {
                times = n
                part = String(part[..<star])
            }
            guard times >= 1 else { throw KeyComboError(description: "Repetição inválida em \"\(token)\"") }
            let combo = try parse(part)
            guard out.count + times <= maxSequence else {
                throw KeyComboError(description: "No máximo \(maxSequence) teclas por chamada")
            }
            out += Array(repeating: combo, count: times)
        }
        guard !out.isEmpty else { throw KeyComboError(description: "Combinação de teclas vazia") }
        return out
    }
}

/// Um passo da digitação: um caractere (como texto) ou uma tecla de verdade (Enter, Tab).
public enum TypeStep: Equatable, Sendable {
    case text([UInt16])
    case key(UInt16)
}

/// Divide o texto em um caractere por evento. Enter e Tab viram teclas de verdade,
/// porque muitos apps ignoram "\n" e "\t" mandados como texto.
public func typingPlan(_ s: String) -> [TypeStep] {
    s.map { ch -> TypeStep in
        switch ch {
        case "\n", "\r", "\r\n": return .key(36)
        case "\t": return .key(48)
        default: return .text(Array(String(ch).utf16))
        }
    }
}
