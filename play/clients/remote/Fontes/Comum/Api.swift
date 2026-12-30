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
    /// Infravermelho (Broadlink): as teclas já ensinadas com o controle original e a que está sendo ensinada
    var aprendidas: [String]?
    var aprendendo: String?
    /// 2.0.45: modelo do controle infravermelho ("receptor" ou "tv-lg") e o tipo de emissor ("broadlink" ou "tuya")
    var layout: String?
    var emissor: String?
    /// 2.0.47: nome ou ícone próprio de cada botão do controle infravermelho e a marca com códigos prontos ("LG")
    struct Rotulo: Codable, Equatable { var texto: String?; var icone: String? }
    var rotulos: [String: Rotulo]?
    var codigosProntos: String?
    /// 2.0.47: o ícone do aparelho na escolha do controle (cor, símbolo e figura, como os de "Meus botões")
    struct Visual: Codable, Equatable {
        var cor: String?; var simbolo: String?; var figura: String?; var encaixe: String?; var figuraOrig: String?; var ajuste: AjusteFigura?
        var json: [String: Any] {
            var d: [String: Any] = [:]
            if let c = cor, !c.isEmpty { d["cor"] = c }
            if let s = simbolo, !s.isEmpty { d["simbolo"] = s }
            if let f = figura, !f.isEmpty {
                d["figura"] = f; if encaixe == "inteira" { d["encaixe"] = "inteira" }
                if let o = figuraOrig, !o.isEmpty, let a = ajuste { d["figuraOrig"] = o; d["ajuste"] = ["z": a.z, "x": a.x, "y": a.y] }
            }
            return d
        }
    }
    var visual: Visual?
    var infravermelho: Bool { metodo == "ir" }
    /// Apple TV: pareia com 4 números e só entende as teclas da lista que o servidor manda
    var appleTv: Bool { metodo == "apple" }
    var teclas: [String]?
    var pareavel: Bool { metodo == "v2" || appleTv }
    /// Endereço de casa (192.168…) primeiro; o da Tailnet só quando é o único.
    var endereco: String? { hosts?.first { !$0.hasPrefix("100.") } ?? hosts?.first }
    var pronto: Bool { metodo == "adb" || pareadoEm != nil }
}

struct PlacaNoAr: Codable, Equatable { let placa: String; let nome: String; let aparelho: String?; var padrao: String?; let assistindo: Int }

struct Situacao: Codable {
    let ligado: Bool
    var endereco: String?
    var aparelhos: [Aparelho]?
    var noAr: [PlacaNoAr]?
    var teclas: [String]?
    var supers: [SuperControle]?
}

/// Super controle (2.0.10): botões de vários aparelhos num controle só, montado pelo usuário. Mesmo formato do
/// servidor e do app Feixe: grade de 4 colunas; botão (x/w inteiros, y em meias linhas, h 1–2) e etiqueta solta.
struct SuperControle: Codable, Identifiable, Equatable {
    let id: String
    var nome: String
    var itens: [ItemSuper]
    var fundo: String?          // 2.0.11: "plano" ou "controle" (o desenho de um controle remoto)
    /// 2.0.42: botões extras do controle de um aparelho (o id dele): aparecem embaixo do controle, não na lista
    var anexo: String?
}
/// 2.0.11: um dos comandos de um botão de vários comandos; espera = ms antes dele (em sequência)
struct ComandoSuper: Codable, Equatable {
    var aparelho: String
    var tecla: String
    var espera: Double
}
/// 2.0.44: o ajuste da figura no ícone. z: 1 = cobre o quadrado (menor = afasta, até caber inteira); x, y: o centro
/// da figura, em frações do lado do ícone (0, 0 = no meio). O mesmo formato na web e no Feixe.
struct AjusteFigura: Codable, Equatable { var z: Double; var x: Double; var y: Double }

