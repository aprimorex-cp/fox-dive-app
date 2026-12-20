import Foundation

/// O que o app sabe de um caminho antes de abri-lo.
public struct PathInfo: Sendable {
    public var isDirectory: Bool
    /// Id do app, quando o caminho é um pacote .app.
    public var appBundleId: String?
    public var isExecutable: Bool
    /// Id do app que o macOS usaria para abrir o arquivo.
    public var opensWithBundleId: String?
    public init(isDirectory: Bool, appBundleId: String?, isExecutable: Bool, opensWithBundleId: String?) {
        self.isDirectory = isDirectory
        self.appBundleId = appBundleId
        self.isExecutable = isExecutable
        self.opensWithBundleId = opensWithBundleId
    }
}

public enum Policy {
    static let names: [String: [String]] = [
        "com.apple.Terminal": ["terminal"],
        "com.googlecode.iterm2": ["iterm", "iterm2"],
        "com.apple.keychainaccess": ["acesso às chaves", "acesso as chaves", "keychain access"],
        "com.apple.systempreferences": ["ajustes do sistema", "system settings", "system preferences", "preferências do sistema"],
        "local.foxdive.mac": ["fox dive"],
        "com.apple.ScriptEditor2": ["editor de scripts", "script editor"],
        "com.apple.Automator": ["automator"],
        "com.apple.shortcuts": ["atalhos", "shortcuts"],
        "com.microsoft.VSCode": ["visual studio code", "code", "vs code", "vscode"],
        "com.apple.dt.Xcode": ["xcode"],
    ]

    /// Extensões que rodam comandos ao serem abertas.
    static let scriptExtensions: Set<String> = [
        "command", "terminal", "tool", "sh", "zsh", "bash", "csh", "ksh", "fish", "py", "rb", "pl", "php", "js",
        "scpt", "scptd", "applescript", "workflow", "shortcut", "action", "osax", "pkg", "mpkg", "jar", "itermcolors",
    ]

    public static func isWebURL(_ s: String) -> Bool {
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && u.host != nil
    }

    /// Motivo para recusar abrir um caminho, ou nil se pode abrir.
    public static func openPathRefusal(path: String, info: PathInfo, permissions: Permissions) -> String? {
        let forbidden = permissions.forbiddenApps
        if let id = info.appBundleId {
            return forbidden.contains(id) ? "Ação recusada: abrir \(path) é proibido." : nil
        }
        if info.isDirectory { return nil }
        let ext = (path as NSString).pathExtension.lowercased()
        if scriptExtensions.contains(ext) || info.isExecutable {
            return "Ação recusada: \(path) é um script ou programa; abrir isso rodaria comandos."
        }
        if let opener = info.opensWithBundleId, forbidden.contains(opener) {
            return "Ação recusada: \(path) abriria em um app proibido (\(opener))."
        }
        return nil
    }

    /// A pasta do app guarda as permissões do Fox, o token das mãos, o caderno e o vocabulário.
    /// O Fox nunca a abre: o caderno e o vocabulário têm ferramentas próprias.
    public static func isProtectedPath(_ path: String) -> Bool {
        let full = (path as NSString).expandingTildeInPath.lowercased()
        let folder = (NSHomeDirectory() + "/Library/Application Support/FoxDive").lowercased()
        return full == folder || full.hasPrefix(folder + "/")
    }

    /// Recusa de `ref_guardar` com um app proibido na frente. Checada antes da captura e de novo antes de gravar.
    public static func referenceSaveRefusal(frontmostBundleId: String?, permissions: Permissions) -> String? {
        guard let id = frontmostBundleId, permissions.forbiddenApps.contains(id) else { return nil }
        return "Não guardei: o app da frente (\(id)) é proibido."
    }

    /// `ref_apagar` só apaga com o "Sim." puro do confirm: apagar não tem volta, e uma ressalva precisa ser lida antes.
    /// Qualquer outra resposta guarda a referência e devolve o que o usuário disse; nil quando pode apagar.
    public static func referenceDeleteRefusal(reply: String) -> String? {
        reply == confirmReplyText(.yes(note: nil)) ? nil : "Não apaguei. Resposta do usuário: " + reply
    }

    /// Apps que a captura das referências não desenha: o próprio app e todo app proibido aberto,
    /// mesmo atrás de outro (assim nada dele chega a uma referência guardada).
    public static func referenceCaptureExclusions(running: [String?], ownBundleId: String?, permissions: Permissions) -> Set<String> {
        var out = Set(running.compactMap { $0 }.filter { permissions.forbiddenApps.contains($0) })
        if let ownBundleId { out.insert(ownBundleId) }
        return out
    }

    public static func isForbidden(appName: String, permissions: Permissions) -> Bool {
        var n = appName.lowercased().trimmingCharacters(in: .whitespaces)
        if n.hasSuffix(".app") { n.removeLast(4) }
        n = (n as NSString).lastPathComponent
        return permissions.forbiddenApps.contains { id in
            id.lowercased() == n || (names[id] ?? []).contains(n) || id.lowercased().hasSuffix("." + n)
        }
    }

    public static func check(
        tool: String, args: [String: Any], frontmostBundleId: String?, permissions: Permissions, stopped: Bool
    ) -> String? {
        if stopped { return "O usuário assumiu o controle. Pare e espere um novo pedido." }
        guard let group = Permissions.handsTools[tool] else { return "Ferramenta desconhecida: \(tool)." }
        if !permissions.enabled(group) { return "Permissão desligada pelo usuário: \(group.label)." }
        if group == .input, let front = frontmostBundleId, permissions.forbiddenApps.contains(front) {
            return "Ação recusada: o app da frente (\(front)) é proibido."
        }
        if tool == "open_app", let name = args["name"] as? String, isProtectedPath(name) {
            return "Ação recusada: a pasta do app é protegida. Para o vocabulário use add_voice_correction; para lições, remember."
        }
        if tool == "open_app", let name = args["name"] as? String, isForbidden(appName: name, permissions: permissions) {
            return "Ação recusada: abrir \(name) é proibido."
        }
        return nil
    }
}
