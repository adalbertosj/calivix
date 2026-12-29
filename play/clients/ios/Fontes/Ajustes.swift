// Ajustes deste aparelho: qualidade, legendas, nome do aparelho, servidor e sair.
import SwiftUI

let QUAL_NOMES = ["auto": "Automática", "original": "Original", "1080": "1080p", "720": "720p", "480": "480p", "360": "360p"]

struct TelaAjustes: View {
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var fechar
    @AppStorage("qualidade") private var qualidade = "auto"
    @AppStorage("legendas") private var legendas = true
    @AppStorage("tamLegenda") private var tamLegenda = "m"
    @State private var nome = ""
    @State private var confirmarSaida = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Qualidade do vídeo", selection: $qualidade) {
                        ForEach(["auto", "original"] + (estado.cat?.qualidades ?? ["1080", "720", "480", "360"]), id: \.self) { Text(QUAL_NOMES[$0] ?? $0).tag($0) }
                    }
                } footer: { Text("Automática mede a conexão e baixa a qualidade se o vídeo travar.") }
                Section {
                    Toggle("Mostrar legendas quando houver", isOn: $legendas)
                    Picker("Tamanho da legenda", selection: $tamLegenda) {
                        Text("Pequena").tag("p"); Text("Média").tag("m"); Text("Grande").tag("g")
                    }
                }
                Section { EscolhaVisual() } footer: { Text("O desenho em vidro dos botões e a luz de cada toque, no app e no controle remoto.") }
                Section("Nome deste aparelho (aparece em \"Continuar\")") {
                    TextField("Nome", text: $nome).autocorrectionDisabled()
                }
                Section {
                    Button("Trocar o servidor") { fechar(); estado.tela = .servidor(erro: nil) }
                    Button("Sair", role: .destructive) { confirmarSaida = true }
                } footer: {
                    let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                    Text("App \(app) · Servidor \(estado.cat?.versao ?? "") · \(estado.api.servidor)")
                }
            }
            .scrollContentBackground(.hidden).background { CenaVidro(marca: true).ignoresSafeArea() }
            .navigationTitle("Ajustes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { salvar() } } }
            .confirmationDialog("Sair deste aparelho?", isPresented: $confirmarSaida, titleVisibility: .visible) {
                Button("Sair", role: .destructive) { fechar(); Task { await estado.sair() } }
            }
        }
        .onAppear { nome = estado.eu }
    }

    func salvar() {
        let n = nome.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != estado.eu {
            Task {
                do { estado.eu = try await estado.api.renomearAparelho(n) } catch { estado.mostrar(error) }
            }
        }
        fechar()
    }
}
