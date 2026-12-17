import Foundation

/// Um microfone do Mac: o id estável (UID do Core Audio) e o nome que aparece nos Ajustes.
public struct AudioInput: Equatable, Hashable, Sendable {
    public let uid: String
    public let name: String
    public init(uid: String, name: String) {
        self.uid = uid
        self.name = name
    }
}

/// Qual microfone usar: o escolhido, se estiver conectado; senão nil (o microfone do sistema).
public func chooseMicrophone(saved: String, available: [AudioInput]) -> AudioInput? {
    guard !saved.isEmpty else { return nil }
    return available.first { $0.uid == saved }
}
