// Calivix do Mac: o mesmo app do iPad, compilado pelo Mac Catalyst (no lugar da janela Electron, que continua só
// no Windows). Aqui fica só o que é do Mac: menus e atalhos, tamanho mínimo da janela e a atualização automática,
// que funciona como a do Electron: o .dmg da versão nova vem do próprio servidor (/api/apps/atualizacao), é
// conferido pelo SHA-256 e o app se troca na pasta em que está, abrindo de novo em seguida.
import SwiftUI
import ControleRemoto

/// Menu Controle (Mac e iPad com teclado: no iPad aparece segurando ⌘ e na barra de menus do iPadOS).
struct MenuControle: Commands {
    var body: some Commands {
        // As setas, o Enter, o Tab e os números já vão para o aparelho quando a tela do controle está à frente
        // (como no teclado do iPad). Estes atalhos com ⌘ funcionam de qualquer tela que mostre um controle.
        CommandMenu("Controle") {
            Button("Volume +") { ComandoControle.enviar("VOL_UP") }.keyboardShortcut(.upArrow, modifiers: .command)
            Button("Volume −") { ComandoControle.enviar("VOL_DOWN") }.keyboardShortcut(.downArrow, modifiers: .command)
            Button("Sem som") { ComandoControle.enviar("MUTE") }.keyboardShortcut("m", modifiers: [.command, .option])
            Divider()
            Button("Canal +") { ComandoControle.enviar("CH_UP") }.keyboardShortcut(.upArrow, modifiers: [.command, .shift])
            Button("Canal −") { ComandoControle.enviar("CH_DOWN") }.keyboardShortcut(.downArrow, modifiers: [.command, .shift])
            Divider()
            Button("OK") { ComandoControle.enviar("OK") }.keyboardShortcut(.return, modifiers: .command)
            Button("Voltar") { ComandoControle.enviar("BACK") }.keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Início") { ComandoControle.enviar("HOME") }.keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Tocar / pausar") { ComandoControle.enviar("PLAY_PAUSE") }.keyboardShortcut(.space, modifiers: [.command, .option])
            Divider()
            Button("Liga / desliga") { ComandoControle.enviar("POWER") }.keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }
}

#if targetEnvironment(macCatalyst)
import SwiftUI
import CryptoKit
import ControleRemoto

// ---------- menus ----------
struct MenusMac: Commands {
    @ObservedObject var estado: Estado
    @ObservedObject var atualizacao: Atualizacao

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Procurar atualização…") { Task { await atualizacao.verificar(manual: true) } }
                .disabled(atualizacao.ocupado)
        }
        CommandGroup(replacing: .newItem) {
            Button("Trocar o servidor…") { estado.tela = .servidor(erro: nil) }
            Button("Recarregar") { Task { await estado.recarregar() } }.keyboardShortcut("r")
        }
        MenuControle()
    }
}

/// Tira do menu Arquivo os itens de documento do UIKit (Duplicar, Mover, Renomear, Exportar Como…):
/// o Calivix não abre arquivos, e o SwiftUI não alcança esse grupo.
final class DelegadoMac: UIResponder, UIApplicationDelegate {
    override func buildMenu(with b: UIMenuBuilder) {
        super.buildMenu(with: b)
        guard b.system == .main else { return }
        b.remove(menu: .document)
    }
}

// ---------- telas de vídeo ----------
extension View {
    /// Mac: só o movimento do mouse mostra os controles (eles somem sozinhos); o clique fica para os botões,
    /// e o clique duplo no vídeo põe a janela em tela cheia, como no QuickTime. No iPad, o toque mostra e esconde.
    func aoTocarNoVideo(visiveis: Bool, ocultar: @escaping () -> Void, acordar: @escaping () -> Void) -> some View {
        onTapGesture(count: 2) { JanelaMac.alternarTelaCheia(); acordar() }
            .onContinuousHover { if case .active = $0 { acordar() } }
    }
}

