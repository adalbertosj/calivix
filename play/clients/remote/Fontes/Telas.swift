// Telas do Calivix Remote: entrar no servidor do Calivix Play, o controle e a escolha do aparelho.
import SwiftUI

enum Cor {
    static let fundo = Color(red: 0.043, green: 0.063, blue: 0.133)      // #0b1022
    static let cartao = Color(red: 0.078, green: 0.102, blue: 0.200)     // #141a33
    static let cartao2 = Color(red: 0.106, green: 0.133, blue: 0.259)    // #1b2242
    static let linha = Color(red: 0.149, green: 0.188, blue: 0.310)      // #26304f
    static let fraco = Color(red: 0.580, green: 0.639, blue: 0.722)      // #94a3b8
    static let acento = Color(red: 0.961, green: 0.620, blue: 0.043)     // #f59e0b
    static let vermelho = Color(red: 0.898, green: 0.282, blue: 0.302)   // #e5484d
    static let grad = LinearGradient(colors: [Color(red: 0.957, green: 0.247, blue: 0.369), acento, Color(red: 0.133, green: 0.827, blue: 0.933)], startPoint: .bottomLeading, endPoint: .topTrailing)
}

@main
struct CalivixRemoteApp: App {
    @StateObject private var m = Modelo()
    @Environment(\.scenePhase) private var fase
    var body: some Scene {
        WindowGroup {
            Group { if m.entrou { ControleView() } else { EntrarView() } }
                .environmentObject(m)
                .preferredColorScheme(.dark)
                .tint(Cor.acento)
        }
        .onChange(of: fase) { _, f in if f == .active, m.entrou { m.iniciar() } else if f == .background { m.parar() } }
    }
}

// ---------- entrar ----------
struct EntrarView: View {
    @EnvironmentObject var m: Modelo
    @State private var servidor = Api.shared.servidor.isEmpty ? "" : Api.shared.servidor
    @State private var senha = ""
    @State private var erro: String?
    @State private var indo = false
    var body: some View {
        ZStack {
            Cor.fundo.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Image("Marca").resizable().scaledToFit().frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 16))
                Text("Calivix Remote").font(.largeTitle.bold())
                Text("O controle remoto das suas TVs, pelo Calivix Play do seu Umbrel. Funciona em casa e de fora, com o Tailscale.")
                    .foregroundStyle(Cor.fraco)
                campo("Servidor do Calivix Play", texto: $servidor, dica: "100.67.135.90:8798")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Senha do Calivix Play").font(.footnote).foregroundStyle(Cor.fraco)
                    SecureField("", text: $senha).textContentType(.password).padding(12)
                        .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 10)).onSubmit(entrar)
                }
                if let erro { Text(erro).font(.footnote).foregroundStyle(Cor.vermelho) }
                Button(action: entrar) {
                    Text(indo ? "Entrando…" : "Entrar").bold().frame(maxWidth: .infinity).padding(.vertical, 12)
                }.buttonStyle(.borderedProminent).disabled(indo || servidor.isEmpty || senha.isEmpty)
            }.padding(24).frame(maxWidth: 440)
        }
    }
    private func campo(_ r: String, texto: Binding<String>, dica: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r).font(.footnote).foregroundStyle(Cor.fraco)
            TextField(dica, text: texto).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(12).background(Cor.cartao, in: RoundedRectangle(cornerRadius: 10))
        }
    }
    private func entrar() {
        indo = true; erro = nil
        Task {
            do { try await Api.shared.entrar(servidor: servidor, senha: senha); m.entrou = true; m.iniciar() }
            catch { erro = error.localizedDescription }
            indo = false
        }
    }
}

// ---------- botão que repete enquanto o dedo fica nele ----------
struct BotaoTecla<Rotulo: View>: View {
    let repete: Bool
    let acao: () -> Void
    @ViewBuilder let rotulo: () -> Rotulo
    @State private var apertado = false
    @State private var timer: Timer?
    var body: some View {
        rotulo()
            .scaleEffect(apertado ? 0.92 : 1).animation(.easeOut(duration: 0.08), value: apertado)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !apertado else { return }
                    apertado = true; acao()
                    if repete {
                        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { _ in acao() }
                        }
                    }
                }
                .onEnded { _ in apertado = false; timer?.invalidate(); timer = nil })
            .onDisappear { timer?.invalidate() }
    }
}

