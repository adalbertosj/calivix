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
    /// "OmniView" nas câmeras que vêm dele; nil nas placas do servidor
    let origem: String?

    enum K: String, CodingKey { case id, nome, nomeOriginal, temSom, ajustes, modo, assistindo, ocupada, maxF, origem }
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
    }
}

/// Ligação do servidor do Calivix com o OmniView (as câmeras dele aparecem no No Ar)
struct OmniViewAr: Decodable, Hashable { let conectado: Bool; let servidor: String?; let cameras: Int?; let erro: String? }

struct ListaAr: Decodable {
    let disponivel: Bool
    let motivo: String?
    let qualidades: [QualidadeAr]
    let fontes: [FonteAr]
    var omniview: OmniViewAr? = nil
    enum K: String, CodingKey { case disponivel, motivo, qualidades, fontes, omniview }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        disponivel = (try? c.decode(Bool.self, forKey: .disponivel)) ?? false
        motivo = try? c.decode(String.self, forKey: .motivo)
        qualidades = (try? c.decode([QualidadeAr].self, forKey: .qualidades)) ?? []
        fontes = (try? c.decode([FonteAr].self, forKey: .fontes)) ?? []
        omniview = try? c.decode(OmniViewAr.self, forKey: .omniview)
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
    func conectarOmniView(url: String, codigo: String) async throws -> OmniViewAr { try await chamar("POST", "/api/aovivo/omniview", ["url": url, "codigo": codigo], espera: 20) }
    func desconectarOmniView() async throws -> OmniViewAr { try await chamar("DELETE", "/api/aovivo/omniview") }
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
