// Fala com o servidor do Calivix (as mesmas rotas /api/... que a página web usa: play/server/src/index.js).
// A sessão é o token de /api/entrar: vai no cabeçalho Authorization e, para o AVPlayer, no cookie "cpt"
// (as listas HLS têm endereços relativos e o servidor também aceita a sessão pelo cookie).
import Foundation
import Security
import UIKit

// ---------- modelos (o formato de /api/catalogo) ----------
struct Situacao: Decodable { let versao: String?; let configurado: Bool? }

struct Biblioteca: Decodable, Identifiable, Hashable { let id: String; let nome: String; let disponivel: Bool? }

struct Categoria: Decodable, Identifiable, Hashable { let id: String; var nome: String; var ordem: Double? }

struct Legenda: Decodable, Hashable { let i: Int; let idioma: String?; let nome: String?; let tipo: String? }

struct Video: Decodable, Identifiable, Hashable {
    let id: String
    let bib: String
    var titulo: String
    let pasta: String?
    let duracao: Double?
    let largura: Int?
    let altura: Int?
    let formato: String?
    let vcodec: String?
    let acodec: String?
    let tamanho: Double?
    let legendas: [Legenda]
    var categorias: [String]
    let adicionado: String?

    enum CodingKeys: String, CodingKey { case id, bib, titulo, pasta, duracao, largura, altura, formato, vcodec, acodec, tamanho, legendas, categorias, adicionado }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bib = (try? c.decode(String.self, forKey: .bib)) ?? ""
        titulo = (try? c.decode(String.self, forKey: .titulo)) ?? "Vídeo"
        pasta = try? c.decodeIfPresent(String.self, forKey: .pasta)
        duracao = try? c.decodeIfPresent(Double.self, forKey: .duracao)
        largura = try? c.decodeIfPresent(Int.self, forKey: .largura)
        altura = try? c.decodeIfPresent(Int.self, forKey: .altura)
        formato = try? c.decodeIfPresent(String.self, forKey: .formato)
        vcodec = try? c.decodeIfPresent(String.self, forKey: .vcodec)
        acodec = try? c.decodeIfPresent(String.self, forKey: .acodec)
        tamanho = try? c.decodeIfPresent(Double.self, forKey: .tamanho)
        legendas = (try? c.decodeIfPresent([Legenda].self, forKey: .legendas)) ?? []
        categorias = (try? c.decodeIfPresent([String].self, forKey: .categorias)) ?? []
        adicionado = try? c.decodeIfPresent(String.self, forKey: .adicionado)
    }
}

struct Progresso: Decodable, Hashable {
    var posicao: Double
    var duracao: Double?
    var aparelho: String?
    var em: String?
    var concluido: Bool?
    var quando: Date { em.flatMap(Progresso.data) ?? .distantPast }
    static func data(_ s: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

struct Catalogo: Decodable {
    let versao: String?
    let bibliotecas: [Biblioteca]
    var categorias: [Categoria]
    var videos: [Video]
    var progresso: [String: Progresso]
    let qualidades: [String]?
}

struct ErroApi: LocalizedError { let mensagem: String; let status: Int; var errorDescription: String? { mensagem } }

// ---------- token guardado no Keychain ----------
enum Chaveiro {
    private static let servico = "app.calivix.play.sessao"
    #if targetEnvironment(macCatalyst)
    // Mac: o app vai assinado com Developer ID, fora da App Store e sem perfil de provisionamento, então não tem o
    // chaveiro "moderno" (o do iPhone); o antigo pede a senha do Mac a cada versão nova do app. A sessão fica num
    // arquivo só do usuário (0600) em ~/Library/Application Support/Calivix, como no app Electron.
    private static var arquivo: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Calivix", isDirectory: true).appendingPathComponent("sessao-nativo")
    }
    static func ler() -> String { (try? String(contentsOf: arquivo, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    static func gravar(_ t: String) {
        let fm = FileManager.default
        guard !t.isEmpty else { try? fm.removeItem(at: arquivo); return }
        try? fm.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: arquivo.path, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
    }
    #else
    static func ler() -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servico, kSecReturnData as String: true]
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    static func gravar(_ t: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: servico]
        SecItemDelete(base as CFDictionary)
        guard !t.isEmpty else { return }
        var novo = base
        novo[kSecValueData as String] = Data(t.utf8)
        novo[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(novo as CFDictionary, nil)
    }
    #endif
}

final class Api {
    static let shared = Api()
    static let padrao = "https://umbrel-home.tail16dbfe.ts.net:8799"

    private let sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()
    /// Miniaturas: guardadas em disco (o servidor manda guardar por um dia)
    let sessaoImagens: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 40 << 20, diskCapacity: 400 << 20, directory: nil)
        c.requestCachePolicy = .useProtocolCachePolicy
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    var servidor: String {
        get { UserDefaults.standard.string(forKey: "servidor") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "servidor"); gravarCookie() }
    }
    var token: String = Chaveiro.ler() {
        didSet { Chaveiro.gravar(token); gravarCookie() }
    }

    static var nomeAparelho: String {
        #if targetEnvironment(macCatalyst)
        // nome do computador (como o app Electron): "MacBook-Pro-de-Fulano.local" → "MacBook Pro de Fulano"
        let n = ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
            .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return n.isEmpty || n == "localhost" ? "Mac" : n
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// Endereço digitado do jeito que vier (mesmas regras da antiga moldura Capacitor).
    static func normalizar(_ s: String) throws -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ErroApi(mensagem: "Digite o endereço do servidor", status: 0) }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty else { throw ErroApi(mensagem: "Endereço inválido", status: 0) }
        if c.port == nil && c.scheme == "http" && !host.hasSuffix(".ts.net") { c.port = 8798 }
        c.path = ""; c.query = nil; c.fragment = nil
        return c.string ?? t
    }