struct ItemSuper: Codable, Identifiable, Equatable {
    var id: String
    var tipo: String            // "botao", "etiqueta" ou "trackpad" (2.0.13)
    var aparelho: String?
    var tecla: String?
    var rotulo: String?
    var icone: String?
    var cor: String?
    var texto: String?
    var x: Double
    var y: Double
    var w: Double?
    var h: Double?
    var comandos: [ComandoSuper]?
    var modo: String?           // "sequencia" ou "junto"
    /// 2.0.42: figura por cima do botão (id da imagem guardada no servidor)
    var figura: String?
    /// 2.0.43: "inteira" = a figura inteira sobre a cor do ícone (sem cortar logos largos); vazio = preenche
    var encaixe: String?
    /// 2.0.44: figura ajustada à mão no ícone: a original (para reajustar sem perder qualidade) e o zoom e a posição
    var figuraOrig: String?
    var ajuste: AjusteFigura?
    var botao: Bool { tipo == "botao" }
    var trackpad: Bool { tipo == "trackpad" }
    /// ocupa um pedaço da grade (botões e trackpads; a etiqueta fica solta por cima)
    var temArea: Bool { botao || trackpad }
    var varios: Bool { (comandos?.count ?? 0) > 1 }
    /// todos os comandos do botão (um só, nos botões comuns)
    var lista: [ComandoSuper] { varios ? comandos! : [ComandoSuper(aparelho: aparelho ?? "", tecla: tecla ?? "", espera: 0)] }
    var json: [String: Any] {
        var d: [String: Any] = ["id": id, "tipo": tipo, "x": x, "y": y]
        if botao { d["aparelho"] = aparelho ?? ""; d["tecla"] = tecla ?? ""; d["rotulo"] = rotulo ?? ""; d["icone"] = icone ?? ""; d["cor"] = cor ?? ""; d["w"] = w ?? 1; d["h"] = h ?? 1
            if let f = figura, !f.isEmpty { d["figura"] = f; if encaixe == "inteira" { d["encaixe"] = "inteira" }
                if let o = figuraOrig, !o.isEmpty, let a = ajuste { d["figuraOrig"] = o; d["ajuste"] = ["z": a.z, "x": a.x, "y": a.y] } }
            if varios { d["comandos"] = comandos!.map { ["aparelho": $0.aparelho, "tecla": $0.tecla, "espera": $0.espera] }; d["modo"] = modo ?? "sequencia" } }
        else if trackpad { d["aparelho"] = aparelho ?? ""; d["w"] = w ?? 3; d["h"] = h ?? 3 }
        else { d["texto"] = texto ?? "" }
        return d
    }
}

struct ErroApi: LocalizedError { let mensagem: String; let status: Int; var errorDescription: String? { mensagem } }

final class Api {
    static let shared = Api()
    private let sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        c.networkServiceType = .responsiveData // tráfego interativo: o sistema dá prioridade
        c.httpMaximumConnectionsPerHost = 4
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()
    #if os(watchOS)
    static let nomeAparelho = "Apple Watch (Calivix Remote)"
    #else
    static let nomeAparelho = "iPhone (Calivix Remote)"
    #endif

