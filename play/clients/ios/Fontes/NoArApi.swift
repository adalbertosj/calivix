// Ao vivo › No Ar: as placas de captura ligadas no Umbrel (GET /api/aovivo), nomes e qualidade (PATCH), a troca de
// SDP do WebRTC com o go2rtc do servidor e as medidas (como play/server/public/app/aovivo.js e noar.js).
import Foundation

struct QualidadeAr: Decodable, Hashable { let id: String; let nome: String }
struct AjustesAr: Decodable, Hashable { var qualidade: String; var fps: Int; var som: Bool }
struct ModoAr: Decodable, Hashable { let saidaAltura: Int?; let fps: Double? }

struct FonteAr: Decodable, Identifiable, Hashable {
    let id: String
    var nome: String
    let nomeOriginal: String
    let temSom: Bool
    var ajustes: AjustesAr
    let modo: ModoAr?
    let assistindo: Int
    let ocupada: Bool
    let maxF: Double
    /// O aplicativo que compartilha a câmera, ou "Câmera de rede"; nil nas placas do servidor
    let origem: String?
    /// id do grupo na aba No Ar
    var grupo: String?

    enum K: String, CodingKey { case id, nome, nomeOriginal, temSom, ajustes, modo, assistindo, ocupada, maxF, origem, grupo }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        nomeOriginal = (try? c.decode(String.self, forKey: .nomeOriginal)) ?? "Placa de captura"
        nome = (try? c.decode(String.self, forKey: .nome)) ?? nomeOriginal
        temSom = (try? c.decode(Bool.self, forKey: .temSom)) ?? false
        ajustes = (try? c.decode(AjustesAr.self, forKey: .ajustes)) ?? AjustesAr(qualidade: "alta", fps: 30, som: true)
        modo = try? c.decode(ModoAr.self, forKey: .modo)
        assistindo = (try? c.decode(Int.self, forKey: .assistindo)) ?? 0
        ocupada = (try? c.decode(Bool.self, forKey: .ocupada)) ?? false
        maxF = (try? c.decode(Double.self, forKey: .maxF)) ?? 30
        origem = try? c.decode(String.self, forKey: .origem)
        grupo = try? c.decode(String.self, forKey: .grupo)
    }
}

/// Aplicativo que compartilha câmeras com o Calivix (docs/cameras-compartilhadas.md).
/// estado: pendente, ligada, recusada, vencida ou removida
struct ConexaoAr: Decodable, Identifiable, Hashable { let id: String; let app: String; let servidor: String; let estado: String; let cameras: Int; let erro: String; let codigo: String? }
struct CameraRedeAr: Decodable, Identifiable, Hashable { let id: String; let nome: String; let endereco: String }
struct AplicativoAr: Decodable, Identifiable, Hashable { let id: String; let app: String; let servidor: String; let estado: String? }
struct AplicativosAr: Decodable { let aplicativos: [AplicativoAr] }
struct OrigensAr: Decodable { let conexoes: [ConexaoAr]; let rede: [CameraRedeAr]; let nova: String? }

struct GrupoAr: Decodable, Identifiable, Hashable { let id: String; let nome: String }
struct GruposAr: Decodable { let grupos: [GrupoAr] }

struct ListaAr: Decodable {
    let disponivel: Bool
    let motivo: String?
    let qualidades: [QualidadeAr]
    let fontes: [FonteAr]
    /// nil quando o servidor é antigo e não conhece as câmeras compartilhadas
    var conexoes: [ConexaoAr]? = nil
    var rede: [CameraRedeAr] = []
    /// na ordem da tela; nil quando o servidor é antigo
    var grupos: [GrupoAr]? = nil
    enum K: String, CodingKey { case disponivel, motivo, qualidades, fontes, conexoes, rede, grupos }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        disponivel = (try? c.decode(Bool.self, forKey: .disponivel)) ?? false
        motivo = try? c.decode(String.self, forKey: .motivo)
        qualidades = (try? c.decode([QualidadeAr].self, forKey: .qualidades)) ?? []
        fontes = (try? c.decode([FonteAr].self, forKey: .fontes)) ?? []
        conexoes = try? c.decode([ConexaoAr].self, forKey: .conexoes)
        rede = (try? c.decode([CameraRedeAr].self, forKey: .rede)) ?? []
        grupos = try? c.decode([GrupoAr].self, forKey: .grupos)
    }
}