    /// Cookie da sessão para o AVPlayer (e qualquer pedido que não passe por aqui).
    func gravarCookie() {
        guard let u = URL(string: servidor), let host = u.host else { return }
        let jar = HTTPCookieStorage.shared
        for c in jar.cookies ?? [] where c.name == "cpt" { jar.deleteCookie(c) }
        guard !token.isEmpty else { return }
        if let c = HTTPCookie(properties: [.domain: host, .path: "/", .name: "cpt", .value: token, .secure: u.scheme == "https" ? "TRUE" : "FALSE", .expires: Date().addingTimeInterval(400 * 86400)]) {
            jar.setCookie(c)
        }
    }

    func url(_ caminho: String) -> URL? { URL(string: servidor + caminho) }

    /// Pedido autenticado (cabeçalho Authorization) para o AVPlayer e as imagens.
    func pedido(_ caminho: String) -> URLRequest? {
        guard let u = url(caminho) else { return nil }
        var r = URLRequest(url: u)
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return r
    }

    /// Avisado quando a sessão vence (401): o app volta para a tela de entrada.
    var aoPerderSessao: (() -> Void)?

    func chamar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: [String: Any]? = nil, servidor s: String? = nil, espera: TimeInterval = 20) async throws -> T {
        guard let u = URL(string: (s ?? servidor) + caminho) else { throw ErroApi(mensagem: "Endereço do servidor inválido", status: 0) }
        var r = URLRequest(url: u)
        r.httpMethod = metodo
        r.timeoutInterval = espera
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let corpo { r.httpBody = try JSONSerialization.data(withJSONObject: corpo); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (dados, resp): (Data, URLResponse)
        do { (dados, resp) = try await sessao.data(for: r) }
        catch { throw ErroApi(mensagem: "O servidor do Calivix não respondeu. Confira se o Tailscale está ligado neste aparelho (ou se ele está na rede de casa).", status: 0) }
        let st = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(st) {
            let m = (try? JSONSerialization.jsonObject(with: dados) as? [String: Any])?["erro"] as? String
            if st == 401 && !caminho.hasPrefix("/api/entrar") && !caminho.hasPrefix("/api/configurar") {
                await MainActor.run { aoPerderSessao?() }
            }
            throw ErroApi(mensagem: m ?? "Falhou (\(st))", status: st)
        }
        do { return try JSONDecoder().decode(T.self, from: dados) }
        catch { throw ErroApi(mensagem: "Resposta inesperada do servidor (\(caminho))", status: st) }
    }

    struct Ok: Decodable {}
    struct Token: Decodable { let token: String }
    struct Sessao: Decodable { let aparelho: String? }

    func situacao(_ s: String? = nil) async throws -> Situacao { try await chamar("GET", "/api/situacao", servidor: s, espera: 8) }
    func entrar(senha: String, aparelho: String, criar: Bool) async throws {
        let t: Token = try await chamar("POST", criar ? "/api/configurar" : "/api/entrar", ["senha": senha, "aparelho": aparelho])
        token = t.token
    }
    func sair() async { let _: Ok? = try? await chamar("POST", "/api/sair"); token = "" }
    func sessaoAtual() async throws -> String { (try await chamar("GET", "/api/sessao") as Sessao).aparelho ?? "" }
    func renomearAparelho(_ nome: String) async throws -> String { (try await chamar("PATCH", "/api/sessao", ["aparelho": nome]) as Sessao).aparelho ?? nome }
    func catalogo() async throws -> Catalogo { try await chamar("GET", "/api/catalogo", espera: 40) }
    func progresso() async throws -> [String: Progresso] { try await chamar("GET", "/api/progresso") }
    func salvarProgresso(_ id: String, posicao: Double, duracao: Double) async throws -> Progresso {
        try await chamar("PUT", "/api/progresso/\(id)", ["posicao": posicao, "duracao": duracao])
    }
    func apagarProgresso(_ id: String) async throws { let _: Ok = try await chamar("DELETE", "/api/progresso/\(id)") }
    func alterarVideo(_ id: String, _ corpo: [String: Any]) async throws -> Video { try await chamar("PATCH", "/api/videos/\(id)", corpo) }
    func criarCategoria(_ nome: String) async throws -> Categoria { try await chamar("POST", "/api/categorias", ["nome": nome]) }
}
