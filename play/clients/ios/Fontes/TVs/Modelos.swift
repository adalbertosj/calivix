// Modelos da gestão das TVs (o que o servidor devolve em /tvs/api/estado), lidos com tolerância: um campo que
// vier noutro tipo (número em vez de texto, por exemplo) não derruba a tela.
import Foundation

/// Qualquer valor JSON, para o que vai e volta sem o app precisar conhecer (a configuração do launcher)
enum JSONValor: Codable, Hashable {
    case texto(String), numero(Double), logico(Bool), lista([JSONValor]), objeto([String: JSONValor]), nulo

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let b = try? c.decode(Bool.self) { self = .logico(b) }
        else if let n = try? c.decode(Double.self) { self = .numero(n) }
        else if let s = try? c.decode(String.self) { self = .texto(s) }
        else if let l = try? c.decode([JSONValor].self) { self = .lista(l) }
        else { self = .objeto(try c.decode([String: JSONValor].self)) }
    }
    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .texto(let s): try c.encode(s)
        case .numero(let n): try c.encode(n)
        case .logico(let b): try c.encode(b)
        case .lista(let l): try c.encode(l)
        case .objeto(let o): try c.encode(o)
        case .nulo: try c.encodeNil()
        }
    }
    /// Para mandar ao servidor por JSONSerialization
    var qualquer: Any {
        switch self {
        case .texto(let s): return s
        case .numero(let n): return n == n.rounded() && abs(n) < 1e15 ? Int(n) as Any : n
        case .logico(let b): return b
        case .lista(let l): return l.map(\.qualquer)
        case .objeto(let o): return o.mapValues(\.qualquer)
        case .nulo: return NSNull()
        }
    }
    subscript(k: String) -> JSONValor? { if case .objeto(let o) = self { return o[k] }; return nil }
    var texto: String? {
        switch self {
        case .texto(let s): return s
        case .numero(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .logico(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var numero: Double? {
        switch self { case .numero(let n): return n; case .texto(let s): return Double(s); default: return nil }
    }
    var logico: Bool? {
        switch self { case .logico(let b): return b; case .numero(let n): return n != 0; default: return nil }
    }
    var lista: [JSONValor]? { if case .lista(let l) = self { return l }; return nil }
    var textos: [String] { lista?.compactMap(\.texto) ?? [] }
    var objeto: [String: JSONValor]? { if case .objeto(let o) = self { return o }; return nil }
}

struct Chave: CodingKey {
    let stringValue: String
    init(_ s: String) { stringValue = s }
    init?(stringValue s: String) { stringValue = s }
    var intValue: Int? { nil }
    init?(intValue: Int) { return nil }
}

extension KeyedDecodingContainer where Key == Chave {
    func v(_ k: String) -> JSONValor? { (try? decodeIfPresent(JSONValor.self, forKey: Chave(k))) ?? nil }
    func t(_ k: String) -> String? { v(k)?.texto }
    func n(_ k: String) -> Double? { v(k)?.numero }
    func b(_ k: String) -> Bool { v(k)?.logico ?? false }
    func ts(_ k: String) -> [String] { v(k)?.textos ?? [] }
    func o<T: Decodable>(_ k: String) -> T? { (try? decodeIfPresent(T.self, forKey: Chave(k))) ?? nil }
    func l<T: Decodable>(_ k: String) -> [T] {
        // lista tolerante: um item estragado é pulado, os outros ficam
        guard let brutos = v(k)?.lista else { return [] }
        return brutos.compactMap { try? JSONDecoder().decode(T.self, from: JSONEncoder().encode($0)) }
    }
}

struct Sondagem: Decodable, Hashable {
    var fabricante, modelo, plataforma, android, sdk, firmware, ramMB, adbSeguro, marca: String?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        fabricante = c.t("fabricante"); modelo = c.t("modelo"); plataforma = c.t("plataforma"); android = c.t("android")
        sdk = c.t("sdk"); firmware = c.t("firmware"); ramMB = c.t("ramMB"); adbSeguro = c.t("adbSeguro"); marca = c.t("marca")
    }
}

struct Inventario: Decodable, Hashable {
    var pacotes: [String], desativados: [String], terceiros: [String], home: String?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        pacotes = c.ts("pacotes"); desativados = c.ts("desativados"); terceiros = c.ts("terceiros"); home = c.t("home")
    }
}

struct PerfilTV: Decodable, Hashable {
    var desativados: [String] = [], manter: [String] = []
    var launcherInstalado = false
    var launcherConfig: JSONValor?
    var launcher: JSONValor?          // o objeto inteiro, para mandar de volta sem perder campos
    var papeis: [String] = []
    var testeLauncher = false
    var homeDeFabrica: String?
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        desativados = c.ts("desativados"); manter = c.ts("manter")
        launcher = c.v("launcher")
        launcherInstalado = launcher?["instalado"]?.logico ?? false
        if let cfg = launcher?["config"], cfg != .nulo { launcherConfig = cfg }
        papeis = launcher?["papeis"]?.textos ?? []
        testeLauncher = c.b("testeLauncher"); homeDeFabrica = c.t("homeDeFabrica")
    }
}

