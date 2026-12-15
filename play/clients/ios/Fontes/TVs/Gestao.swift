// Estado da gestão das TVs: lê /tvs/api/estado, ouve os eventos do servidor (/tvs/api/eventos) para ficar em
// dia com os outros aparelhos, e cria as tarefas. Quem executa as tarefas nas TVs é o servidor (na hora, se
// alcançar a TV; senão ele guarda e tenta de novo), como no app Calivix de antes.
import SwiftUI
import AVFoundation
import PhotosUI
import Network

enum RotaTV: Hashable {
    case tv(String)
    case presets
    case preset(String)      // id ou "novo" (o rascunho fica em GestaoTVs.rascunho)
    case descobrir
    case claude
}

@MainActor
final class GestaoTVs: ObservableObject {
    @Published var e: EstadoTVs?
    @Published var erro: String?
    @Published var aviso: String?
    @Published var caminho = NavigationPath()
    @Published var logs: [String: [String]] = [:]      // linhas que chegaram ao vivo, por tarefa
    @Published var catalogo: CatalogoListas?
    @Published var arquivos: [ArquivoServidor] = []
    var rascunho: Preset?
    private var ouvindo: Task<Void, Never>?
    private var recarga: Task<Void, Never>?
    let api = Api.shared

    // ---------- servidor ----------
    func chamar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: [String: Any]? = nil, espera: TimeInterval = 30) async throws -> T {
        try await api.chamar(metodo, "/tvs/api" + caminho, corpo, espera: espera)
    }
    /// Chama e mostra o erro (se houver) no aviso; devolve se deu certo
    @discardableResult
    func fazer(_ metodo: String, _ caminho: String, _ corpo: [String: Any]? = nil, espera: TimeInterval = 30) async -> Bool {
        do { let _: Api.Ok = try await chamar(metodo, caminho, corpo, espera: espera); return true }
        catch { avisar(error.localizedDescription); return false }
    }

    func iniciar() {
        if e == nil { Task { await atualizar() } }
        guard ouvindo == nil else { return }
        ouvindo = Task { await ouvir() }
    }
    func parar() { ouvindo?.cancel(); ouvindo = nil }

    func atualizar() async {
        do { e = try await chamar("GET", "/estado"); erro = nil }
        catch { if e == nil { erro = error.localizedDescription } }
    }
    private func atualizarLogo() {
        recarga?.cancel()
        recarga = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { await atualizar() } }
    }

    /// Eventos do servidor (SSE): mudou algo noutro aparelho → recarrega; linha de log → mostra na hora
    private func ouvir() async {
        while !Task.isCancelled {
            if let u = URL(string: api.servidor + "/tvs/api/eventos?token=" + (api.token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) {
                var r = URLRequest(url: u); r.timeoutInterval = 3600
                r.setValue("Bearer " + api.token, forHTTPHeaderField: "Authorization")
                do {
                    let (bytes, _) = try await URLSession.shared.bytes(for: r)
                    for try await linha in bytes.lines {
                        guard linha.hasPrefix("data:"), let d = linha.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
                              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                        if j["tipo"] as? String == "log", let t = j["tarefa"] as? String, let l = j["l"] as? String {
                            logs[t, default: []].append(l)
                        } else { atualizarLogo() }
                    }
                } catch {}
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }

    func avisar(_ s: String, segundos: Double = 3.5) {
        aviso = s
        Task { try? await Task.sleep(for: .seconds(segundos)); if aviso == s { aviso = nil } }
    }

    // ---------- consultas ----------
    func tv(_ id: String) -> TV? { e?.tvs.first { $0.id == id } }
    func tarefas(_ tv: TV) -> [Tarefa] { (e?.tarefas ?? []).filter { $0.tvId == tv.id } }
    func pendentes(_ tv: TV) -> Int { tarefas(tv).filter { $0.status == "pendente" }.count }
    func nomeAparelho(_ id: String?) -> String {
        guard let id else { return "outro aparelho" }
        if id == "servidor" { return "servidor" }
        if id == "claude" { return "Claude" }
        return e?.aparelhos[id]?.nome ?? "outro aparelho"
    }
    private var tokenURL: String { api.token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    func capturaURL(_ tv: TV) -> URL? {
        guard tv.temCaptura else { return nil }
        let v = (tv.capturaEm ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "\(api.servidor)/tvs/api/tvs/\(tv.id)/captura?token=\(tokenURL)&v=\(v)")
    }
    func arquivoURL(_ a: String) -> URL? {
        URL(string: "\(api.servidor)/tvs/api/arquivos/\(a.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? a)?token=\(tokenURL)")
    }
    /// Sugestões da busca na rede que ainda não estão cadastradas
    var novasDescobertas: [Descoberta] {
        guard let e else { return [] }
        let jaTem: (Descoberta) -> Bool = { i in
            e.tvs.contains { t in (!i.castId.isEmpty && t.castId == i.castId) || (t.ip == i.ip && ((t.castId ?? "").isEmpty || i.castId.isEmpty)) }
        }
        var vistos = Set<String>()
        return e.descobertas.filter { !jaTem($0) && vistos.insert($0.id).inserted }
    }

    func carregarCatalogo() async {
        guard catalogo == nil else { return }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("catalogo-tvs.json")
        if let d = try? Data(contentsOf: cache), let c = try? JSONDecoder().decode(CatalogoListas.self, from: d) { catalogo = c }
        guard let r = api.pedido("/tvs/core/catalogo.json") else { return }
        if let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
           let c = try? JSONDecoder().decode(CatalogoListas.self, from: d) {
            catalogo = c; try? d.write(to: cache)
        }
    }
    func carregarArquivos() async {
        struct R: Decodable { let arquivos: [ArquivoServidor] }
        if let r: R = try? await chamar("GET", "/arquivos") { arquivos = r.arquivos }
    }

    // ---------- tarefas ----------
    /// Cria a tarefa no servidor, que a executa assim que alcançar a TV
    @discardableResult
    func pedir(_ tv: TV, _ titulo: String, _ acoes: [[String: Any]], silencioso: Bool = false) async -> Bool {
        let ok = await fazer("POST", "/tarefas", ["tvId": tv.id, "titulo": titulo, "acoes": acoes])
        if ok && !silencioso { avisar("Pedido guardado. O servidor aplica agora se alcançar a TV; senão, aplica assim que ela voltar ao alcance.", segundos: 5) }
        await atualizar()
        return ok
    }

    // ---------- arquivos (papéis de parede, vídeos e APKs) ----------
    func enviarArquivo(nome: String, dados: Data) async throws -> String {
        struct R: Decodable { let arquivo: String }
        let r: R = try await chamar("POST", "/arquivos", ["nome": nome, "base64": dados.base64EncodedString()], espera: 300)
        return r.arquivo
    }

    /// Fotos viram JPEG 1920×1080 (cobrem a tela, cortando as sobras pelo centro); vídeos vão em .mp4 (até 40 MB).
    /// Devolve os nomes guardados no servidor, na ordem escolhida.
    func enviarPapeis(_ itens: [PhotosPickerItem]) async throws -> [String] {
        var nomes: [String] = []
        let base = "papel-" + { let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f.string(from: Date()) }()
        for (i, item) in itens.enumerated() {
            let n = "\(base)-\(i + 1)"
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let f = try await item.loadTransferable(type: Filme.self) else { continue }
                defer { try? FileManager.default.removeItem(at: f.url) }
                let mp4 = try await Filme.paraMp4(f.url)
                defer { if mp4 != f.url { try? FileManager.default.removeItem(at: mp4) } }
                let d = try Data(contentsOf: mp4)
                if d.count > 40 * 1024 * 1024 { throw ErroApi(mensagem: "O vídeo \(i + 1) passa de 40 MB", status: 0) }
                nomes.append(try await enviarArquivo(nome: n + ".mp4", dados: d))
            } else {
                guard let d = try await item.loadTransferable(type: Data.self), let img = UIImage(data: d),
                      let jpg = Self.paraTela(img) else { continue }
                nomes.append(try await enviarArquivo(nome: n + ".jpg", dados: jpg))
            }
        }
        await carregarArquivos()
        return nomes
    }

    static func paraTela(_ img: UIImage) -> Data? {
        let W: CGFloat = 1920, H: CGFloat = 1080
        let k = max(W / img.size.width, H / img.size.height)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: f).jpegData(withCompressionQuality: 0.9) { _ in
            img.draw(in: CGRect(x: (W - img.size.width * k) / 2, y: (H - img.size.height * k) / 2, width: img.size.width * k, height: img.size.height * k))
        }
    }
}

/// Um vídeo da fototeca, copiado para um arquivo temporário
struct Filme: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { r in
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (r.file.pathExtension.isEmpty ? "mov" : r.file.pathExtension))
            try FileManager.default.copyItem(at: r.file, to: dst)
            return Filme(url: dst)
        }
    }
    /// Vídeos do iPhone (.mov, HEVC) viram .mp4 H.264 1080p, que qualquer TV toca
    static func paraMp4(_ url: URL) async throws -> URL {
        if url.pathExtension.lowercased() == "mp4" { return url }
        let ativo = AVURLAsset(url: url)
        guard let s = AVAssetExportSession(asset: ativo, presetName: AVAssetExportPreset1920x1080) else {
            throw ErroApi(mensagem: "Não deu para converter o vídeo", status: 0)
        }
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        s.shouldOptimizeForNetworkUse = true
        try await s.export(to: dst, as: .mp4)
        return dst
    }
}

