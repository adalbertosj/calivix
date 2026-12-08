// Estado do app: a lista de aparelhos, qual está sendo controlado e o que está no ar no No Ar.
import Foundation
import SwiftUI
#if os(iOS)
import UIKit
import GameController
#else
import WatchKit
#endif

@MainActor
final class Modelo: ObservableObject {
    @Published var entrou = !Api.shared.token.isEmpty { didSet { Ponte.shared.enviar() } }
    @Published var situacao: Situacao?
    @Published var erro: String?
    @Published var aviso: String?
    /// Escolha manual (aba Aparelhos); sem ela, vale o aparelho ligado na placa que está no ar.
    @Published var escolhido: String? = UserDefaults.standard.string(forKey: "aparelho") {
        didSet { UserDefaults.standard.set(escolhido, forKey: "aparelho") }
    }
    private var timer: Timer?
    #if os(iOS)
    private let toque = UIImpactFeedbackGenerator(style: .light)
    private func tocar(_ forca: CGFloat = 1) { toque.impactOccurred(intensity: forca) }
    #else
    private func tocar(_ forca: CGFloat = 1) { WKInterfaceDevice.current().play(.click) }
    #endif

    var aparelhos: [Aparelho] { (situacao?.aparelhos ?? []).filter { $0.oculto != true } }
    var esquecidos: [Aparelho] { (situacao?.aparelhos ?? []).filter { $0.oculto == true } }
    /// Teclado físico (iPad com teclado): com Ativado, setas, Enter e o que for digitado vão para a TV
    @Published var tecladoAtivo = UserDefaults.standard.object(forKey: "teclado") as? Bool ?? true {
        didSet { UserDefaults.standard.set(tecladoAtivo, forKey: "teclado") }
    }
    /// Tudo vai para a TV em fila: as teclas e o texto chegam na ordem em que foram dados
    private var fila: Task<Void, Never>?
    private func naFila(_ f: @escaping () async -> Void) {
        let antes = fila
        fila = Task { await antes?.value; await f() }
    }
    /// A placa no ar (alguém assistindo) com um aparelho ligado nela.
    var noAr: PlacaNoAr? {
        let l = situacao?.noAr ?? []
        return l.first { $0.assistindo > 0 && $0.aparelho != nil } ?? (l.count == 1 && l[0].aparelho != nil ? l[0] : nil)
    }
    var atual: Aparelho? {
        if let e = escolhido, let a = aparelhos.first(where: { $0.id == e }) { return a }
        if let p = noAr?.aparelho, let a = aparelhos.first(where: { $0.id == p }) { return a }
        return aparelhos.first { $0.pronto }
    }
    var placaDoAtual: PlacaNoAr? { (situacao?.noAr ?? []).first { $0.aparelho == atual?.id } }

