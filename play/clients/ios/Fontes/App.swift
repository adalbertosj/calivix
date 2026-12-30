// Calivix para iPhone/iPad, nativo: servidor e entrada, biblioteca e (nas próximas etapas) o player, o Ao vivo e as TVs.
import SwiftUI
import AVFoundation

@main
struct CalivixApp: App {
    @StateObject private var estado = Estado()
    @Environment(\.scenePhase) private var fase
    #if targetEnvironment(macCatalyst)
    @StateObject private var atualizacao = Atualizacao()
    @UIApplicationDelegateAdaptor(DelegadoMac.self) private var delegado
    #endif

    init() {
        // som com a chave do silencioso ligada, continuando em segundo plano (miniatura e AirPlay)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environmentObject(estado)
                .preferredColorScheme(.dark)
                .tint(Cor.acento)
                .task { _ = CaboDeRede.shared; await estado.iniciar() }
                #if targetEnvironment(macCatalyst)
                // Mac: botões sem a moldura cinza do AppKit (o desenho é o mesmo do iPad), janela com tamanho mínimo
                // e aviso de versão nova (ao entrar no servidor e a cada 6 h)
                .buttonStyle(.borderless)
                .modifier(AvisoAtualizacao(a: atualizacao))
                .onAppear { JanelaMac.ajustar() }
                .onChange(of: estado.mostrarPlayer) { _, v in JanelaMac.video = v }
                .task(id: estado.tela) { if estado.tela == .biblioteca { await atualizacao.verificar() } }
                #endif
        }
        .onChange(of: fase) { _, f in
            // voltou para o app: catálogo e progresso novos (como a página faz no visibilitychange)
            if f == .active && !estado.mostrarPlayer { Task { await estado.recarregar() } }
            #if targetEnvironment(macCatalyst)
            if f == .active { Task { await atualizacao.verificar() } }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .commands { MenusMac(estado: estado, atualizacao: atualizacao) }
        #else
        .commands { MenuControle() }
        #endif
    }
}

struct Raiz: View {
    @EnvironmentObject var estado: Estado
    var body: some View {
        ZStack {
            CenaVidro(marca: true).ignoresSafeArea()
            switch estado.tela {
            case .carregando: ProgressView().controlSize(.large)
            case .servidor(let erro): TelaServidor(erro: erro)
            case .entrada(let criar): TelaEntrada(criar: criar)
            case .biblioteca: TelaBiblioteca()
            }
        }
        .overlay(alignment: .bottom) {
            if let a = estado.aviso {
                Text(a).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 10)
                    .placaFlutuante()
                    .padding(.bottom, 24).padding(.horizontal, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { estado.aviso = nil }
            }
        }
        .animation(.easeOut(duration: 0.2), value: estado.aviso)
        .fullScreenCover(isPresented: $estado.mostrarPlayer) {
            Group {
                if let r = estado.reprodutor { TelaPlayer(rep: r) } else if let t = estado.noAr { TelaNoAr(t: t) } else if let c = estado.naMao { TelaNaMao(c: c) }
            }
            // passado de propósito: no Mac (macOS 27) a tela apresentada não herda o objeto e o app fechava ao abrir o vídeo
            .environmentObject(estado)
            // Esc fecha o vídeo (como a seta de voltar), com o controle aberto ou fechado: o Voltar do aparelho é o Tab
            .background { Button("Fechar") { estado.fecharPlayer() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        }
    }
}

/// Logotipo + nome (telas de servidor e entrada)
struct Marca: View {
    var body: some View {
        HStack(spacing: 14) {
            Image("Marca").resizable().frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text("Calivix").font(.system(size: 26, weight: .bold))
                Text("Seus vídeos, em qualquer tela").font(.subheadline).foregroundStyle(Cor.fraco)
            }
            Spacer()
        }
    }
}

/// Campo no estilo da página (fundo escuro, borda)
struct Campo<C: View>: View {
    let titulo: String
    @ViewBuilder let conteudo: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.subheadline).foregroundStyle(Cor.fraco)
            conteudo()
                .padding(.horizontal, 14).padding(.vertical, 13)
                .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.18)))
        }
    }
}

