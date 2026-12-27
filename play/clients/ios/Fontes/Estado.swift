// O estado do app: servidor, sessão, catálogo e progresso (a mesma lógica de play/server/public/app/app.js).
import SwiftUI
import AVFoundation

enum Tela: Equatable { case carregando, servidor(erro: String?), entrada(criar: Bool), biblioteca }

/// Abas da biblioteca: Continuar, Todos, Pastas, Ao vivo, TVs e uma por categoria.
enum Aba: Hashable {
    case continuar, todos, pastas, aoVivo, tvs, categoria(String)
    var chave: String {
        switch self {
        case .continuar: "continuar"; case .todos: "todos"; case .pastas: "pastas"; case .aoVivo: "aovivo"; case .tvs: "tvs"
        case .categoria(let id): "c:" + id
        }
    }
    init(chave: String) {
        switch chave {
        case "continuar": self = .continuar; case "pastas": self = .pastas; case "aovivo": self = .aoVivo; case "tvs": self = .tvs
        default: self = chave.hasPrefix("c:") ? .categoria(String(chave.dropFirst(2))) : .todos
        }
    }
}

/// Um grupo da aba Pastas (biblioteca + pasta)
struct Pasta: Hashable, Identifiable { let bib: String; let pasta: String; let n: Int; var id: String { bib + "\u{0}" + pasta } }

@MainActor
final class Estado: ObservableObject {
    @Published var tela: Tela = .carregando
    @Published var cat: Catalogo?
    @Published var prog: [String: Progresso] = [:]
    @Published var eu = ""
    @Published var aba: Aba = Aba(chave: UserDefaults.standard.string(forKey: "aba") ?? "todos") {
        didSet { UserDefaults.standard.set(aba.chave, forKey: "aba") }
    }
    @Published var busca = ""
    @Published var aviso: String?
    /// O controle está aberto ao lado da imagem (no Mac o Esc passa a ser o Voltar do aparelho)
    @Published var controleAberto = false
    /// O player aberto (ou na miniatura, com a tela do player fechada)
    @Published var reprodutor: Reprodutor?
    /// O Ao vivo › No Ar aberto (ou na miniatura)
    @Published var noAr: Transmissao?
    /// placa de captura ligada no próprio iPad (Ao vivo › Na Mão)
    @Published var naMao: Captura?
    @Published var mostrarPlayer = false

    let api = Api.shared
    private var vigia: Task<Void, Never>?

    init() {
        api.aoPerderSessao = { [weak self] in self?.perdeuSessao() }
        api.gravarCookie()
    }

    // ---------- entrada ----------
    func iniciar() async {
        guard !api.servidor.isEmpty else { tela = .servidor(erro: nil); return }
        do {
            let s = try await api.situacao()
            if s.configurado == false { tela = .entrada(criar: true); return }
            guard !api.token.isEmpty else { tela = .entrada(criar: false); return }
            eu = try await api.sessaoAtual()
            try await carregar()
            tela = .biblioteca
            vigiar()
        } catch let e as ErroApi where e.status == 401 {
            tela = .entrada(criar: false)
        } catch {
            tela = .servidor(erro: error.localizedDescription)
        }
    }

    func perdeuSessao() {
        api.token = ""
        encerrarPlayer()
        tela = .entrada(criar: false)
    }

    func sair() async {
        await api.sair()
        encerrarPlayer(); cat = nil; prog = [:]
        tela = .entrada(criar: false)
    }

    // ---------- catálogo ----------
    func carregar() async throws {
        let c = try await api.catalogo()
        cat = c
        prog = c.progresso
        if !abas.contains(where: { $0.0 == aba }) { aba = emAndamento.isEmpty ? .todos : .continuar }
    }

    func recarregar() async {
        guard tela == .biblioteca else { return }
        do { try await carregar() } catch { mostrar(error) }
    }