struct Redondo: View {
    let icone: String; var cor: Color = Cor.cartao2; var tam: CGFloat = 56
    var body: some View {
        Image(systemName: icone).font(.system(size: tam * 0.36, weight: .semibold))
            .frame(width: tam, height: tam).background(cor, in: Circle())
            .overlay(Circle().stroke(Cor.linha, lineWidth: 1))
    }
}

// ---------- controle ----------
struct ControleView: View {
    @EnvironmentObject var m: Modelo
    @State private var escolher = false
    private let repete: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "REWIND", "FORWARD"]

    var body: some View {
        ZStack {
            Cor.fundo.ignoresSafeArea()
            if let s = m.situacao, !s.ligado {
                aviso("O Calivix Play ainda não está ligado ao Calivix.", "Abra o No Ar no Calivix Play, toque em Controle remoto e digite a senha do Calivix uma vez.")
            } else if let a = m.atual, a.pronto {
                ScrollView { controle(a).padding(.horizontal, 20).padding(.bottom, 24) }
            } else if m.situacao != nil {
                aviso("Nenhum aparelho pronto.", "Escolha um aparelho e pareie: a TV mostra um código para você digitar aqui.") { escolher = true }
            } else if let e = m.erro {
                aviso("Sem conexão", e) { Task { await m.atualizar() } }
            } else { ProgressView() }
        }
        .safeAreaInset(edge: .top) { topo }
        .overlay(alignment: .bottom) {
            if let t = m.aviso {
                Text(t).font(.footnote).padding(12).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12))
                    .padding().onTapGesture { m.aviso = nil }
            }
        }
        .sheet(isPresented: $escolher) { AparelhosView().environmentObject(m).presentationDetents([.medium, .large]) }
        .onAppear { m.iniciar() }
    }

    private var topo: some View {
        HStack(spacing: 12) {
            Button { escolher = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.atual?.nome ?? "Escolher aparelho").font(.title3.bold()).lineLimit(1)
                        Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Cor.fraco)
                    }
                    Text(situacao).font(.footnote).foregroundStyle(Cor.fraco).lineLimit(1)
                }
            }.buttonStyle(.plain)
            Spacer()
            if let a = m.atual, a.pronto {
                BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { Redondo(icone: "power", cor: Cor.vermelho, tam: 48) }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10).background(Cor.fundo)
    }
    private var situacao: String {
        var p: [String] = []
        if let pl = m.placaDoAtual { p.append(pl.assistindo > 0 ? "No ar: \(pl.nome)" : "Placa \(pl.nome)") }
        if let e = m.atual?.estado {
            if e.ligada == false { p.append("Em espera") }
            if let v = e.volume { p.append(e.mudo == true ? "Mudo" : "Volume \(v)") }
        }
        if m.atual?.metodo == "adb" { p.append("pelo ADB") }
        return p.isEmpty ? "Pronto" : p.joined(separator: " · ")
    }

    @ViewBuilder private func controle(_ a: Aparelho) -> some View {
        VStack(spacing: 22) {
            dpad.padding(.top, 8)
            HStack(spacing: 28) {
                tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("MENU", "line.3.horizontal")
            }
            HStack(alignment: .center, spacing: 28) {
                par("VOL", menos: ("VOL_DOWN", "speaker.minus"), mais: ("VOL_UP", "speaker.plus"))
                VStack(spacing: 18) { tecla("MUTE", "speaker.slash"); tecla("PLAY_PAUSE", "playpause") }
                par("CANAL", menos: ("CH_DOWN", "chevron.down"), mais: ("CH_UP", "chevron.up"))
            }
            HStack(spacing: 20) {
                tecla("REWIND", "backward", tam: 48); tecla("FORWARD", "forward", tam: 48)
                tecla("INPUT", "tv", tam: 48); tecla("SETTINGS", "gearshape", tam: 48)
            }
            if let apps = a.apps, !apps.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(apps, id: \.pacote) { app in
                        Button { m.abrir(app.pacote) } label: {
                            Text(app.nome).font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 14)
                                .background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Cor.linha))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var dpad: some View {
        let d: CGFloat = 250
        return ZStack {
            Circle().fill(Cor.cartao).overlay(Circle().stroke(Cor.grad, lineWidth: 3))
            seta("UP", "chevron.up").offset(y: -d * 0.33)
            seta("DOWN", "chevron.down").offset(y: d * 0.33)
            seta("LEFT", "chevron.left").offset(x: -d * 0.33)
            seta("RIGHT", "chevron.right").offset(x: d * 0.33)
            BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                Text("OK").font(.title2.bold()).frame(width: 96, height: 96).background(Cor.cartao2, in: Circle()).overlay(Circle().stroke(Cor.linha))
            }
        }.frame(width: d, height: d)
    }
    private func seta(_ t: String, _ i: String) -> some View {
        BotaoTecla(repete: true, acao: { m.tecla(t) }) {
            Image(systemName: i).font(.system(size: 26, weight: .bold)).frame(width: 70, height: 70)
        }
    }
    private func tecla(_ t: String, _ i: String, tam: CGFloat = 56) -> some View {
        BotaoTecla(repete: repete.contains(t), acao: { m.tecla(t) }) { Redondo(icone: i, tam: tam) }
    }
    private func par(_ rotulo: String, menos: (String, String), mais: (String, String)) -> some View {
        VStack(spacing: 6) {
            BotaoTecla(repete: true, acao: { m.tecla(mais.0) }) { Image(systemName: mais.1).font(.title3.bold()).frame(width: 60, height: 54) }
            Text(rotulo).font(.caption2.bold()).foregroundStyle(Cor.fraco)
            BotaoTecla(repete: true, acao: { m.tecla(menos.0) }) { Image(systemName: menos.1).font(.title3.bold()).frame(width: 60, height: 54) }
        }
        .padding(.vertical, 6).background(Cor.cartao2, in: Capsule()).overlay(Capsule().stroke(Cor.linha))
    }
    private func aviso(_ t: String, _ d: String, acao: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            Text(t).font(.headline)
            Text(d).font(.subheadline).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
            if let acao { Button("Continuar", action: acao).buttonStyle(.bordered).padding(.top, 6) }
        }.padding(30)
    }
}

