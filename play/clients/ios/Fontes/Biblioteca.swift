// Biblioteca: abas (Continuar, Todos, Pastas, Ao vivo, TVs, categorias), grade de vídeos com miniatura, busca,
// "Tocando agora em outro aparelho" e o menu de cada vídeo. Mesma lógica de play/server/public/app/app.js.
import SwiftUI

/// Pedidos dos cartões que abrem janelas (ficam na raiz da navegação, valem também dentro de uma pasta)
final class Acoes: ObservableObject {
    @Published var escolher: Video?
    @Published var renomear: Video?
    @Published var categorias: Video?
}

struct TelaBiblioteca: View {
    @EnvironmentObject var estado: Estado
    @StateObject private var acoes = Acoes()
    @StateObject private var tvs = GestaoTVs()
    @State private var ajustes = false
    @State private var novoNome = ""

    var body: some View {
        NavigationStack(path: $tvs.caminho) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if estado.busca.trimmingCharacters(in: .whitespaces).isEmpty {
                        BarraAbas()
                        AgoraEmOutro()
                        conteudo
                    } else {
                        let l = estado.achados
                        if l.isEmpty { Vazio(texto: "Nada encontrado.") } else { Grade(videos: l) }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .refreshable { await estado.recarregar() }
            .background { CenaVidro(marca: true).ignoresSafeArea() }
            .navigationTitle("Calivix")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Image("Marca").resizable().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 7))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { ajustes = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Ajustes")
                }
            }
            .searchable(text: $estado.busca, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
            .navigationDestination(for: Pasta.self) { p in TelaPasta(pasta: p) }
            .navigationDestination(for: RotaTV.self) { r in DestinoTV(rota: r) }
        }
        .avisosTVs(tvs)
        .environmentObject(acoes)
        .environmentObject(tvs)
        .sheet(isPresented: $ajustes) { TelaAjustes().environmentObject(estado) }
        .sheet(item: $acoes.categorias) { v in TelaCategorias(video: v).environmentObject(estado) }
        // Continuar ou começar de novo
        .confirmationDialog(acoes.escolher?.titulo ?? "", isPresented: Binding(get: { acoes.escolher != nil }, set: { if !$0 { acoes.escolher = nil } }),
                            titleVisibility: .visible, presenting: acoes.escolher) { v in
            let p = estado.prog[v.id]
            Button("Continuar de \(Texto.tempo(p?.posicao))") { estado.tocar(v, de: p?.posicao ?? 0) }
            Button("Assistir do começo") { estado.tocar(v, de: 0) }
            Button("Cancelar", role: .cancel) {}
        } message: { v in
            if let p = estado.prog[v.id] { Text("Parou em \(p.aparelho ?? "outro aparelho"), \(Texto.quando(p.quando))") }
        }
        .alert("Novo nome", isPresented: Binding(get: { acoes.renomear != nil }, set: { if !$0 { acoes.renomear = nil } }), presenting: acoes.renomear) { v in
            TextField("Nome", text: $novoNome)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") { let n = novoNome; Task { await estado.renomear(v, n) } }
        }
        .onChange(of: acoes.renomear) { _, v in if let v { novoNome = v.titulo } }
    }

    @ViewBuilder var conteudo: some View {
        if estado.cat?.videos.isEmpty ?? true, estado.aba != .aoVivo, estado.aba != .tvs {
            Vazio(texto: "Nenhum vídeo ainda.", detalhe: "Escolha as pastas dos seus vídeos na página de gestão do Calivix no servidor.")
        } else {
            switch estado.aba {
            case .pastas: ListaPastas()
            case .aoVivo: AbaAoVivo()
            case .tvs: AbaTVs()
            default:
                let l = estado.lista(estado.aba)
                if l.isEmpty { Vazio(texto: "Nada por aqui.") } else { Grade(videos: l) }
            }
        }
    }
}

struct BarraAbas: View {
    @EnvironmentObject var estado: Estado
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(estado.abas, id: \.0) { (a, nome) in
                    let on = a == estado.aba
                    Button { estado.aba = a } label: {
                        Text(nome).font(.subheadline.weight(on ? .semibold : .regular))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .aba(on)
                    }.buttonStyle(EstiloVidro())
                }
            }
            .padding(.vertical, 6)
        }
    }
}

