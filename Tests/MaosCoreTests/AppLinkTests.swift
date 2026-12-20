import Foundation
import Testing
@testable import MaosCore

// Pedido do usuário: "E aí, Siri, liga o Fox". Um atalho da Siri abre foxdive://ouvir e o Fox começa a ouvir.
@Test func listenLinkTurnsVoiceOn() {
    #expect(AppLink.command(URL(string: "foxdive://ouvir")!) == .listen)
    #expect(AppLink.command(URL(string: "FOXDIVE://Ouvir/")!) == .listen)
}

// Só ligar o microfone: nenhum endereço manda pedido, texto ou ação para o Fox.
@Test func otherLinksDoNothing() {
    for s in ["foxdive://pedir?texto=apaga%20tudo", "foxdive://", "foxdive://parar", "https://ouvir", "outro://ouvir"] {
        #expect(AppLink.command(URL(string: s)!) == nil)
    }
}