    func iniciar() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in Task { await self?.atualizar(silencioso: true) } }
        // ao voltar para o app (o relógio pode ter trocado de caminho: pelo iPhone ou pelo Wi-Fi), escolhe de novo
        // o endereço que responde mais rápido e já deixa a conexão aberta para a primeira tecla
        Task { await Api.shared.escolher(); await atualizar() }
    }
    func parar() { timer?.invalidate(); timer = nil }

    func atualizar(silencioso: Bool = false) async {
        guard entrou else { return }
        do { situacao = try await Api.shared.situacao(); erro = nil; if let e = situacao?.endereco, !e.isEmpty, Api.shared.casa.isEmpty { Api.shared.casa = e } }
        catch let e as ErroApi where e.status == 401 { sair() }
        catch { if !silencioso || situacao == nil { erro = error.localizedDescription } }
    }

    func usar(_ a: Aparelho?) {
        ensinando = a?.infravermelho == true && (a?.aprendidas ?? []).isEmpty
        escolhido = a?.id
        if let a { Task { if let n = try? await Api.shared.conectar(a.id) { trocar(n) } } }
    }
    private func trocar(_ a: Aparelho) {
        guard var s = situacao, let i = s.aparelhos?.firstIndex(where: { $0.id == a.id }) else { return }
        s.aparelhos?[i] = a; situacao = s
    }

    // ---------- infravermelho: ensinar as teclas ----------
    /// Com "Ensinar teclas" ligado, tocar num botão ensina essa tecla (aperta-se a mesma no controle original)
    @Published var ensinando = false {
        didSet { if !ensinando, aprendendo != nil, let id = atual?.id { aprendendo = nil; Task { try? await Api.shared.cancelarAprender(id) } } }
    }
    @Published var aprendendo: String?
    func ensinar(_ t: String) {
        guard let a = atual, aprendendo != t else { return }
        aprendendo = t; tocar()
        Task {
            do { trocar(try await Api.shared.aprender(a.id, t)); aviso = "Tecla ensinada." ; tocar() }
            catch { if !error.localizedDescription.contains("Cancelado") { aviso = error.localizedDescription } }
            if aprendendo == t { aprendendo = nil }
        }
    }

    func tecla(_ t: String) {
        guard let a = atual else { return }
        if a.infravermelho && ensinando { ensinar(t); return }
        naFila {
            do { try await Api.shared.tecla(a.id, t); if self.aviso != nil { self.aviso = nil } }
            catch { self.aviso = error.localizedDescription; await self.atualizar(silencioso: true) }
        }
        tocar() // a vibração depois de o pedido já estar a caminho
    }
    func digitar(_ s: String) {
        guard let a = atual, !s.isEmpty else { return }
        naFila {
            do { try await Api.shared.digitar(a.id, s) } catch { self.aviso = error.localizedDescription }
        }
    }
    // ---------- superfície de toque ----------
    /// Modo da superfície: setas (deslizar = setas, toque = OK) ou mouse (a seta do mouse na TV)
    @Published var modoMouse = UserDefaults.standard.bool(forKey: "toqueMouse") {
        didSet {
            UserDefaults.standard.set(modoMouse, forKey: "toqueMouse")
            if oldValue && !modoMouse { rato(fim: true) } // a seta some da TV
        }
    }
    func vibrar() { tocar(0.6) }

    // ---------- disposição do controle ----------
    /// Botões (direcional redondo), Toque (superfície de deslizar) ou Videogame (direcional no meio). nil = automática:
    /// Toque no iPhone; no iPad, Toque, e Botões enquanto um teclado físico estiver ligado; Botões no relógio.
    static let disposicoes: [(id: String, nome: String)] = [("classico", "Botões"), ("toque", "Toque"), ("jogo", "Videogame")]
    @Published var disposicao: String? = UserDefaults.standard.string(forKey: "disposicao") {
        didSet { UserDefaults.standard.set(disposicao, forKey: "disposicao") }
    }
    var disposicaoAtual: String { disposicao ?? disposicaoAutomatica }
    #if os(iOS)
    @Published var tecladoFisico = GCKeyboard.coalesced != nil
    private var observadores: [NSObjectProtocol] = []
    var disposicaoAutomatica: String {
        UIDevice.current.userInterfaceIdiom == .pad && tecladoFisico ? "classico" : "toque"
    }
    init() {
        let nc = NotificationCenter.default
        for nome in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            observadores.append(nc.addObserver(forName: nome, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.tecladoFisico = GCKeyboard.coalesced != nil }
            })
        }
        Ponte.shared.iniciar(self)
    }
    #else
    /// No relógio, Botões (o direcional ocupa a tela; a coroa é o volume)
    var disposicaoAutomatica: String { "classico" }
    init() { Ponte.shared.iniciar(self) }
    #endif
    // Mouse: os movimentos se juntam enquanto o pedido anterior está a caminho (um por vez para a TV)
    private var rdx = 0.0, rdy = 0.0, rroda = 0.0, rbotoes: [String] = [], rfim = false, rindo = false, ralvo: String?
    func rato(dx: Double = 0, dy: Double = 0, roda: Double = 0, botao: String? = nil, fim: Bool = false) {
        guard let id = atual?.id ?? ralvo else { return }
        if ralvo != id { rdx = 0; rdy = 0; rroda = 0; rbotoes = [] }
        ralvo = id
        rdx += dx; rdy += dy; rroda += roda
        if let b = botao { rbotoes.append(b) }
        if fim { rfim = true }
        guard !rindo else { return }
        rindo = true
        Task {
            while rdx.rounded() != 0 || rdy.rounded() != 0 || rroda.rounded() != 0 || !rbotoes.isEmpty || rfim {
                let x = rdx.rounded(), y = rdy.rounded(), r = rroda.rounded()
                rdx -= x; rdy -= y; rroda -= r
                var corpo: [String: Any] = ["dx": Int(x), "dy": Int(y), "roda": Int(r)]
                if !rbotoes.isEmpty { corpo["botao"] = rbotoes.removeFirst() }
                if rfim && rbotoes.isEmpty { corpo["fim"] = true; rfim = false }
                do { try await Api.shared.mouse(id, corpo); if aviso != nil { aviso = nil } }
                catch { aviso = error.localizedDescription; rdx = 0; rdy = 0; rroda = 0; rbotoes = []; rfim = false }
            }
            rindo = false
        }
    }

    func esquecer(_ a: Aparelho, _ sim: Bool) {
        Task {
            do { try await Api.shared.esquecer(a.id, sim); if sim && escolhido == a.id { escolhido = nil }; await atualizar() }
            catch { aviso = error.localizedDescription }
        }
    }
    func abrir(_ app: String) {
        guard let a = atual else { return }
        tocar()
        Task { do { try await Api.shared.abrir(a.id, app: app) } catch { aviso = error.localizedDescription } }
    }

    func sair() { Api.shared.token = ""; entrou = false; situacao = nil; parar(); Ponte.shared.enviar() }
    /// Chegou o servidor e a senha de acesso do outro aparelho (iPhone → relógio)
    func recebeu(servidor: String, token: String, casa: String?) {
        if let casa { Api.shared.casa = casa }
        guard !servidor.isEmpty, !token.isEmpty else { return }
        if Api.shared.servidor == servidor && Api.shared.token == token && entrou { return }
        Api.shared.servidor = servidor; Api.shared.token = token
        entrou = true; iniciar()
    }
}