struct TV: Decodable, Identifiable, Hashable {
    var id: String
    var nome: String
    var local, ip, tipo, serial, castId, tailnetIp, rede, lista, visto, vistoPor, capturaEm, criadaEm: String?
    var porta: Int
    var adbTls, temCaptura: Bool
    var sondagem: Sondagem?
    var inventario: Inventario?
    var perfil: PerfilTV
    var registroEm: String?
    var registroPacotes: Int?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.t("id") ?? UUID().uuidString; nome = c.t("nome") ?? "TV"
        local = c.t("local"); ip = c.t("ip"); tipo = c.t("tipo"); serial = c.t("serial"); castId = c.t("castId")
        tailnetIp = c.t("tailnetIp"); rede = c.t("rede"); lista = c.t("lista"); visto = c.t("visto"); vistoPor = c.t("vistoPor")
        capturaEm = c.t("capturaEm"); criadaEm = c.t("criadaEm")
        porta = Int(c.n("porta") ?? 5555)
        adbTls = c.b("adbTls"); temCaptura = c.b("temCaptura")
        sondagem = c.o("sondagem"); inventario = c.o("inventario"); perfil = c.o("perfil") ?? PerfilTV()
        let r = c.v("registro")
        registroEm = r?["criadoEm"]?.texto; registroPacotes = r?["pacotes"]?.numero.map { Int($0) }
    }
    var carro: Bool { tipo == "carro" }
    /// "192.168.0.43" ou "192.168.0.4:5188"
    var endereco: String { (ip ?? "") + (porta != 5555 ? ":\(porta)" : "") }
    var descricaoModelo: String? {
        guard let s = sondagem else { return nil }
        return [s.fabricante, s.modelo].compactMap { $0 }.joined(separator: " ")
    }
}

struct Tarefa: Decodable, Identifiable, Hashable {
    var id, tvId, titulo, status: String
    var criadaPor, criadaEm, assumidaPor, resumo, erro, execucao: String?
    var log: [String]
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.t("id") ?? ""; tvId = c.t("tvId") ?? ""; titulo = c.t("titulo") ?? ""; status = c.t("status") ?? ""
        criadaPor = c.t("criadaPor"); criadaEm = c.t("criadaEm"); assumidaPor = c.t("assumidaPor")
        resumo = c.t("resumo"); erro = c.t("erro"); execucao = c.t("execucao")
        log = (c.v("log")?.lista ?? []).compactMap { $0["l"]?.texto ?? $0.texto }
    }
}

