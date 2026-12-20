import Foundation

/// Endereços que abrem o app por fora (atalho da Siri, app Atalhos).
/// Só existe ligar o microfone: nenhum endereço manda pedido, texto ou ação ao Fox,
/// para que uma página ou outro app não consiga mandar o Fox fazer nada.
public enum AppLink: Equatable, Sendable {
    case listen

    public static let scheme = "foxdive"

    public static func command(_ url: URL) -> AppLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let name = (url.host ?? "").lowercased()
        guard url.query == nil, url.path.isEmpty || url.path == "/" else { return nil }
        return name == "ouvir" ? .listen : nil
    }
}