    var servidor: String {
        get { UserDefaults.standard.string(forKey: "servidor") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "servidor"); ativo = nil }
    }
    var token: String {
        get { UserDefaults.standard.string(forKey: "token") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "token") }
    }
    /// Endereço do Calivix na rede de casa (ex.: 192.168.0.29:8798), usado quando responde mais rápido que o principal
    /// ou quando o principal (o da Tailnet) não é alcançável, como no relógio fora do iPhone.
    var casa: String {
        get { UserDefaults.standard.string(forKey: "casa") ?? "" }
        set { UserDefaults.standard.set(newValue.isEmpty ? "" : Api.normalizar(newValue), forKey: "casa"); ativo = nil }
    }
    /// O endereço que respondeu mais rápido na última escolha (nil: ainda não escolheu)
    private(set) var ativo: String?
    /// Quanto o último pedido levou para ir e voltar (ms), para mostrar na tela de aparelhos
    private(set) var ultimoTempo: Int?
    private var candidatos: [String] {
        var l: [String] = []
        for e in [servidor, casa] where !e.isEmpty && !l.contains(e) { l.append(e) }
        return l
    }
    /// Pergunta a todos os endereços ao mesmo tempo e fica com o primeiro que responder.
    @discardableResult
    func escolher() async -> String? {
        let l = candidatos
        guard l.count > 1 else { ativo = l.first; return ativo }
        let vencedor: String? = await withTaskGroup(of: String?.self) { g in
            for e in l {
                g.addTask {
                    guard let url = URL(string: e + "/api/controle") else { return nil }
                    var r = URLRequest(url: url); r.timeoutInterval = 4
                    if !self.token.isEmpty { r.setValue("Bearer " + self.token, forHTTPHeaderField: "Authorization") }
                    guard let (_, resp) = try? await self.sessao.data(for: r), (resp as? HTTPURLResponse) != nil else { return nil }
                    return e
                }
            }
            for await v in g { if let v { g.cancelAll(); return v } }
            return nil
        }
        ativo = vencedor ?? l.first
        return vencedor
    }

    /// Endereço digitado do jeito que vier: "100.67.135.90:8798", "umbrel.local:8798", com ou sem http.
    static func normalizar(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "http://" + t }
        if let u = URL(string: t), u.port == nil, u.scheme == "http" { t += ":8798" }
        return t
    }

    func chamar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: [String: Any]? = nil, servidor s: String? = nil, espera: TimeInterval = 15, deNovo: Bool = true) async throws -> T {
        if s == nil && ativo == nil && candidatos.count > 1 { await escolher() }
        let base = s ?? ativo ?? servidor
        guard let url = URL(string: base + caminho) else { throw ErroApi(mensagem: "Endereço do servidor inválido", status: 0) }
        var r = URLRequest(url: url)
        r.httpMethod = metodo
        r.timeoutInterval = espera
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let corpo { r.httpBody = try JSONSerialization.data(withJSONObject: corpo); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (dados, resp): (Data, URLResponse)
        let comeco = Date()
        do { (dados, resp) = try await sessao.data(for: r); ultimoTempo = Int(Date().timeIntervalSince(comeco) * 1000) }
        catch {
            // o endereço em uso parou de responder (saiu de casa, desligou o Tailscale): tenta pelo outro
            if s == nil && deNovo && candidatos.count > 1, let novo = await escolher(), novo != base {
                return try await chamar(metodo, caminho, corpo, espera: espera, deNovo: false)
            }
            throw ErroApi(mensagem: "O servidor do Calivix não respondeu. Você está na rede de casa ou com o Tailscale ligado?", status: 0) }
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
        let t: Token = try await chamar("POST", "/api/entrar", ["senha": senha, "aparelho": Api.nomeAparelho], servidor: base)
        servidor = base; token = t.token; ativo = nil
    }
    func situacao() async throws -> Situacao { try await chamar("GET", "/api/controle") }
    func aparelho(_ id: String) async throws -> Aparelho { try await chamar("GET", "/api/controle/\(id)") }
    func tecla(_ id: String, _ tecla: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/tecla", ["tecla": tecla]) }
    func abrir(_ id: String, app: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/app", ["app": app]) }
    func digitar(_ id: String, _ texto: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/texto", ["texto": texto]) }
    func mouse(_ id: String, _ corpo: [String: Any]) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/mouse", corpo) }
    /// O servidor descobre qual aparelho está ligado numa placa do No Ar (compara a imagem dela com a tela de cada TV)
    struct Deteccao: Decodable { let aparelho: String? }
    func detectar(placa: String) async throws -> String? { let r: Deteccao = try await chamar("POST", "/api/controle/detectar/\(placa)", [:], espera: 40); return r.aparelho }
    func ligarNaPlaca(_ placa: String, _ id: String) async throws { let _: Ok = try await chamar("PATCH", "/api/aovivo/\(placa)", ["controle": id]) }
    func esquecer(_ id: String, _ oculto: Bool) async throws { let _: Aparelho = try await chamar("PATCH", "/api/controle/\(id)", ["oculto": oculto]) }
    func aprender(_ id: String, _ tecla: String) async throws -> Aparelho { try await chamar("POST", "/api/controle/\(id)/aprender", ["tecla": tecla], espera: 40) }
    func cancelarAprender(_ id: String) async throws { let _: Aparelho = try await chamar("DELETE", "/api/controle/\(id)/aprender") }
    /// 2.0.47: esquecer o que foi ensinado numa tecla, nome/ícone próprio de um botão e os códigos prontos do modelo (TV LG)
    func esquecerTecla(_ id: String, _ tecla: String) async throws -> Aparelho { try await chamar("DELETE", "/api/controle/\(id)/teclas/\(tecla)") }
    func rotular(_ id: String, _ tecla: String, texto: String, icone: String) async throws -> Aparelho {
        try await chamar("PUT", "/api/controle/\(id)/rotulos/\(tecla)", ["texto": texto, "icone": icone])
    }
    func usarCodigosProntos(_ id: String, tecla: String? = nil) async throws -> Aparelho {
        try await chamar("POST", "/api/controle/\(id)/codigos-prontos", tecla.map { ["teclas": [$0], "substituir": true] } ?? [:])
    }
    struct Emissor: Decodable, Identifiable, Hashable { let ip: String; let mac: String; let tipo: Int?; let travado: Bool?; let usadoPor: String?; var id: String { mac } }
    /// 2.0.45: emissores Tuya (Geonav, Smart Life) da conta Tuya guardada no servidor
    struct EmissorTuya: Decodable, Identifiable, Hashable { let id: String; let nome: String; let produto: String?; let categoria: String?; let online: Bool?; let ir: Bool?; let usadoPor: String? }
    struct ListaTuya: Decodable { let configurada: Bool; let aparelhos: [EmissorTuya]; let erro: String? }
    struct Emissores: Decodable { let broadlinks: [Emissor]; let tuya: ListaTuya? }
    func procurarIr(ip: String? = nil) async throws -> [Emissor] { try await procurarEmissores(ip: ip).broadlinks }
    func procurarEmissores(ip: String? = nil) async throws -> Emissores {
        try await chamar("POST", "/api/controle/ir/procurar", ip.map { ["ip": $0] } ?? [:], espera: 60)
    }
    struct AppleTvAchada: Decodable, Identifiable, Hashable { let ip: String; let nome: String; let modelo: String?; let serie: String; let usadoPor: String?; var id: String { serie } }
    private struct AppleTvs: Decodable { let aparelhos: [AppleTvAchada] }
    func procurarAppleTv() async throws -> [AppleTvAchada] {
        let r: AppleTvs = try await chamar("POST", "/api/controle/apple/procurar", [:], espera: 20)
        return r.aparelhos
    }
    struct ContaTuya: Decodable { let configurada: Bool; let regiao: String?; let clientId: String?; let regioes: [String: String]? }
    func contaTuya() async throws -> ContaTuya { try await chamar("GET", "/api/controle/tuya") }
    func guardarContaTuya(id: String, segredo: String, regiao: String) async throws -> ContaTuya {
        try await chamar("PUT", "/api/controle/tuya", ["clientId": id, "clientSecret": segredo, "regiao": regiao], espera: 30)
    }
    func mudarLayout(_ id: String, _ layout: String) async throws -> Aparelho { try await chamar("PATCH", "/api/controle/\(id)", ["layout": layout]) }
    func mudarVisual(_ id: String, _ v: Aparelho.Visual?) async throws -> Aparelho { try await chamar("PATCH", "/api/controle/\(id)", ["visual": v?.json ?? [:]]) }
    func adicionar(_ corpo: [String: Any], espera: TimeInterval = 15) async throws -> Aparelho { try await chamar("POST", "/api/controle", corpo, espera: espera) }
    func renomear(_ id: String, _ nome: String) async throws { let _: Aparelho = try await chamar("PATCH", "/api/controle/\(id)", ["nome": nome]) }
    /// Controle padrão de uma fonte (placa); vazio tira o padrão.
    func padrao(fonte: String, nome: String, aparelho: String?) async throws { let _: Ok = try await chamar("PUT", "/api/controle/padrao", ["fonte": fonte, "nome": nome, "aparelho": aparelho ?? ""]) }
    func criarSuper(_ nome: String, anexo: String? = nil) async throws -> SuperControle {
        var c: [String: Any] = ["nome": nome, "itens": [Any]()]
        if let anexo { c["anexo"] = anexo }
        return try await chamar("POST", "/api/controle/supers", c)
    }
    /// 2.0.42: envia a imagem de uma figura (o servidor reduz e guarda) e devolve o id dela
    func enviarFigura(_ dados: Data, tipo: String) async throws -> String {
        let base = ativo ?? servidor
        guard let url = URL(string: base + "/api/controle/figuras") else { throw ErroApi(mensagem: "Endereço do servidor inválido", status: 0) }
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.timeoutInterval = 40
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        r.setValue(tipo, forHTTPHeaderField: "Content-Type")
        let (d, resp) = try await sessao.upload(for: r, from: dados)
        let st = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        guard (200..<300).contains(st), let id = j?["figura"] as? String else { throw ErroApi(mensagem: j?["erro"] as? String ?? "Não deu para enviar a imagem (\(st))", status: st) }
        return id
    }
    /// A imagem de uma figura (nunca muda: o app guarda em cache)
    func figura(_ id: String) async throws -> Data {
        guard let url = URL(string: (ativo ?? servidor) + "/api/controle/figuras/\(id)") else { throw ErroApi(mensagem: "Endereço inválido", status: 0) }
        var r = URLRequest(url: url); r.timeoutInterval = 20
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (d, resp) = try await sessao.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ErroApi(mensagem: "Figura não encontrada", status: 404) }
        return d
    }
    func apertarSuper(_ id: String, _ item: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/supers/\(id)/botoes/\(item)") }
    func alterarSuper(_ id: String, nome: String? = nil, itens: [ItemSuper]? = nil, fundo: String? = nil) async throws -> SuperControle {
        var c: [String: Any] = [:]
        if let nome { c["nome"] = nome }
        if let fundo { c["fundo"] = fundo }
        if let itens { c["itens"] = itens.map(\.json) }
        return try await chamar("PATCH", "/api/controle/supers/\(id)", c)
    }
    func apagarSuper(_ id: String) async throws { let _: Ok = try await chamar("DELETE", "/api/controle/supers/\(id)") }
    func tirar(_ id: String) async throws { let _: Ok = try await chamar("DELETE", "/api/controle/\(id)") }
    func conectar(_ id: String) async throws -> Aparelho { try await chamar("POST", "/api/controle/\(id)/conectar") }
    func parear(_ id: String) async throws { let _: Ok = try await chamar("POST", "/api/controle/\(id)/parear", espera: 30) }
    func codigo(_ id: String, _ c: String) async throws -> Aparelho { try await chamar("POST", "/api/controle/\(id)/codigo", ["codigo": c], espera: 30) }
}