/// Botão de tela cheia da janela (só no Mac; no iPad o vídeo já ocupa a tela).
struct BotaoTelaCheia: View {
    var aoApertar: () -> Void = {}
    @State private var cheia = JanelaMac.emTelaCheia
    var body: some View {
        Button {
            JanelaMac.alternarTelaCheia(); aoApertar()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { cheia = JanelaMac.emTelaCheia }
        } label: {
            BotaoImagem(icone: cheia ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        }
        .help(cheia ? "Sair da tela cheia" : "Tela cheia")
        .onAppear { cheia = JanelaMac.emTelaCheia }
    }
}

/// Janela flutuante do Mac: a miniatura do sistema (PiP) não aceita a imagem ao vivo do No Ar e do Na Mão no
/// macOS (o AVPictureInPictureController diz que não é possível; com o player da biblioteca funciona). Então a
/// própria janela do Calivix encolhe para 480×270 no canto da tela e fica por cima das outras; volta ao tamanho de
/// antes pelo botão, pelo Esc ou ao fechar o vídeo.
@MainActor
final class Flutuante: ObservableObject {
    static let shared = Flutuante()
    @Published private(set) var ativo = false
    private var antes: CGRect?

    private var cena: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    func alternar() { ativo ? sair() : entrar() }

    func entrar() {
        guard !ativo, let cena else { return }
        if JanelaMac.emTelaCheia {   // da tela cheia: sai dela primeiro (a animação leva ~1 s)
            JanelaMac.alternarTelaCheia()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if !JanelaMac.emTelaCheia { self.entrar() } }
            return
        }
        antes = cena.effectiveGeometry.systemFrame
        cena.sizeRestrictions?.minimumSize = CGSize(width: 240, height: 135)
        let t = cena.screen.bounds
        cena.requestGeometryUpdate(.Mac(systemFrame: CGRect(x: t.maxX - 480 - 24, y: t.minY + 48, width: 480, height: 270)))
        JanelaMac.nivel(3)   // NSFloatingWindowLevel: por cima das outras janelas
        ativo = true
    }

    func sair() {
        guard ativo, let cena else { ativo = false; return }
        JanelaMac.nivel(0)
        cena.sizeRestrictions?.minimumSize = CGSize(width: 520, height: 600)
        if let a = antes { cena.requestGeometryUpdate(.Mac(systemFrame: a)) }
        antes = nil
        ativo = false
    }
}

extension View {
    /// Mac: na janela flutuante só fica a imagem e um botão para voltar ao tamanho normal; ao sair da tela, volta.
    func janelaFlutuante(_ f: Flutuante) -> some View {
        overlay(alignment: .topTrailing) {
            if f.ativo {
                Button { f.sair() } label: { BotaoImagem(icone: "pip.exit") }
                    .help("Voltar ao tamanho normal").padding(8)
            }
        }
        .onDisappear { f.sair() }
    }
}

/// Botão da miniatura das telas ao vivo: no Mac abre a janela flutuante; no iPad, a miniatura do sistema.
struct BotaoMiniatura: View {
    let temPip: Bool
    let alternarPip: () -> Void
    var body: some View {
        Button { Flutuante.shared.alternar() } label: { BotaoImagem(icone: "pip.enter") }
            .help("Janela flutuante")
    }
}

/// No Mac, o botão de preencher mostra a proporção (as setas ficam para a tela cheia).
enum IconePreencher {
    static func nome(_ preencher: Bool) -> String { preencher ? "aspectratio.fill" : "aspectratio" }
}

// ---------- janela ----------
enum JanelaMac {
    /// Janela redimensionável, sem ficar pequena demais para o controle e a grade de vídeos.
    @MainActor static func ajustar() {
        for case let cena as UIWindowScene in UIApplication.shared.connectedScenes {
            cena.sizeRestrictions?.minimumSize = CGSize(width: 520, height: 600)
            cena.titlebar?.titleVisibility = .hidden
        }
        guard observadores.isEmpty else { return }
        for n in ["NSWindowWillEnterFullScreenNotification", "NSWindowDidEnterFullScreenNotification", "NSWindowDidExitFullScreenNotification"] {
            observadores.append(NotificationCenter.default.addObserver(forName: .init(n), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { arrumarBarra() }
            })
        }
    }
    @MainActor private static var observadores: [NSObjectProtocol] = []

    /// Com um vídeo aberto em tela cheia, a barra do topo some: ela ficaria por cima da imagem.
    @MainActor static var video = false { didSet { if video != oldValue { arrumarBarra() } } }

