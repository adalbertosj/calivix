// Calivix do Mac: o mesmo app do iPad, compilado pelo Mac Catalyst (no lugar da janela Electron, que continua só
// no Windows). Aqui fica só o que é do Mac: menus e atalhos, tamanho mínimo da janela e a atualização automática,
// que funciona como a do Electron: o .dmg da versão nova vem do próprio servidor (/api/apps/atualizacao), é
// conferido pelo SHA-256 e o app se troca na pasta em que está, abrindo de novo em seguida.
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
        // As setas, o Enter, o Esc e os números já vão para o aparelho quando a tela do controle está à frente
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

// ---------- janela ----------
enum JanelaMac {
    /// Janela redimensionável, sem ficar pequena demais para o controle e a grade de vídeos.
    @MainActor static func ajustar() {
        for case let cena as UIWindowScene in UIApplication.shared.connectedScenes {
            cena.sizeRestrictions?.minimumSize = CGSize(width: 520, height: 600)
            cena.titlebar?.titleVisibility = .hidden
        }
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

    static var versaoAtual: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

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
            try trocar(atual: atual, dmg: dmg, dir: dir)
        } catch { mensagem = "A atualização falhou: \(error.localizedDescription)" }
    }

    private func trocar(atual: URL, dmg: URL, dir: URL) throws {
        let q = { (u: URL) in "'" + u.path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let antigo = URL(fileURLWithPath: atual.path + ".antigo")
        let script = dir.appendingPathComponent("trocar.sh")
        // mesmo roteiro do app Electron: espera fechar, troca pelo app do .dmg (volta o antigo se falhar) e abre
        try """
        #!/bin/bash
        while kill -0 \(getpid()) 2>/dev/null; do sleep 0.3; done
        PONTO="$(mktemp -d)"
        hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$PONTO" \(q(dmg)) || { open \(q(atual)); exit 1; }
        NOVO="$(ls -d "$PONTO"/*.app | head -1)"
        if [ -d "$NOVO" ]; then
          rm -rf \(q(antigo)) && mv \(q(atual)) \(q(antigo)) && ditto "$NOVO" \(q(atual)) && rm -rf \(q(antigo)) || { rm -rf \(q(atual)); mv \(q(antigo)) \(q(atual)); }
        fi
        hdiutil detach -quiet "$PONTO"
        open \(q(atual))
        rm -rf \(q(dir))
        """.write(to: script, atomically: true, encoding: .utf8)
        // o Mac Catalyst não tem Process: o script sai do app por posix_spawn, numa sessão própria
        var pid: pid_t = 0
        var atributos: posix_spawnattr_t?
        posix_spawnattr_init(&atributos)
        posix_spawnattr_setflags(&atributos, Int16(POSIX_SPAWN_SETSID))
        defer { posix_spawnattr_destroy(&atributos) }
        var cargs: [UnsafeMutablePointer<CChar>?] = ["/bin/bash", script.path].map { strdup($0) } + [nil]
        defer { cargs.forEach { free($0) } }
        let r = posix_spawn(&pid, "/bin/bash", nil, &atributos, &cargs, environ)
        guard r == 0 else { throw ErroApi(mensagem: "não deu para iniciar a troca (\(r))", status: 0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { exit(0) }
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
                    HStack(spacing: 10) { ProgressView(); Text("Baixando a versão nova…") }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Cor.cartao2, in: Capsule()).overlay(Capsule().stroke(Cor.linha)).padding(.top, 12)
                }
            }
    }
}
#endif