extension View {
    /// A cápsula de uma aba. A escolhida: vidro claro com o degradê do logotipo por baixo.
    func aba(_ on: Bool) -> some View {
        foregroundStyle(on ? Color(red: 0.043, green: 0.063, blue: 0.133) : .white.opacity(0.85))
            .background {
                if on { Capsule().fill(.white.opacity(0.9)).overlay(alignment: .bottom) { DegradeMarca().clipShape(Capsule()).frame(height: 2.5).padding(.horizontal, 18).padding(.bottom, 3) } }
            }
            .vidro(Capsule())
    }
}
/// O degradê do logotipo, da esquerda para a direita
struct DegradeMarca: View {
    var body: some View { LinearGradient(colors: [Color(red: 0.957, green: 0.247, blue: 0.369), Cor.acento, Color(red: 0.133, green: 0.827, blue: 0.933)], startPoint: .leading, endPoint: .trailing) }
}

struct Vazio: View {
    let texto: String
    var detalhe: String?
    var body: some View {
        VStack(spacing: 8) {
            Text(texto)
            if let d = detalhe { Text(d).font(.subheadline).foregroundStyle(Cor.fraco) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 60).padding(.horizontal, 20)
    }
}

/// "Tocando agora em <aparelho>": continua daqui, do ponto em que está lá.
struct AgoraEmOutro: View {
    @EnvironmentObject var estado: Estado
    var body: some View {
        if let (v, p) = estado.agoraEmOutro {
            HStack(spacing: 12) {
                Miniatura(id: v.id).frame(width: 96, height: 54).clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tocando agora em \(p.aparelho ?? "outro aparelho") · \(Texto.tempo(p.posicao))").font(.caption).foregroundStyle(Cor.fraco)
                    Text(v.titulo).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
                Spacer(minLength: 4)
                Button("Continuar aqui") { estado.tocar(v, de: p.posicao) }
                    .botaoSistema(principal: true)
            }
            .padding(10).placa(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

struct Grade: View {
    let videos: [Video]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14, alignment: .top)], spacing: 18) {
            ForEach(videos) { v in Cartao(video: v) }
        }
    }
}

struct Cartao: View {
    @EnvironmentObject var estado: Estado
    @EnvironmentObject var acoes: Acoes
    let video: Video

    var body: some View {
        let p = estado.prog[video.id]
        let pct: Double = {
            guard let p, let d = video.duracao, d > 0 else { return 0 }
            return p.concluido == true ? 1 : min(1, p.posicao / d)
        }()
        VStack(alignment: .leading, spacing: 6) {
            Miniatura(id: video.id)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    Text(Texto.duracao(video.duracao)).font(.caption2.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                        .padding(6).padding(.bottom, pct > 0 ? 4 : 0)
                }
                .overlay(alignment: .bottom) {
                    if pct > 0 {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(.white.opacity(0.25))
                                DegradeMarca().frame(width: g.size.width * pct)
                            }
                        }.frame(height: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12)).allowsHitTesting(false))
                .overlay(alignment: .topTrailing) { MenuVideo(video: video) { Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 34, height: 30).background(.black.opacity(0.55), in: Capsule()).padding(6) } }
            Text(video.titulo).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            Text(subtitulo(p)).font(.caption).foregroundStyle(Cor.fraco).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { abrir() }
        .contextMenu { ItensMenu(video: video) }
    }

    func subtitulo(_ p: Progresso?) -> String {
        if let p, p.concluido != true, p.posicao > 10 { return "Parou em \(Texto.tempo(p.posicao)) · \(p.aparelho ?? "")" }
        if p?.concluido == true { return "Assistido" }
        return video.pasta ?? ""
    }

    func abrir() {
        let p = estado.prog[video.id]
        if let p, p.concluido != true, p.posicao >= 15 { acoes.escolher = video } else { estado.tocar(video, de: 0) }
    }
}

/// Menu "…" do cartão
struct MenuVideo<L: View>: View {
    let video: Video
    @ViewBuilder let rotulo: () -> L
    var body: some View { Menu { ItensMenu(video: video) } label: { rotulo() }.menuStyle(.button).buttonStyle(.plain) }
}