// ---------- descoberta na rede deste aparelho ----------
/// Varre a sub-rede /24 em que o iPhone/iPad está, procurando portas que denunciam TVs e TV boxes
/// (como js/motor.js fazia nos apps antigos).
enum Varredura {
    static let portas: [Int: String] = [5555: "adb", 8008: "cast", 8009: "cast", 6466: "atvremote", 8060: "roku", 8001: "samsung",
                                        8002: "samsung", 3001: "lg", 1926: "philips", 7000: "airplay"]

    /// IP deste aparelho na rede local (Wi-Fi ou cabo), ignorando a Tailnet e o 4G/5G
    static func ipLocal() -> String? {
        var lista: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&lista) == 0, let primeira = lista else { return nil }
        defer { freeifaddrs(lista) }
        var achado: String?
        for p in sequence(first: primeira, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let end = i.ifa_addr, end.pointee.sa_family == UInt8(AF_INET) else { continue }
            let nome = String(cString: i.ifa_name)
            guard nome.hasPrefix("en") else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(end, socklen_t(end.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: buf)
            let n = ip.split(separator: ".").compactMap { Int($0) }
            guard n.count == 4, n[0] == 10 || (n[0] == 172 && n[1] >= 16 && n[1] < 32) || (n[0] == 192 && n[1] == 168) else { continue }
            achado = ip
            if nome == "en0" { break }
        }
        return achado
    }