struct BotaoPrincipal: View {
    let titulo: String
    var ocupado = false
    let acao: () -> Void
    var body: some View {
        Button(action: acao) {
            HStack { if ocupado { ProgressView().tint(.black) }; Text(titulo).fontWeight(.semibold) }
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                .background(Cor.acento.opacity(0.9), in: RoundedRectangle(cornerRadius: 16)).vidro(RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(EstiloVidro())
        .disabled(ocupado)
    }
}

// ---------- endereço do servidor ----------
struct TelaServidor: View {
    @EnvironmentObject var estado: Estado
    let erro: String?
    @State private var endereco = ""
    @State private var msg: String?
    @State private var indo = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Marca().padding(.bottom, 8)
                Text(erro == nil
                     ? "Qual é o endereço do servidor do Calivix? Use o endereço da Tailnet para assistir de qualquer lugar (com o Tailscale ligado)."
                     : "O servidor do Calivix não respondeu. Confira se o Tailscale está ligado neste aparelho (ou se ele está na rede de casa), ou troque o endereço.")
                    .foregroundStyle(Cor.fraco)
                Campo(titulo: "Endereço do servidor") {
                    TextField(Api.padrao, text: $endereco)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.go).onSubmit(conectar)
                }
                if let m = msg ?? erro { Text(m).font(.subheadline).foregroundStyle(Cor.vermelho) }
                BotaoPrincipal(titulo: "Conectar", ocupado: indo, acao: conectar)
            }
            .frame(maxWidth: 420).padding(.horizontal, 24).padding(.top, 80)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { endereco = estado.api.servidor.isEmpty ? Api.padrao : estado.api.servidor }
        // a falha costuma ser passageira (Tailscale acordando): tenta de novo sozinho a cada 3 s
        .task(id: erro) {
            guard erro != nil, !estado.api.servidor.isEmpty else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !indo, (try? Api.normalizar(endereco)) == estado.api.servidor else { continue }
                if (try? await estado.api.situacao()) != nil { await estado.iniciar(); return }
            }
        }
    }

    func conectar() {
        msg = nil
        do {
            let s = try Api.normalizar(endereco)
            indo = true
            Task {
                defer { indo = false }
                do {
                    _ = try await estado.api.situacao(s)
                    if s != estado.api.servidor { estado.api.token = "" }
                    estado.api.servidor = s
                    await estado.iniciar()
                } catch { msg = error.localizedDescription }
            }
        } catch { msg = error.localizedDescription }
    }
}

// ---------- senha ----------
struct TelaEntrada: View {
    @EnvironmentObject var estado: Estado
    let criar: Bool
    @State private var senha = ""
    @State private var senha2 = ""
    @State private var aparelho = Api.nomeAparelho
    @State private var msg: String?
    @State private var indo = false
    @FocusState private var foco: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Marca().padding(.bottom, 8)
                Text(criar ? "Crie a senha que os seus aparelhos vão usar para entrar." : "Entre com a senha do Calivix.").foregroundStyle(Cor.fraco)
                Campo(titulo: "Senha") {
                    SecureField("", text: $senha).textContentType(.password).focused($foco).submitLabel(.go).onSubmit(entrar)
                }
                if criar { Campo(titulo: "Repita a senha") { SecureField("", text: $senha2).textContentType(.newPassword) } }
                Campo(titulo: "Nome deste aparelho") { TextField("", text: $aparelho).autocorrectionDisabled() }
                if let m = msg { Text(m).font(.subheadline).foregroundStyle(Cor.vermelho) }
                BotaoPrincipal(titulo: criar ? "Criar senha e entrar" : "Entrar", ocupado: indo, acao: entrar)
                Button("Trocar o endereço do servidor") { estado.tela = .servidor(erro: nil) }
                    .foregroundStyle(Cor.fraco).frame(maxWidth: .infinity)
                Text(estado.api.servidor).font(.footnote).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 420).padding(.horizontal, 24).padding(.top, 80)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { foco = true }
    }

    func entrar() {
        if criar && senha != senha2 { msg = "As senhas não são iguais"; return }
        msg = nil; indo = true
        let nome = aparelho.trimmingCharacters(in: .whitespaces)
        Task {
            defer { indo = false }
            do {
                try await estado.api.entrar(senha: senha, aparelho: nome.isEmpty ? Api.nomeAparelho : nome, criar: criar)
                await estado.iniciar()
            } catch { msg = error.localizedDescription }
        }
    }
}