struct ItensMenu: View {
    @EnvironmentObject var estado: Estado
    @EnvironmentObject var acoes: Acoes
    let video: Video
    var body: some View {
        let p = estado.prog[video.id]
        Button { estado.tocar(video, de: 0) } label: { Label("Assistir do começo", systemImage: "play") }
        Button { acoes.categorias = video } label: { Label("Categorias…", systemImage: "tag") }
        Button { acoes.renomear = video } label: { Label("Renomear…", systemImage: "pencil") }
        if p?.concluido == true {
            Button { Task { await estado.marcar(video, assistido: false) } } label: { Label("Marcar como não assistido", systemImage: "circle") }
        } else {
            Button { Task { await estado.marcar(video, assistido: true) } } label: { Label("Marcar como assistido", systemImage: "checkmark.circle") }
        }
        if let p, p.concluido != true {
            Button { Task { await estado.marcar(video, assistido: false) } } label: { Label("Tirar de \"Continuar\"", systemImage: "xmark.circle") }
        }
        let info = [
            video.largura.flatMap { l in video.altura.map { "\(l)×\($0)" } },
            video.vcodec?.uppercased(), video.formato?.uppercased(),
            video.legendas.isEmpty ? nil : "\(video.legendas.count) legenda(s)",
        ].compactMap { $0 }.filter { !$0.isEmpty }
        if !info.isEmpty { Section(info.joined(separator: " · ")) {} }
    }
}

// ---------- pastas ----------
struct ListaPastas: View {
    @EnvironmentObject var estado: Estado
    var body: some View {
        LazyVStack(spacing: 8) {
            ForEach(estado.pastas) { g in
                NavigationLink(value: g) {
                    HStack(spacing: 14) {
                        Image(systemName: "folder.fill").font(.title2).foregroundStyle(Cor.acento)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.pasta.isEmpty ? estado.nomeBiblioteca(g.bib) : g.pasta).fontWeight(.semibold).foregroundStyle(.primary)
                            Text("\(estado.nomeBiblioteca(g.bib)) · \(g.n) \(g.n == 1 ? "vídeo" : "vídeos")").font(.caption).foregroundStyle(Cor.fraco)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Cor.fraco)
                    }
                    .padding(14).placa(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .multilineTextAlignment(.leading)
                }.buttonStyle(.plain)
            }
        }
    }
}

struct TelaPasta: View {
    @EnvironmentObject var estado: Estado
    let pasta: Pasta
    var body: some View {
        ScrollView { Grade(videos: estado.videos(da: pasta)).padding(16) }
            .background { CenaVidro(marca: true).ignoresSafeArea() }
            .navigationTitle(pasta.pasta.isEmpty ? estado.nomeBiblioteca(pasta.bib) : pasta.pasta)
            .navigationBarTitleDisplayMode(.inline)
    }
}

// ---------- categorias de um vídeo ----------
struct TelaCategorias: View {
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var fechar
    let video: Video
    @State private var sel: Set<String> = []
    @State private var nova = ""

    var body: some View {
        NavigationStack {
            List {
                Section(video.titulo) {
                    if (estado.cat?.categorias ?? []).isEmpty { Text("Nenhuma categoria ainda: crie a primeira.").foregroundStyle(Cor.fraco) }
                    ForEach(estado.cat?.categorias ?? []) { c in
                        Button {
                            if sel.contains(c.id) { sel.remove(c.id) } else { sel.insert(c.id) }
                        } label: {
                            HStack { Text(c.nome).foregroundStyle(.primary); Spacer(); if sel.contains(c.id) { Image(systemName: "checkmark").foregroundStyle(Cor.acento) } }
                        }
                    }
                }
                Section {
                    HStack {
                        TextField("Nova categoria", text: $nova).submitLabel(.done).onSubmit(criar)
                        Button("Criar", action: criar).disabled(nova.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .scrollContentBackground(.hidden).background { CenaVidro(marca: true).ignoresSafeArea() }
            .navigationTitle("Categorias").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { let ids = Array(sel); Task { await estado.definirCategorias(video, ids) }; fechar() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { sel = Set(video.categorias) }
    }

    func criar() {
        let n = nova.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        Task { if let c = await estado.criarCategoria(n) { sel.insert(c.id); nova = "" } }
    }
}
