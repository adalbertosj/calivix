// Fala com o servidor do Calivix (onde ficam as TVs, o pareamento e o No Ar).
import Foundation

struct Aparelho: Codable, Identifiable, Equatable {
    struct App: Codable, Equatable, Hashable { let pacote: String; let nome: String }
    struct Estado: Codable, Equatable { var ligada: Bool?; var volume: Int?; var mudo: Bool?; var volumeMax: Int?; var app: String? }
    let id: String
    let nome: String
    var local: String?
    var modelo: String?
    var tvId: String?
    var metodo: String
    var pareadoEm: String?
    var apps: [App]?
    var conectado: Bool?
    var estado: Estado?
    var hosts: [String]?
    /// "Esquecido": fora da lista do controle (dá para mostrar de novo)
    var oculto: Bool?
    /// Aceita texto (TVs do Calivix, pelo ADB)
    var texto: Bool?
    /// Aceita a seta de mouse (TVs do Calivix, pelo ADB)
    var mouse: Bool?
    /// Endereço de casa (192.168…) primeiro; o da Tailnet só quando é o único.
    var endereco: String? { hosts?.first { !$0.hasPrefix("100.") } ?? hosts?.first }
    var pronto: Bool { metodo == "adb" || pareadoEm != nil }
}

struct PlacaNoAr: Codable, Equatable { let placa: String; let nome: String; let aparelho: String?; let assistindo: Int }

struct Situacao: Codable {
    let ligado: Bool
    var endereco: String?
    var aparelhos: [Aparelho]?
    var noAr: [PlacaNoAr]?
}

struct ErroApi: LocalizedError { let mensagem: String; let status: Int; var errorDescription: String? { mensagem } }

final class Api {
    static let shared = Api()
    private let sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    var servidor: String {
        get { UserDefaults.standard.string(forKey: "servidor") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "servidor") }
    }
    var token: String {
        get { UserDefaults.standard.string(forKey: "token") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "token") }
    }

    /// Endereço digitado do jeito que vier: "100.67.135.90:8798", "umbrel.local:8798", com ou sem http.
    static func normalizar(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "http://" + t }
        if let u = URL(string: t), u.port == nil, u.scheme == "http" { t += ":8798" }
        return t
    }

    func chamar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: [String: Any]? = nil, servidor s: String? = nil, espera: TimeInterval = 15) async throws -> T {
        guard let url = URL(string: (s ?? servidor) + caminho) else { throw ErroApi(mensagem: "Endereço do servidor inválido", status: 0) }
        var r = URLRequest(url: url)
        r.httpMethod = metodo
        r.timeoutInterval = espera
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let corpo { r.httpBody = try JSONSerialization.data(withJSONObject: corpo); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (dados, resp): (Data, URLResponse)
        do { (dados, resp) = try await sessao.data(for: r) }
        catch { throw ErroApi(mensagem: "O servidor do Calivix não respondeu. Você está na rede de casa ou com o Tailscale ligado?", status: 0) }
        let st = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(st) {
            let m = (try? JSONSerialization.jsonObject(with: dados) as? [String: Any])?["erro"] as? String
            throw ErroApi(mensagem: m ?? "Falhou (\(st))", status: st)
        }
        return try JSONDecoder().decode(T.self, from: dados)
    }

    struct Ok: Decodable {}
    struct Token: Decodable { let token: String }

    func entrar(servidor s: String, senha: String) async throws {
        let base = Api.normalizar(s)
        token = ""
        let t: Token = try await chamar("POST", "/api/entrar", ["senha": senha, "aparelho": "iPhone (Calivix Remote)"], servidor: base)
        servidor = base; token = t.token
    }
    func situacao() async throws -> Situacao { try await chamar("GET", "/api/controle") }
    func aparelho(_ id: String) async throws -> Aparelho { try await chamar("GET", "/api/controle/\(id)") }
    func tecla(_ id: String, _ tecla: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/tecla", ["tecla": tecla]) }
    func abrir(_ id: String, app: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/app", ["app": app]) }
    func digitar(_ id: String, _ texto: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/texto", ["texto": texto]) }
    func mouse(_ id: String, _ corpo: [String: Any]) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/mouse", corpo) }
    func esquecer(_ id: String, _ oculto: Bool) async throws { let _: Aparelho = try await chamar("PATCH", "/api/controle/\(id)", ["oculto": oculto]) }
    func conectar(_ id: String) async throws -> Aparelho { try await chamar("POST", "/api/controle/\(id)/conectar") }
    func parear(_ id: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/parear", espera: 30) }
    func codigo(_ id: String, _ c: String) async throws -> Aparelho { try await chamar("POST", "/api/controle/\(id)/codigo", ["codigo": c], espera: 30) }
}