extension FonteAr {
    /// "1080p · 30 fps · Alta · com som · 1 assistindo"
    func descricao(_ qualidades: [QualidadeAr]) -> String {
        var p: [String] = []
        if let o = origem { p.append(o) }
        if let m = modo, let a = m.saidaAltura { p.append("\(a)p · \(Int((m.fps ?? 30).rounded())) fps") }
        if let q = qualidades.first(where: { $0.id == ajustes.qualidade }) {
            p.append(origem != nil && q.id == "maxima" ? "Original" : q.nome.replacingOccurrences(of: #" \(.*\)"#, with: "", options: .regularExpression))
        }
        p.append(temSom ? (ajustes.som ? "com som" : "som desligado") : "sem som")
        if assistindo > 0 { p.append(assistindo == 1 ? "1 assistindo" : "\(assistindo) assistindo") }
        return p.joined(separator: " · ")
    }
}

extension Api {
    func listaAr() async throws -> ListaAr { try await chamar("GET", "/api/aovivo", espera: 15) }
    /// Aplicativos que compartilham câmeras: neste servidor (sem endereço) ou em outro
    func procurarAr(_ endereco: String = "") async throws -> [AplicativoAr] {
        let r: AplicativosAr = try await chamar("POST", "/api/aovivo/procurar", ["endereco": endereco], espera: 45)
        return r.aplicativos
    }
    func pedirAcessoAr(_ id: String) async throws -> OrigensAr { try await chamar("POST", "/api/aovivo/conexoes", ["id": id], espera: 15) }
    func desconectarAr(_ id: String) async throws -> OrigensAr { try await chamar("DELETE", "/api/aovivo/conexoes/\(id)") }
    func adicionarRedeAr(_ corpo: [String: Any]) async throws -> OrigensAr { try await chamar("POST", "/api/aovivo/rede", corpo, espera: 45) }
    func removerRedeAr(_ id: String) async throws -> OrigensAr { try await chamar("DELETE", "/api/aovivo/rede/\(id)") }
    func criarGrupoAr(_ corpo: [String: Any]) async throws -> GruposAr { try await chamar("POST", "/api/aovivo/grupos", corpo) }
    func alterarGrupoAr(_ id: String, _ corpo: [String: Any]) async throws -> GruposAr { try await chamar("PATCH", "/api/aovivo/grupos/\(id)", corpo) }
    func desfazerGrupoAr(_ id: String) async throws -> GruposAr { try await chamar("DELETE", "/api/aovivo/grupos/\(id)") }
    func alterarAr(_ id: String, _ corpo: [String: Any]) async throws -> FonteAr { try await chamar("PATCH", "/api/aovivo/\(id)", corpo) }

    /// Oferta SDP deste aparelho → resposta SDP do go2rtc
    func webrtcAr(_ id: String, sdp: String, nivel: Int) async throws -> String {
        guard let u = url("/api/aovivo/\(id)/webrtc" + (nivel > 0 ? "?nivel=\(nivel)" : "")) else { throw ErroApi(mensagem: "Endereço do servidor inválido", status: 0) }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.timeoutInterval = 20
        r.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        r.httpBody = Data(sdp.utf8)
        let (dados, resp): (Data, URLResponse)
        do { (dados, resp) = try await URLSession.shared.data(for: r) }
        catch { throw ErroApi(mensagem: "Sem conexão com o servidor.", status: 0) }
        let st = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(st) else {
            let m = (try? JSONSerialization.jsonObject(with: dados) as? [String: Any])?["erro"] as? String
            if st == 401 { await MainActor.run { aoPerderSessao?() } }
            throw ErroApi(mensagem: m ?? "O servidor respondeu \(st)", status: st)
        }
        return String(decoding: dados, as: UTF8.self)
    }

    /// Medidas para o registro do servidor (para entender de onde vêm os trancos)
    func medidasAr(_ id: String, _ corpo: [String: Any]) {
        guard var r = pedido("/api/aovivo/\(id)/medidas") else { return }
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: corpo)
        URLSession.shared.dataTask(with: r).resume()
    }
}