// ---------- aparelhos ----------
struct AparelhosView: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    @State private var pareando: String?
    @State private var codigo = ""
    @State private var erro: String?
    @State private var ocupado = false

    var body: some View {
        NavigationStack {
            List {
                if let p = m.noAr, let id = p.aparelho, let a = m.aparelhos.first(where: { $0.id == id }) {
                    Section("No ar agora") {
                        linha(a, detalhe: "Ligado na placa \(p.nome)")
                    }
                }
                Section("Aparelhos") {
                    ForEach(m.aparelhos) { a in linha(a, detalhe: [a.local, a.modelo, a.endereco].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")) }
                }
                if m.escolhido != nil {
                    Section { Button("Seguir o que está no ar") { m.usar(nil); fechar() } }
                        footer: { Text("Sem escolha, o controle vai para o aparelho ligado na placa que alguém está assistindo no No Ar.") }
                }
                Section { Button("Sair do servidor", role: .destructive) { m.sair() } }
                    footer: { Text(Api.shared.servidor) }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            .navigationTitle("Aparelhos").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { fechar() } } }
            .alert("Código da TV", isPresented: Binding(get: { pareando != nil }, set: { if !$0 { pareando = nil } })) {
                TextField("A1B2C3", text: $codigo).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Confirmar") { confirmar() }
                Button("Cancelar", role: .cancel) { pareando = nil }
            } message: { Text("Digite o código de 6 caracteres que apareceu na tela da TV.") }
            .alert("Não deu certo", isPresented: Binding(get: { erro != nil }, set: { if !$0 { erro = nil } })) { Button("OK") {} } message: { Text(erro ?? "") }
        }
    }

    private func linha(_ a: Aparelho, detalhe: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.nome).bold()
                if !detalhe.isEmpty { Text(detalhe).font(.footnote).foregroundStyle(Cor.fraco) }
                Text(a.pronto ? (a.metodo == "adb" ? "Pelo ADB" : "Pareado") : "Não pareado").font(.caption).foregroundStyle(a.pronto ? Cor.fraco : Cor.acento)
            }
            Spacer()
            if a.metodo == "v2" {
                Button(a.pronto ? "Parear de novo" : "Parear") { parear(a) }.buttonStyle(.bordered).font(.footnote).disabled(ocupado)
            }
            if a.pronto {
                Button("Controlar") { m.usar(a); fechar() }.buttonStyle(.borderedProminent).font(.footnote)
            }
        }
    }
    private func parear(_ a: Aparelho) {
        ocupado = true
        Task {
            do { try await Api.shared.parear(a.id); codigo = ""; pareando = a.id }
            catch { erro = error.localizedDescription }
            ocupado = false
        }
    }
    private func confirmar() {
        guard let id = pareando else { return }
        Task {
            do { _ = try await Api.shared.codigo(id, codigo); pareando = nil; await m.atualizar(); m.usar(m.aparelhos.first { $0.id == id }); fechar() }
            catch { pareando = nil; erro = error.localizedDescription }
        }
    }
}
