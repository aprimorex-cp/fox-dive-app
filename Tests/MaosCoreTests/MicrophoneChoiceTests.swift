import Foundation
import Testing
@testable import MaosCore

// Pedido do usuário: "selecionar um microfone específico ... quando eu coloquei o fone de ouvido, ele não funcionou".
let mics = [AudioInput(uid: "BuiltIn", name: "Microfone (MacBook Air)"), AudioInput(uid: "AirPods-123", name: "AirPods do usuário")]

@Test func emptyChoiceUsesTheSystemMicrophone() {
    #expect(chooseMicrophone(saved: "", available: mics) == nil)
}

@Test func savedMicrophoneIsUsedWhenConnected() {
    #expect(chooseMicrophone(saved: "AirPods-123", available: mics) == mics[1])
}

// Fone escolhido mas desconectado: usa o microfone do sistema em vez de ficar mudo.
@Test func disconnectedMicrophoneFallsBackToSystem() {
    #expect(chooseMicrophone(saved: "Fone-sumiu", available: mics) == nil)
}

@Test func microphoneChoiceIsSavedAndOldFilesLoad() throws {
    #expect(try JSONDecoder().decode(Permissions.self, from: Data("{}".utf8)).microphone == "")
    var p = Permissions()
    p.microphone = "AirPods-123"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: url) }
    try p.save(to: url)
    #expect(Permissions.load(from: url).microphone == "AirPods-123")
}