struct PedidoClaude: Decodable, Identifiable, Hashable {
    var id, texto, status: String
    var tvId, origem, criadoEm, resposta: String?
    var lido: Bool
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.t("id") ?? ""; texto = c.t("texto") ?? ""; status = c.t("status") ?? ""
        tvId = c.t("tvId"); origem = c.t("origem"); criadoEm = c.t("criadoEm"); resposta = c.t("resposta"); lido = c.b("lido")
    }
}

struct AparelhoTVs: Decodable, Hashable {
    var id, nome: String
    var plataforma, visto: String?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.t("id") ?? ""; nome = c.t("nome") ?? "aparelho"; plataforma = c.t("plataforma"); visto = c.t("visto")
    }
}

struct Descoberta: Hashable, Identifiable {
    var ip, nome, modelo, castId: String
    var compativel: Bool
    var aparelho, rede, em: String?
    var id: String { ip + castId }
}

struct Papeis: Hashable {
    var arquivos: [String]
    var minutos = 30
    var ordem = "sequential"
    var substituir = true
}

struct Preset: Decodable, Identifiable, Hashable {
    var id: String
    var nome = "", descricao = ""
    var apps: [String] = [], apks: [String] = [], desativar: [String] = []
    var launcher: JSONValor?          // { config: {...} } ou nada
    var papeis: Papeis?
    var dns: String?
    var atualizadoEm: String?
    init(id: String = "novo") { self.id = id }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        id = c.t("id") ?? "novo"; nome = c.t("nome") ?? ""; descricao = c.t("descricao") ?? ""
        apps = c.ts("apps"); apks = c.ts("apks"); desativar = c.ts("desativar")
        if let l = c.v("launcher"), l != .nulo { launcher = l }
        if let p = c.v("papeis"), p != .nulo, !p["arquivos"].map({ $0.textos }).isNilOrVazio {
            papeis = Papeis(arquivos: p["arquivos"]?.textos ?? [], minutos: Int(p["minutos"]?.numero ?? 30),
                            ordem: p["ordem"]?.texto ?? "sequential", substituir: p["substituir"]?.logico ?? true)
        }
        if let v = c.v("dns"), v != .nulo { dns = v.texto ?? "" }
        atualizadoEm = c.t("atualizadoEm")
    }
    var dock: [String] {
        get { launcher?["config"]?["dock_apps"]?.textos ?? [] }
        set { mudarConfig("dock_apps", .lista(newValue.map { .texto($0) })) }
    }
    var colunas: Int {
        get { Int(launcher?["config"]?["columns"]?.numero ?? 4) }
        set { mudarConfig("columns", .numero(Double(newValue))) }
    }
    private mutating func mudarConfig(_ k: String, _ v: JSONValor) {
        var l = launcher?.objeto ?? [:]
        var cfg = l["config"]?.objeto ?? [:]
        cfg[k] = v; l["config"] = .objeto(cfg); launcher = .objeto(l)
    }
    /// Corpo para POST/PATCH /tvs/api/presets
    var corpo: [String: Any] {
        var b: [String: Any] = ["nome": nome, "descricao": descricao, "apps": apps, "apks": apks, "desativar": desativar,
                                "launcher": launcher?.qualquer ?? NSNull(), "dns": dns ?? NSNull()]
        if let p = papeis { b["papeis"] = ["arquivos": p.arquivos, "minutos": p.minutos, "ordem": p.ordem, "substituir": p.substituir] }
        else { b["papeis"] = NSNull() }
        return b
    }
    /// O que o preset faz, em palavras curtas (como descreverPreset da web)
    var descricaoCurta: String {
        var d: [String] = []
        if !apps.isEmpty || !apks.isEmpty { d.append("\(apps.count + apks.count) app(s)") }
        if !desativar.isEmpty { d.append("desativa \(desativar.count)") }
        if launcher != nil { d.append("launcher limpo") }
        if let p = papeis { d.append("\(p.arquivos.count) papel(éis) de parede") }
        if let dns { d.append(dns.isEmpty ? "DNS padrão" : "DNS " + dns) }
        return d.isEmpty ? "vazio" : d.joined(separator: " · ")
    }
}