    /// Em tela cheia, o macOS leva a barra do topo para uma janela própria e pinta nela um fundo cinza, que não existe
    /// no modo janela. Aqui esse fundo fica transparente (aparece o do Calivix) e, com um vídeo aberto, a barra inteira.
    /// Só transparência: esconder as camadas não adianta (o macOS as mostra de novo) e tirar a barra derruba o app.
    @MainActor private static func arrumarBarra() {
        let cheia = emTelaCheia
        guard cheia else { return }
        for w in janelas where NSStringFromClass(type(of: w)).contains("ToolbarFullScreen") {
            w.setValue(video ? 0.0 : 1.0, forKey: "alphaValue")
            w.setValue(video, forKey: "ignoresMouseEvents")
            if let v = w.value(forKey: "contentView") as? NSObject { tirarFundo(v) }
        }
    }
    private static func tirarFundo(_ v: NSObject) {
        if NSStringFromClass(type(of: v)).contains("TitlebarBackground") { v.setValue(0.0, forKey: "alphaValue"); return }
        for s in (v.value(forKey: "subviews") as? [NSObject]) ?? [] { tirarFundo(s) }
    }

    /// Quanto do alto da tela a janela não alcança em tela cheia (a faixa da câmera do MacBook), nas medidas do app;
    /// nil fora da tela cheia.
    static func faixaDaCamera(largura: CGFloat) -> CGFloat? {
        guard emTelaCheia, let j = janela, let q = (j.value(forKey: "frame") as? NSValue)?.cgRectValue,
              let t = ((j.value(forKey: "screen") as? NSObject)?.value(forKey: "frame") as? NSValue)?.cgRectValue, q.width > 0
        else { return nil }
        let f = t.maxY - q.maxY
        return f > 0 && f < 80 ? f * largura / q.width : 0
    }

    private static var janelas: [NSObject] {
        ((NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject)?
            .value(forKey: "windows") as? [NSObject] ?? []
    }

    /// A janela do AppKit por trás da cena (o Catalyst não expõe o NSWindow; chega-se a ele pelo NSApplication).
    private static var janela: NSObject? {
        // a do app, e não a da barra em tela cheia nem a de um menu
        if let j = janelas.first(where: { NSStringFromClass(type(of: $0)).contains("UINSWindow") }) { return j }
        guard let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject
        else { return nil }
        if let k = app.value(forKey: "keyWindow") as? NSObject { return k }
        return (app.value(forKey: "windows") as? [NSObject])?.first
    }

    static var emTelaCheia: Bool {
        guard let m = janela?.value(forKey: "styleMask") as? UInt else { return false }
        return m & (1 << 14) != 0   // NSWindowStyleMaskFullScreen
    }

    static func nivel(_ n: Int) { janela?.setValue(n, forKey: "level") }

    static func alternarTelaCheia() {
        let s = NSSelectorFromString("toggleFullScreen:")
        if let j = janela, j.responds(to: s) { j.perform(s, with: nil) }
    }
}

// ---------- atualização ----------
@MainActor
final class Atualizacao: ObservableObject {
    struct Instalador: Decodable { let versao: String?; let arquivo: String?; let tamanho: Int?; let sha256: String? }

    @Published var nova: Instalador?
    @Published var ocupado = false
    @Published var mensagem: String?
    private var ultimaVez: Date?

