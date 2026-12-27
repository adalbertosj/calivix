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
        if let placa { return l.first { $0.placa == placa } }
        return l.first { $0.assistindo > 0 && $0.aparelho != nil } ?? (l.count == 1 && l[0].aparelho != nil ? l[0] : nil)
    }
    var atual: Aparelho? {
        if let e = escolhido, let a = aparelhos.first(where: { $0.id == e }) { return a }
        if let p = noAr?.aparelho, let a = aparelhos.first(where: { $0.id == p }) { return a }
        if let a = peloNome { return a }
        // com uma placa aberta e sem saber o que está ligado nela, não chuta: a tecla iria para outro aparelho
        if placa != nil { return nil }
        return aparelhos.first { $0.pronto }
    }
    /// 2.0.54: a placa do No Ar que está aberta neste app (controle embutido). O controle é o do aparelho dela.
    var placa: String?
    /// Placa e aparelho com o mesmo nome (o usuário dá o nome às placas): é ele, até a imagem dizer outra coisa
    private var peloNome: Aparelho? {
        guard placa != nil, let p = noAr, p.aparelho == nil else { return nil }
        func n(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let l = aparelhos.filter { $0.pronto && n($0.nome) == n(p.nome) }
        return l.count == 1 ? l[0] : nil
    }
    /// O servidor está descobrindo qual aparelho está ligado na placa aberta
    @Published var detectando = false
    private static var detectados: [String: Date] = [:]
    private func detectar() {
        guard let placa, !detectando, Date().timeIntervalSince(Self.detectados[placa] ?? .distantPast) > 60 else { return }
        Self.detectados[placa] = Date()
        detectando = true
        Task {
            let achou = try? await Api.shared.detectar(placa: placa)
            // a imagem não resolveu (tela escura, vídeo protegido…): vale o de mesmo nome, guardado na placa para os outros apps
            if achou == nil, let a = peloNome { try? await Api.shared.ligarNaPlaca(placa, a.id) }
            if achou != noAr?.aparelho || noAr?.aparelho == nil { await atualizar(silencioso: true) }
            detectando = false
        }
    }
    var placaDoAtual: PlacaNoAr? { atual == nil ? nil : (situacao?.noAr ?? []).first { $0.aparelho == atual?.id } }

    // ---------- super controle ----------
    /// Super controle escolhido (aba Aparelhos); sem escolha de aparelho, vale o que a placa no ar tem como padrão.
    @Published var superEscolhido: String? = UserDefaults.standard.string(forKey: "super") {
        didSet { UserDefaults.standard.set(superEscolhido, forKey: "super") }
    }
    @Published var montando = false
    /// os super controles da lista (os anexos são os botões extras do controle de um aparelho)
    var supers: [SuperControle] { (situacao?.supers ?? []).filter { $0.anexo == nil } }
    func anexo(de a: Aparelho?) -> SuperControle? { guard let a else { return nil }; return situacao?.supers?.first { $0.anexo == a.id } }
    /// 2.0.42: cria os botões extras do controle de um aparelho
    func criarAnexo(_ a: Aparelho) async -> SuperControle? {
        do {
            let n = try await Api.shared.criarSuper(String(a.nome.prefix(40)), anexo: a.id)
            if var sit = situacao { if !(sit.supers ?? []).contains(where: { $0.id == n.id }) { sit.supers = (sit.supers ?? []) + [n] }; situacao = sit }
            return n
        } catch { aviso = error.localizedDescription; return nil }
    }
    var superAtual: SuperControle? {
        if let s = superEscolhido { return supers.first { $0.id == s } }
        if escolhido == nil, let p = noAr?.padrao, p.hasPrefix("super:") { return supers.first { $0.id == String(p.dropFirst(6)) } }
        return nil
    }
    func usarSuper(_ s: SuperControle?, montar: Bool = false) { superEscolhido = s?.id; montando = montar && s != nil }
    func aparelho(_ id: String?) -> Aparelho? { aparelhos.first { $0.id == id } }
    /// Um botão do super controle: a tecla vai para o aparelho dele. Com vários comandos, o servidor executa
    /// a sequência (ou todos juntos), sem depender do app aberto.
    func enviar(_ b: ItemSuper, em sup: SuperControle) {
        // ensinando as teclas do receptor: um botão extra de uma tecla só ensina essa tecla
        if let ax = sup.anexo, ensinando, atual?.id == ax, aparelho(ax)?.infravermelho == true {
            if b.varios { aviso = "Este botão é um atalho de vários comandos: ele usa as teclas já ensinadas. Para ensinar, toque nas teclas de um comando só." }
            else if b.aparelho == ax, let t = b.tecla { ensinar(t) }
            return
        }
        for c in b.lista {
            guard let a = aparelho(c.aparelho) else { aviso = "Esse botão é de um aparelho que não existe mais. Toque em Montar para trocar."; return }
            if a.infravermelho && !(a.aprendidas ?? []).contains(c.tecla) { aviso = "A tecla “\(SuperTabela.nome(c.tecla))” ainda não foi ensinada a \(a.nome): ensine no controle dele (Ensinar)."; return }
        }
        if b.varios {
            Task { do { try await Api.shared.apertarSuper(sup.id, b.id); if aviso != nil { aviso = nil } } catch { aviso = error.localizedDescription } }
            tocar(); return
        }
        guard let a = aparelho(b.aparelho), let t = b.tecla else { return }
        naFila {
            do { try await Api.shared.tecla(a.id, t); if self.aviso != nil { self.aviso = nil } }
            catch { self.aviso = error.localizedDescription }
        }
        tocar()
    }
    func salvarSuper(_ s: SuperControle, nome: String? = nil, itens: [ItemSuper]? = nil, fundo: String? = nil) {
        // já mostra a mudança; o servidor confirma (ou devolve o erro e a lista volta como estava)
        if var sit = situacao, let i = sit.supers?.firstIndex(where: { $0.id == s.id }) {
            if let nome { sit.supers?[i].nome = nome }
            if let itens { sit.supers?[i].itens = itens }
            if let fundo { sit.supers?[i].fundo = fundo }
            situacao = sit
        }
        Task {
            do { let n = try await Api.shared.alterarSuper(s.id, nome: nome, itens: itens, fundo: fundo); if var sit = situacao, let i = sit.supers?.firstIndex(where: { $0.id == n.id }) { sit.supers?[i] = n; situacao = sit } }
            catch { aviso = error.localizedDescription; await atualizar() }
        }
    }

    func iniciar() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in Task { await self?.atualizar(silencioso: true) } }
        // ao voltar para o app (o relógio pode ter trocado de caminho: pelo iPhone ou pelo Wi-Fi), escolhe de novo
        // o endereço que responde mais rápido e já deixa a conexão aberta para a primeira tecla
        Task { await Api.shared.escolher(); await atualizar() }
    }
    func parar() { timer?.invalidate(); timer = nil }
    /// editores abertos (super controle, botões a mais): enquanto houver um, a atualização a cada 4 s espera
    var editando = 0
    private static func igual(_ a: Situacao, _ b: Situacao?) -> Bool {
        guard let b else { return false }
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return (try? e.encode(a)) == (try? e.encode(b))
    }

    func atualizar(silencioso: Bool = false) async {
        guard entrou else { return }
        // 2.0.43: com um editor aberto a atualização automática espera (refazer a tela fechava/fazia pular as listas
        // de escolha); e só troca a situação se ela mudou de fato
        if silencioso && editando > 0 { return }
        do { let n = try await Api.shared.situacao(); if !Self.igual(n, situacao) { situacao = n }; erro = nil; detectar(); if let e = situacao?.endereco, !e.isEmpty, Api.shared.casa.isEmpty { Api.shared.casa = e } }
        catch let e as ErroApi where e.status == 401 { sair() }
        catch { if !silencioso || situacao == nil { erro = error.localizedDescription } }
    }

    func usar(_ a: Aparelho?) {
        superEscolhido = nil; montando = false
        ensinando = a?.infravermelho == true && (a?.aprendidas ?? []).isEmpty
        editandoBotoes = false
        escolhido = a?.id
        // a escolha feita com uma placa aberta fica guardada nela, quando a imagem não tem como descobrir sozinha
        if let a, let p = noAr, placa != nil, p.padrao == nil, p.aparelho != a.id, p.aparelho == nil || (a.metodo != "adb" && a.tvId == nil) {
            Task { try? await Api.shared.ligarNaPlaca(p.placa, a.id); await atualizar(silencioso: true) }
        }
        if let a { Task { if let n = try? await Api.shared.conectar(a.id) { trocar(n) } } }
    }
    private func trocar(_ a: Aparelho) {
        guard var s = situacao, let i = s.aparelhos?.firstIndex(where: { $0.id == a.id }) else { return }
        s.aparelhos?[i] = a; situacao = s
    }

    // ---------- infravermelho: ensinar as teclas ----------
    /// Com "Ensinar teclas" ligado, tocar num botão ensina essa tecla (aperta-se a mesma no controle original)
    @Published var ensinando = false {
        didSet { if ensinando { editandoBotoes = false }; if !ensinando, aprendendo != nil, let id = atual?.id { aprendendo = nil; Task { try? await Api.shared.cancelarAprender(id) } } }
    }
    @Published var aprendendo: String?
    /// 2.0.47: "Editar": tocar num botão abre a edição dele (nome, ícone, esquecer a tecla)
    @Published var editandoBotoes = false { didSet { if editandoBotoes { ensinando = false } } }
    @Published var teclaEditada: String?
    func rotular(_ t: String, texto: String, icone: String) {
        guard let a = atual else { return }
        Task { do { trocar(try await Api.shared.rotular(a.id, t, texto: texto, icone: icone)) } catch { aviso = error.localizedDescription } }
    }
    func esquecerTecla(_ t: String) {
        guard let a = atual else { return }
        Task { do { trocar(try await Api.shared.esquecerTecla(a.id, t)); aviso = "Tecla esquecida: ensine de novo quando quiser." } catch { aviso = error.localizedDescription } }
    }
    /// códigos prontos do modelo: numa tecla só (substitui) ou em todas as que ainda não têm código
    func usarCodigosProntos(_ t: String? = nil) {
        guard let a = atual, let marca = a.codigosProntos else { return }
        let antes = Set(a.aprendidas ?? [])
        Task {
            do {
                let n = try await Api.shared.usarCodigosProntos(a.id, tecla: t); trocar(n)
                let novas = Set(n.aprendidas ?? []).subtracting(antes).count
                aviso = t != nil ? "Tecla com o código da \(marca)." : novas > 0 ? "\(novas) teclas receberam o código da \(marca)." : "Todas as teclas já têm código."
            } catch { aviso = error.localizedDescription }
        }
    }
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
        if a.infravermelho && editandoBotoes { teclaEditada = t; return }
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
    /// 2.0.54: o mouse sobre a imagem da TV vale direto na tela dela, com o controle aberto ou fechado
    @Published var mouseNaImagem = UserDefaults.standard.object(forKey: "mouseNaImagem") as? Bool ?? true {
        didSet { UserDefaults.standard.set(mouseNaImagem, forKey: "mouseNaImagem") }
    }
    /// A seta do Android está na tela da TV (a superfície do controle a liga)
    private(set) var setaNaTv = false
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
    private var rx: Double?, ry: Double? // posição absoluta (0 a 1 da tela da TV): vale a mais nova
    private var rdx = 0.0, rdy = 0.0, rroda = 0.0, rbotoes: [String] = [], rfim = false, rindo = false, ralvo: String?
    func rato(x: Double? = nil, y: Double? = nil, dx: Double = 0, dy: Double = 0, roda: Double = 0, botao: String? = nil, fim: Bool = false) {
        guard let id = atual?.id ?? ralvo else { return }
        if ralvo != id { rx = nil; ry = nil; rdx = 0; rdy = 0; rroda = 0; rbotoes = [] }
        ralvo = id
        if let x, let y { rx = x; ry = y; rdx = 0; rdy = 0 }
        rdx += dx; rdy += dy; rroda += roda
        if let b = botao { rbotoes.append(b) }
        if fim { rfim = true }
        setaNaTv = !fim
        guard !rindo else { return }
        rindo = true
        Task {
            while rx != nil || rdx.rounded() != 0 || rdy.rounded() != 0 || rroda.rounded() != 0 || !rbotoes.isEmpty || rfim {
                let x = rdx.rounded(), y = rdy.rounded(), r = rroda.rounded()
                rdx -= x; rdy -= y; rroda -= r
                var corpo: [String: Any] = ["dx": Int(x), "dy": Int(y), "roda": Int(r)]
                if let px = rx, let py = ry { corpo["x"] = px; corpo["y"] = py; rx = nil; ry = nil }
                if !rbotoes.isEmpty { corpo["botao"] = rbotoes.removeFirst() }
                if rfim && rbotoes.isEmpty { corpo["fim"] = true; rfim = false }
                do { try await Api.shared.mouse(id, corpo); if aviso != nil { aviso = nil } }
                catch { aviso = error.localizedDescription; rx = nil; ry = nil; rdx = 0; rdy = 0; rroda = 0; rbotoes = []; rfim = false }
            }
            rindo = false
        }
    }

    // ---------- mouse sobre a imagem da TV (2.0.54, Mac; como na página web) ----------
    // O clique na imagem vira um toque naquele ponto da tela da TV; arrastar e rolar vão junto.
    private struct Toque { var tipo: String; var x: Double; var y: Double; var roda: Double }
    private var toques: [Toque] = [], tocando = false
    func tocarTela(_ tipo: String, x: Double, y: Double, roda: Double = 0) {
        guard let id = atual?.id else { return }
        var r = roda
        if tipo == "mover", toques.last?.tipo == "mover" { toques.removeLast() } // só vale a posição mais nova
        if tipo == "rolar", let u = toques.last, u.tipo == "rolar" { r += u.roda; toques.removeLast() }
        toques.append(Toque(tipo: tipo, x: x, y: y, roda: max(-3, min(3, r))))
        guard !tocando else { return }
        tocando = true
        Task {
            while !toques.isEmpty {
                let t = toques.removeFirst()
                var corpo: [String: Any] = ["tocar": t.tipo, "x": t.x, "y": t.y]
                if t.tipo == "rolar" { corpo["roda"] = t.roda }
                do { try await Api.shared.mouse(id, corpo); if aviso != nil { aviso = nil } }
                catch { aviso = error.localizedDescription; toques = [] }
            }
            tocando = false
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