    /// Progresso a cada 15 s ("Tocando agora em outro aparelho"), enquanto o app está aberto e sem player.
    func vigiar() {
        vigia?.cancel()
        vigia = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, self.tela == .biblioteca, !self.mostrarPlayer,
                      UIApplication.shared.applicationState == .active else { continue }
                if let p = try? await self.api.progresso() { self.prog = p }
            }
        }
    }

    func mostrar(_ e: Error) {
        aviso = e.localizedDescription
        let msg = aviso
        Task { try? await Task.sleep(for: .seconds(4)); if self.aviso == msg { self.aviso = nil } }
    }

    // ---------- listas ----------
    func video(_ id: String) -> Video? { cat?.videos.first { $0.id == id } }

    var emAndamento: [Video] {
        prog.filter { $0.value.concluido != true && $0.value.posicao > 10 && video($0.key) != nil }
            .sorted { $0.value.quando > $1.value.quando }
            .compactMap { video($0.key) }
    }

    var abas: [(Aba, String)] {
        var l: [(Aba, String)] = []
        if !emAndamento.isEmpty { l.append((.continuar, "Continuar")) }
        l += [(.todos, "Todos"), (.pastas, "Pastas"), (.aoVivo, "Ao vivo"), (.tvs, "TVs")]
        for c in (cat?.categorias ?? []).sorted(by: { ($0.ordem ?? 0) < ($1.ordem ?? 0) }) { l.append((.categoria(c.id), c.nome)) }
        return l
    }

    static func simplificar(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")) }

    static func ordenar(_ l: [Video]) -> [Video] { l.sorted { $0.titulo.localizedStandardCompare($1.titulo) == .orderedAscending } }

    /// Resultado da busca (título e pasta, sem acentos)
    var achados: [Video] {
        let q = Estado.simplificar(busca.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        return Estado.ordenar((cat?.videos ?? []).filter { Estado.simplificar($0.titulo + " " + ($0.pasta ?? "")).contains(q) })
    }

    func lista(_ aba: Aba) -> [Video] {
        let vs = cat?.videos ?? []
        switch aba {
        case .continuar: return emAndamento
        case .categoria(let id): return vs.filter { $0.categorias.contains(id) }
        default: return Estado.ordenar(vs)
        }
    }

    var pastas: [Pasta] {
        var g: [String: Pasta] = [:]
        for v in cat?.videos ?? [] {
            let k = v.bib + "\u{0}" + (v.pasta ?? "")
            g[k] = Pasta(bib: v.bib, pasta: v.pasta ?? "", n: (g[k]?.n ?? 0) + 1)
        }
        return g.values.sorted { $0.pasta.localizedStandardCompare($1.pasta) == .orderedAscending }
    }
    func videos(da p: Pasta) -> [Video] { Estado.ordenar((cat?.videos ?? []).filter { $0.bib == p.bib && ($0.pasta ?? "") == p.pasta }) }
    func nomeBiblioteca(_ id: String) -> String { cat?.bibliotecas.first { $0.id == id }?.nome ?? "" }

    /// "Tocando agora em outro aparelho" (atualizado há menos de 40 s)
    var agoraEmOutro: (Video, Progresso)? {
        let l = prog.filter { $0.value.concluido != true && $0.value.aparelho != eu && Date().timeIntervalSince($0.value.quando) < 40 && video($0.key) != nil }
            .sorted { $0.value.quando > $1.value.quando }
        guard let (id, p) = l.first, let v = video(id) else { return nil }
        return (v, p)
    }

    // ---------- ações do vídeo ----------
    func tocar(_ v: Video, de inicio: Double) {
        reprodutor?.encerrar()
        noAr?.encerrar(); noAr = nil
        naMao?.encerrar(); naMao = nil
        reprodutor = Reprodutor(video: v, inicio: inicio, estado: self)
        mostrarPlayer = true
    }

    /// Voltar: com a miniatura aberta, só esconde o player (o vídeo segue na janelinha)
    func fecharPlayer() {
        if reprodutor?.pipAtivo == true || noAr?.pipAtivo == true || naMao?.pipAtivo == true { mostrarPlayer = false } else { encerrarPlayer() }
    }

    func abrirNoAr(_ f: FonteAr, qualidades: [QualidadeAr]) {
        reprodutor?.encerrar(); reprodutor = nil
        naMao?.encerrar(); naMao = nil
        noAr?.encerrar()
        noAr = Transmissao(fonte: f, qualidades: qualidades, estado: self)
        mostrarPlayer = true
    }

    func abrirNaMao(_ p: AVCaptureDevice) {
        reprodutor?.encerrar(); reprodutor = nil
        noAr?.encerrar(); noAr = nil
        naMao?.encerrar()
        naMao = Captura(placa: p, estado: self)
        mostrarPlayer = true
    }

    func encerrarPlayer() {
        reprodutor?.encerrar()
        reprodutor = nil
        noAr?.encerrar()
        noAr = nil
        naMao?.encerrar()
        naMao = nil
        mostrarPlayer = false
    }

    func marcar(_ v: Video, assistido: Bool) async {
        do {
            if assistido { prog[v.id] = try await api.salvarProgresso(v.id, posicao: v.duracao ?? 0, duracao: v.duracao ?? 0) }
            else { try await api.apagarProgresso(v.id); prog[v.id] = nil }
        } catch { mostrar(error) }
    }

    func renomear(_ v: Video, _ titulo: String) async {
        let t = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != v.titulo else { return }
        do { trocar(try await api.alterarVideo(v.id, ["titulo": t])) } catch { mostrar(error) }
    }

    func definirCategorias(_ v: Video, _ ids: [String]) async {
        do { trocar(try await api.alterarVideo(v.id, ["categorias": ids])) } catch { mostrar(error) }
    }

    func criarCategoria(_ nome: String) async -> Categoria? {
        do { let c = try await api.criarCategoria(nome); cat?.categorias.append(c); return c } catch { mostrar(error); return nil }
    }

    private func trocar(_ v: Video) {
        guard let i = cat?.videos.firstIndex(where: { $0.id == v.id }) else { return }
        cat?.videos[i] = v
    }

    /// Guarda a posição (chamado pelo player)
    func guardar(_ v: Video, posicao: Double, duracao: Double) {
        guard posicao >= 3 else { return }
        let d = duracao > 0 ? duracao : (v.duracao ?? 0)
        prog[v.id] = Progresso(posicao: posicao, duracao: d, aparelho: eu, em: ISO8601DateFormatter().string(from: Date()), concluido: d > 0 && posicao > d * 0.93)
        Task { _ = try? await api.salvarProgresso(v.id, posicao: posicao, duracao: d) }
    }
}

// ---------- textos de tempo ----------
enum Texto {
    static func tempo(_ s: Double?) -> String {
        let s = max(0, Int(s ?? 0))
        let h = s / 3600, m = (s % 3600) / 60, ss = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, ss) : String(format: "%d:%02d", m, ss)
    }
    static func duracao(_ s: Double?) -> String {
        let s = Int((s ?? 0).rounded())
        let h = s / 3600, m = Int((Double(s % 3600) / 60).rounded())
        return h > 0 ? String(format: "%dh%02d", h, m) : "\(max(1, m)) min"
    }
    static func quando(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 90 { return "agora há pouco" }
        if s < 3600 { return "há \(Int((s / 60).rounded())) min" }
        if s < 86400 { return "há \(Int((s / 3600).rounded())) h" }
        let dias = Int((s / 86400).rounded())
        return dias == 1 ? "ontem" : "há \(dias) dias"
    }
}