    nonisolated static var versaoAtual: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    static func maisNova(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// Ao abrir e a cada 6 h (sem incomodar: só avisa quando há versão nova); pelo menu, sempre responde.
    func verificar(manual: Bool = false) async {
        let api = Api.shared
        guard !api.servidor.isEmpty, !api.token.isEmpty else {
            if manual { mensagem = "Entre no servidor do Calivix primeiro." }
            return
        }
        if !manual, let u = ultimaVez, Date().timeIntervalSince(u) < 6 * 3600 { return }
        ultimaVez = Date()
        do {
            let i: Instalador = try await api.chamar("GET", "/api/apps/atualizacao?plataforma=mac")
            if let v = i.versao, i.arquivo != nil, i.sha256 != nil, Self.maisNova(v, Self.versaoAtual) { nova = i }
            else if manual { mensagem = "Você já está com a versão mais nova (\(Self.versaoAtual))." }
        } catch { if manual { mensagem = error.localizedDescription } }
    }

    /// Baixa o .dmg, confere, e deixa um script trocando o app assim que este fechar.
    func instalar() async {
        guard let i = nova, let arquivo = i.arquivo, let soma = i.sha256, !ocupado else { return }
        nova = nil
        guard arquivo.range(of: #"^Calivix-(Play-)?\d+\.\d+\.\d+\.dmg$"#, options: .regularExpression) != nil else {
            mensagem = "Arquivo de atualização inválido"; return
        }
        let atual = Bundle.main.bundleURL
        guard atual.pathExtension == "app" else { mensagem = "Não achei o app instalado"; return }
        guard FileManager.default.isWritableFile(atPath: atual.deletingLastPathComponent().path) else {
            mensagem = "Sem permissão para trocar o app em \(atual.deletingLastPathComponent().path). Baixe o \(arquivo) na aba Apps."; return
        }
        ocupado = true; defer { ocupado = false }
        do {
            guard let r = Api.shared.pedido("/api/apps/baixar/" + arquivo) else { throw ErroApi(mensagem: "Endereço inválido", status: 0) }
            let (tmp, resp) = try await URLSession.shared.download(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw ErroApi(mensagem: "O servidor não mandou a atualização", status: 0) }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("calivix-atualizacao", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dmg = dir.appendingPathComponent(arquivo)
            try FileManager.default.moveItem(at: tmp, to: dmg)
            let dados = try Data(contentsOf: dmg, options: .mappedIfSafe)
            let h = SHA256.hash(data: dados).map { String(format: "%02x", $0) }.joined()
            guard h == soma else { throw ErroApi(mensagem: "O arquivo baixado veio diferente do esperado", status: 0) }
            // montar o .dmg e copiar o app leva alguns segundos: fora da linha principal (a janela não trava)
            try await Task.detached { try Self.trocar(atual: atual, dmg: dmg, dir: dir) }.value
        } catch { mensagem = "A atualização falhou: \(error.localizedDescription)" }
    }

    /// Prepara o app novo ao lado do atual (antes de fechar) e deixa com o launchd um script curto que, quando
    /// este app fecha, só renomeia (instantâneo) e abre o novo.
    ///
    /// Por que assim: um processo filho do app morre junto quando o app fecha, e mesmo uma tarefa do launchd
    /// criada pelo app recebe o sinal de encerrar e, uns 20 s depois, é morta à força. Montar o .dmg e copiar o
    /// app levava esse tempo; agora isso acontece com o app ainda aberto, e o que sobra leva 1 a 2 s.
    nonisolated private static func trocar(atual: URL, dmg: URL, dir: URL) throws {
        let fm = FileManager.default
        let pasta = atual.deletingLastPathComponent()
        let novo = pasta.appendingPathComponent(".Calivix-atualizacao.app")
        let antigo = pasta.appendingPathComponent(".Calivix-antigo.app")
        let ponto = dir.appendingPathComponent("disco", isDirectory: true)
        try? fm.removeItem(at: novo)
        try fm.createDirectory(at: ponto, withIntermediateDirectories: true)
        guard Self.rodar(["/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", ponto.path, dmg.path]) == 0 else {
            throw ErroApi(mensagem: "não deu para abrir o \(dmg.lastPathComponent)", status: 0)
        }
        defer { _ = Self.rodar(["/usr/bin/hdiutil", "detach", "-quiet", ponto.path]) }
        guard let app = (try fm.contentsOfDirectory(at: ponto, includingPropertiesForKeys: nil)).first(where: { $0.pathExtension == "app" }),
              Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw ErroApi(mensagem: "o \(dmg.lastPathComponent) não tem o Calivix", status: 0)
        }
        guard Self.rodar(["/usr/bin/ditto", app.path, novo.path]) == 0 else {
            try? fm.removeItem(at: novo)
            throw ErroApi(mensagem: "não deu para copiar o app novo para \(pasta.path)", status: 0)
        }

        let q = { (u: URL) in "'" + u.path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let registro = dir.deletingLastPathComponent().appendingPathComponent("calivix-atualizacao.log")
        let script = dir.appendingPathComponent("trocar.sh")
        try """
        #!/bin/bash
        exec >>\(q(registro)) 2>&1
        # o macOS manda encerrar a tarefa quando o app fecha: anota e segue (o que falta leva 1 a 2 s)
        for s in HUP INT TERM; do trap "echo sinal $s ignorado" $s; done
        # a tarefa do launchd ("submit") volta a rodar se o script sair: ao sair, por qualquer caminho, ela é tirada
        trap 'launchctl remove \(Self.tarefa)' EXIT
        echo "$(date): trocando \(Atualizacao.versaoAtual) pelo app de \(dmg.lastPathComponent)"
        while kill -0 \(getpid()) 2>/dev/null; do sleep 0.2; done
        if [ -d \(q(novo)) ]; then
          rm -rf \(q(antigo)) && mv \(q(atual)) \(q(antigo)) && mv \(q(novo)) \(q(atual)) && echo "$(date): app trocado" \\
            || { echo "a troca falhou: volta o antigo"; [ -d \(q(atual)) ] || mv \(q(antigo)) \(q(atual)); }
        fi
        open -n \(q(atual)) || { sleep 1; open -n \(q(atual)); }
        echo "$(date): aberto"
        rm -rf \(q(antigo)) \(q(novo)) \(q(dir))
        """.write(to: script, atomically: true, encoding: .utf8)
        // O Mac Catalyst não tem Process: o launchctl sai por posix_spawn.
        _ = Self.rodar(["/bin/launchctl", "remove", Self.tarefa])
        guard Self.rodar(["/bin/launchctl", "submit", "-l", Self.tarefa, "--", "/bin/bash", script.path]) == 0 else {
            try? fm.removeItem(at: novo)
            throw ErroApi(mensagem: "não deu para iniciar a troca", status: 0)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
    }
}

extension Atualizacao {
    nonisolated static let tarefa = "app.calivix.play.atualizacao"
    /// Roda um programa e espera ele terminar (devolve o código de saída, ou -1).
    nonisolated static func rodar(_ args: [String]) -> Int32 {
        var pid: pid_t = 0
        var cargs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
        defer { cargs.forEach { free($0) } }
        guard posix_spawn(&pid, args[0], nil, nil, &cargs, environ) == 0 else { return -1 }
        var st: Int32 = 0
        guard waitpid(pid, &st, 0) == pid else { return -1 }
        return (st & 0x7f) == 0 ? (st >> 8) & 0xff : -1
    }
}

/// O aviso de versão nova e as respostas do menu "Procurar atualização…".
struct AvisoAtualizacao: ViewModifier {
    @ObservedObject var a: Atualizacao
    func body(content: Content) -> some View {
        content
            .alert("Calivix \(a.nova?.versao ?? "") disponível", isPresented: Binding(get: { a.nova != nil }, set: { _ in })) {
                Button("Atualizar agora") { Task { await a.instalar() } }
                Button("Depois", role: .cancel) { a.nova = nil }
            } message: {
                Text("Você está com a \(Atualizacao.versaoAtual). O app baixa a versão nova do seu servidor, fecha e abre de novo já atualizado.")
            }
            .alert(a.mensagem ?? "", isPresented: Binding(get: { a.mensagem != nil }, set: { if !$0 { a.mensagem = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .overlay(alignment: .top) {
                if a.ocupado {
                    HStack(spacing: 10) { ProgressView(); Text("Baixando e instalando a versão nova…") }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Cor.cartao2, in: Capsule()).overlay(Capsule().stroke(Cor.linha)).padding(.top, 12)
                }
            }
    }
}
#else
import SwiftUI
extension View {
    func aoTocarNoVideo(visiveis: Bool, ocultar: @escaping () -> Void, acordar: @escaping () -> Void) -> some View {
        onTapGesture { visiveis ? ocultar() : acordar() }
    }
}
struct BotaoTelaCheia: View {
    var aoApertar: () -> Void = {}
    var body: some View { EmptyView() }
}
@MainActor final class Flutuante: ObservableObject {
    static let shared = Flutuante()
    let ativo = false
}
extension View {
    func janelaFlutuante(_ f: Flutuante) -> some View { self }
}
struct BotaoMiniatura: View {
    let temPip: Bool
    let alternarPip: () -> Void
    var body: some View {
        if temPip { Button { alternarPip() } label: { BotaoImagem(icone: "pip.enter") } }
    }
}
enum IconePreencher {
    static func nome(_ preencher: Bool) -> String { preencher ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right" }
}
#endif
