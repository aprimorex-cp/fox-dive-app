import Foundation

public enum ConnectorGrant: String, Codable, Sendable, CaseIterable {
    case off, read, readWrite
}

public enum HandsGroup: String, Sendable {
    case screen, input, apps, always

    public var label: String {
        switch self {
        case .screen: "ver a tela"
        case .input: "mouse e teclado"
        case .apps: "abrir e fechar apps"
        case .always: "sempre"
        }
    }
}

public let defaultForbiddenApps = [
    "com.apple.Terminal",
    "com.googlecode.iterm2",
    "com.apple.keychainaccess",
    "com.apple.systempreferences",
    "local.foxdive.mac",
    // Apps que rodam comandos ou scripts.
    "com.apple.ScriptEditor2",
    "com.apple.Automator",
    "com.apple.shortcuts",
    "com.microsoft.VSCode",
    "com.apple.dt.Xcode",
]

/// Palavras que marcam ferramentas de conector que alteram algo.
let writeWords = [
    "send", "delete", "trash", "create", "update", "reply", "forward", "remove", "write", "post",
    "publish", "share", "move", "archive", "label", "mark", "respond", "set_", "edit", "upload", "cancel",
]

public func isWriteTool(_ name: String) -> Bool {
    let n = name.lowercased()
    return writeWords.contains { n.contains($0) }
}

public struct Permissions: Codable, Equatable, Sendable {
    public var seeScreen = true
    public var mouseKeyboard = true
    public var apps = true
    public var web = false
    public var connectors: [String: ConnectorGrant] = [:]
    public var forbiddenApps = defaultForbiddenApps
    public var confirmBefore = true
    /// Modelo do Fox; vazio = o padrão do Claude Code.
    public var model = ""
    /// Nível de esforço do Fox; vazio = o padrão do Claude Code.
    public var effort = ""
    /// Microfone do ditado (UID do Core Audio); vazio = o do sistema.
    public var microphone = ""
    /// Tamanho máximo das sessões antigas do Fox, em MB; 0 = sem limite.
    public var sessionLimitMB = 300

    public init() {}

    public static let handsTools: [String: HandsGroup] = [
        "screenshot": .screen, "zoom": .screen, "ui_elements": .screen, "wait_still": .screen, "changes": .screen,
        "ref_guardar": .screen, "ref_localizar": .screen, "ref_achar": .screen, "ref_diferencas": .screen,
        "press": .input, "click": .input, "type": .input, "key": .input, "scroll": .input, "drag": .input, "drag_many": .input,
        "mouse_down": .input, "mouse_move": .input, "mouse_up": .input, "alinhar": .input,
        "open_app": .apps, "quit_app": .apps, "apps": .apps,
        "wait": .always, "confirm": .always, "remember": .always, "read_topic": .always, "add_voice_correction": .always,
        "ref_lista": .always, "ref_apagar": .always,
    ]

    public func enabled(_ group: HandsGroup) -> Bool {
        switch group {
        case .screen: seeScreen
        case .input: mouseKeyboard
        case .apps: apps
        case .always: true
        }
    }

    public func allowedHandsTools() -> [String] {
        Self.handsTools.filter { enabled($0.value) }.map(\.key).sorted()
    }

    public func builtinTools() -> [String] {
        web ? ["WebSearch", "WebFetch"] : []
    }

    public func allowedTools(connectorTools: [String: [String]]) -> [String] {
        var out = allowedHandsTools().map { "mcp__maos__\($0)" } + builtinTools()
        for server in connectorTools.keys.sorted() {
            let tools = connectorTools[server] ?? []
            switch connectors[server] ?? .off {
            case .off: continue
            case .read: out += tools.filter { !isWriteTool($0) }.map { "mcp__\(server)__\($0)" }
            case .readWrite: out += tools.map { "mcp__\(server)__\($0)" }
            }
        }
        return out
    }

    // Campos ausentes num arquivo antigo usam o padrão.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Permissions()
        seeScreen = try c.decodeIfPresent(Bool.self, forKey: .seeScreen) ?? d.seeScreen
        mouseKeyboard = try c.decodeIfPresent(Bool.self, forKey: .mouseKeyboard) ?? d.mouseKeyboard
        apps = try c.decodeIfPresent(Bool.self, forKey: .apps) ?? d.apps
        web = try c.decodeIfPresent(Bool.self, forKey: .web) ?? d.web
        connectors = try c.decodeIfPresent([String: ConnectorGrant].self, forKey: .connectors) ?? d.connectors
        forbiddenApps = try c.decodeIfPresent([String].self, forKey: .forbiddenApps) ?? d.forbiddenApps
        confirmBefore = try c.decodeIfPresent(Bool.self, forKey: .confirmBefore) ?? d.confirmBefore
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? d.model
        effort = try c.decodeIfPresent(String.self, forKey: .effort) ?? d.effort
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone) ?? d.microphone
        sessionLimitMB = try c.decodeIfPresent(Int.self, forKey: .sessionLimitMB) ?? d.sessionLimitMB
    }

    public static func load(from url: URL) -> Permissions {
        guard let data = try? Data(contentsOf: url),
              let p = try? JSONDecoder().decode(Permissions.self, from: data) else { return Permissions() }
        return p
    }

    public func save(to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