    static func portaAberta(_ host: String, _ porta: Int, ms: Int) async -> Bool {
        guard let p = NWEndpoint.Port(rawValue: UInt16(porta)) else { return false }
        let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
        let fila = DispatchQueue(label: "calivix.varredura")
        return await withCheckedContinuation { cont in
            var feito = false
            let acabar: (Bool) -> Void = { ok in fila.async { if !feito { feito = true; c.cancel(); cont.resume(returning: ok) } } }
            c.stateUpdateHandler = { s in
                switch s { case .ready: acabar(true); case .failed, .waiting: acabar(false); default: break }
            }
            c.start(queue: fila)
            fila.asyncAfter(deadline: .now() + .milliseconds(ms)) { acabar(false) }
        }
    }

    /// Devolve os candidatos no formato que /tvs/api/descobertas guarda
    static func descobrir(progresso: @escaping @MainActor (Double) -> Void) async throws -> (rede: String, itens: [[String: Any]]) {
        guard let ip = ipLocal() else { throw ErroApi(mensagem: "Este aparelho não está num Wi-Fi (ou rede cabeada) agora", status: 0) }
        let base = ip.split(separator: ".").prefix(3).joined(separator: ".")
        let hosts = (1..<255).map { "\(base).\($0)" }.filter { $0 != ip }
        var achados: [(String, [Int])] = []
        let lote = 32
        for i in stride(from: 0, to: hosts.count, by: lote) {
            let parte = Array(hosts[i..<min(i + lote, hosts.count)])
            let r = await withTaskGroup(of: (String, Int, Bool).self) { g in
                for h in parte { for p in portas.keys { g.addTask { (h, p, await portaAberta(h, p, ms: 600)) } } }
                var m: [String: [Int]] = [:]
                for await (h, p, ok) in g where ok { m[h, default: []].append(p) }
                return m
            }
            achados += r.map { ($0.key, $0.value.sorted()) }
            await progresso(min(1, Double(i + lote) / Double(hosts.count)))
        }
        var itens: [[String: Any]] = []
        for (host, ps) in achados.sorted(by: { $0.0.localizedStandardCompare($1.0) == .orderedAscending }) {
            var tipos: [String] = []
            for p in ps { if let t = portas[p], !tipos.contains(t) { tipos.append(t) } }
            guard tipos.contains(where: { ["adb", "cast", "atvremote", "roku", "samsung", "lg", "philips"].contains($0) }) else { continue }
            var nome = "", modelo = "", castId = ""
            var compativel = tipos.contains("adb") || tipos.contains("cast") || tipos.contains("atvremote")
            if tipos.contains("cast"), let u = URL(string: "http://\(host):8008/setup/eureka_info?params=name,device_info") {
                var r = URLRequest(url: u); r.timeoutInterval = 2.5
                if let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    nome = j["name"] as? String ?? ""; castId = j["ssdp_udn"] as? String ?? ""
                    let di = j["device_info"] as? [String: Any]
                    modelo = di?["model_name"] as? String ?? di?["manufacturer"] as? String ?? ""
                }
            }
            if tipos.contains("roku") && nome.isEmpty { nome = "Roku" }
            if tipos.contains("samsung") { if nome.isEmpty { nome = "Samsung (Tizen)" }; compativel = tipos.contains("adb") }
            if tipos.contains("lg") { if nome.isEmpty { nome = "LG (webOS)" }; compativel = tipos.contains("adb") }
            itens.append(["ip": host, "portas": ps, "tipos": tipos, "nome": nome, "modelo": modelo, "castId": castId,
                          "compativel": compativel, "adbAberto": tipos.contains("adb")])
        }
        return (ip, itens)
    }
}
