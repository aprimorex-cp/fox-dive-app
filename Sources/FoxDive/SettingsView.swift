import AppKit
import MaosCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var c: Controller
    @State private var p = Permissions()
    @State private var forbidden = ""
    @State private var servers: [String] = []
    @State private var tick = 0
    @State private var mics: [AudioInput] = []
    @State private var sessionsMB = 0
    @State private var cleaned = ""

    var body: some View {
        Form {
            Section("O que o Claude pode fazer") {
                Toggle("Ver a tela", isOn: $p.seeScreen)
                Toggle("Usar mouse e teclado", isOn: $p.mouseKeyboard)
                Toggle("Abrir e fechar apps", isOn: $p.apps)
                Toggle("Pesquisar na web", isOn: $p.web)
                Toggle("Pedir confirmação antes de enviar, apagar, comprar ou postar", isOn: $p.confirmBefore)
            }
            Section {
                Picker("Modelo", selection: $p.model) {
                    ForEach(foxModels, id: \.id) { Text($0.label).tag($0.id) }
                }
                Picker("Esforço", selection: $p.effort) {
                    ForEach(foxEfforts, id: \.id) { Text($0.label).tag($0.id) }
                }
            } header: {
                Text("Modelo e esforço do Fox")
            } footer: {
                Text("Vale a partir do próximo pedido. Se ele estiver no meio de uma tarefa, a troca espera ela acabar.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Microfone", selection: $p.microphone) {
                    Text("O do sistema (Ajustes → Som)").tag("")
                    ForEach(mics, id: \.uid) { Text($0.name).tag($0.uid) }
                    // Escolhido antes, mas desconectado agora: continua na lista para não sumir a escolha.
                    if !p.microphone.isEmpty, !mics.contains(where: { $0.uid == p.microphone }) {
                        Text("Desconectado (usa o do sistema)").tag(p.microphone)
                    }
                }
                Button("Atualizar a lista") { mics = AudioDevices.inputs() }
            } header: {
                Text("Microfone do ditado")
            } footer: {
                Text("Se o microfone escolhido estiver desconectado, o Fox usa o do sistema. Conectar ou tirar um fone no meio da conversa não derruba mais o ditado.")
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Ocupando agora", value: "\(sessionsMB) MB")
                Picker("Limpar sozinho acima de", selection: $p.sessionLimitMB) {
                    Text("100 MB").tag(100)
                    Text("300 MB").tag(300)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1000)
                    Text("Nunca").tag(0)
                }
                HStack {
                    Button("Limpar sessões antigas agora") {
                        let n = SessionStore.clean(keep: SessionStore.current, limitMB: nil)
                        sessionsMB = SessionStore.totalMB()
                        cleaned = n == 0 ? "Nada para limpar." : "Apaguei \(n) sessões antigas."
                    }
                    if !cleaned.isEmpty { Text(cleaned).foregroundStyle(.secondary) }
                }
            } header: {
                Text("Sessões do Fox")
            } footer: {
                Text("Cada conversa do Fox fica guardada com os prints que ele tirou. A limpeza apaga as mais antigas e nunca a que está em uso. A memória e o vocabulário não são apagados.")
                    .foregroundStyle(.secondary)
            }
            Section("Conectores do Claude Code") {
                if servers.isEmpty { Text("Nenhum conector configurado.").foregroundStyle(.secondary) }
                ForEach(servers, id: \.self) { s in
                    Picker(s, selection: Binding(get: { p.connectors[s] ?? .off }, set: { p.connectors[s] = $0 })) {
                        Text("Desligado").tag(ConnectorGrant.off)
                        Text("Só ler").tag(ConnectorGrant.read)
                        Text("Ler e alterar").tag(ConnectorGrant.readWrite)
                    }
                }
            }
            Section("Apps proibidos (um id de app por linha)") {
                TextEditor(text: $forbidden).font(.system(.body, design: .monospaced)).frame(height: 90)
            }
            Section("Permissões do macOS") {
                row("Acessibilidade (mouse, teclado, ler janelas)", ok: Permits.accessibility(prompt: false)) { Permits.openAccessibility() }
                row("Gravação de Tela (ver a tela)", ok: Permits.screenRecording()) { Permits.openScreenRecording() }
            }
            HStack {
                Spacer()
                Button("Salvar") {
                    p.forbiddenApps = forbidden.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    c.save(p)
                    NSApp.keyWindow?.close()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .onAppear {
            sessionsMB = SessionStore.totalMB()
            p = c.permissions
            forbidden = p.forbiddenApps.joined(separator: "\n")
            servers = Controller.userServers().keys.sorted()
            mics = AudioDevices.inputs()
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in tick += 1 }
    }

    func row(_ title: String, ok: Bool, open: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(title)
            Spacer()
            if !ok { Button("Abrir Ajustes", action: open) }
        }
        .id(tick)
    }
}

struct HistoryView: View {
    @EnvironmentObject var c: Controller
    var body: some View {
        ScrollView {
            Text(c.history.isEmpty ? "Nada ainda." : c.history.joined(separator: "\n"))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .frame(width: 480, height: 420)
    }
}