extension Optional where Wrapped == [String] { var isNilOrVazio: Bool { self?.isEmpty ?? true } }

struct ArquivoServidor: Decodable, Hashable, Identifiable {
    var arquivo, nome: String
    var id: String { arquivo }
    var video: Bool { arquivo.lowercased().hasSuffix(".mp4") }
    var apk: Bool { arquivo.lowercased().hasSuffix(".apk") }
}

struct EstadoTVs: Decodable {
    var versao: String?
    var aparelho: String?
    var aparelhos: [String: AparelhoTVs]
    var tvs: [TV]
    var tarefas: [Tarefa]
    var pedidos: [PedidoClaude]
    var presets: [Preset]
    var descobertas: [Descoberta]
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Chave.self)
        versao = c.t("versao"); aparelho = c.t("aparelho")
        aparelhos = (try? c.decodeIfPresent([String: AparelhoTVs].self, forKey: Chave("aparelhos"))) ?? [:]
        tvs = c.l("tvs"); tarefas = c.l("tarefas"); pedidos = c.l("pedidos"); presets = c.l("presets")
        var ds: [Descoberta] = []
        for (ap, v) in c.v("descobertas")?.objeto ?? [:] {
            for i in v["itens"]?.lista ?? [] {
                ds.append(Descoberta(ip: i["ip"]?.texto ?? "", nome: i["nome"]?.texto ?? "", modelo: i["modelo"]?.texto ?? "",
                                     castId: i["castId"]?.texto ?? "", compativel: i["compativel"]?.logico ?? false,
                                     aparelho: ap, rede: v["rede"]?.texto, em: v["em"]?.texto))
            }
        }
        descobertas = ds
    }
}

// ---------- catálogo das listas testadas do CleanYourTV (core/catalogo.json) ----------
struct ListaTestada: Decodable, Identifiable, Hashable {
    struct Pacote: Decodable, Hashable { let p: String; let g: String?; let c: String? }
    let id: String
    let titulo: String
    let marca: String?
    let so: String?
    let plataformas: [String]
    let cabecalho: [String]
    let pacotes: [Pacote]
}
struct CatalogoListas: Decodable { let itens: [ListaTestada] }

extension CatalogoListas {
    /// As listas que mais combinam com a TV sondada (mesma pontuação de core/catalogo.js)
    func sugerir(_ s: Sondagem?, max: Int = 5) -> [ListaTestada] {
        guard let s else { return [] }
        let marca = (s.fabricante ?? s.marca ?? "").lowercased(), plat = (s.plataforma ?? "").lowercased()
        let modelo = (s.modelo ?? "").lowercased(), android = s.android ?? ""
        let platLimpa = plat.replacingOccurrences(of: "[^a-z0-9]", with: "", options: .regularExpression)
        let pont: [(ListaTestada, Int)] = itens.map { i in
            var p = 0
            let tit = (i.titulo + " " + i.id + " " + i.cabecalho.joined(separator: " ")).lowercased()
            if !marca.isEmpty && (i.marca ?? "").lowercased() == marca { p += 3 }
            if !plat.isEmpty && i.plataformas.contains(where: { $0.lowercased() == plat }) { p += 8 }
            if !platLimpa.isEmpty && tit.range(of: "\\b\(platLimpa)\\b", options: .regularExpression) != nil { p += 4 }
            if !modelo.isEmpty && tit.contains(modelo) { p += 2 }
            if !android.isEmpty && (i.so ?? "").contains(android) { p += 1 }
            if let f = s.firmware?.split(separator: " ").first, tit.contains(f.lowercased()) { p += 3 }
            return (i, p)
        }
        return pont.filter { $0.1 >= 4 }.sorted { $0.1 > $1.1 }.prefix(max).map(\.0)
    }
}
