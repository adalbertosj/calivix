// Telas do Calivix Remote: entrar no servidor do Calivix, o controle e a escolha do aparelho.
import SwiftUI

// ---------- entrar ----------
struct EntrarView: View {
    @EnvironmentObject var m: Modelo
    @State private var servidor = Api.shared.servidor.isEmpty ? "" : Api.shared.servidor
    @State private var senha = ""
    @State private var erro: String?
    @State private var indo = false
    var body: some View {
        ZStack {
            Cor.fundo.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Image("Marca").resizable().scaledToFit().frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 16))
                Text("Calivix Remote").font(.largeTitle.bold())
                Text("O controle remoto das suas TVs, pelo Calivix do seu servidor. Funciona em casa e de fora, com o Tailscale.")
                    .foregroundStyle(Cor.fraco)
                campo("Servidor do Calivix", texto: $servidor, dica: "100.67.135.90:8798")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Senha do Calivix").font(.footnote).foregroundStyle(Cor.fraco)
                    SecureField("", text: $senha).textContentType(.password).padding(12)
                        .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 10)).onSubmit(entrar)
                }
                if let erro { Text(erro).font(.footnote).foregroundStyle(Cor.vermelho) }
                Button(action: entrar) {
                    Text(indo ? "Entrando…" : "Entrar").bold().frame(maxWidth: .infinity).padding(.vertical, 12)
                }.buttonStyle(.borderedProminent).disabled(indo || servidor.isEmpty || senha.isEmpty)
            }.padding(24).frame(maxWidth: 440)
        }
    }
    private func campo(_ r: String, texto: Binding<String>, dica: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r).font(.footnote).foregroundStyle(Cor.fraco)
            TextField(dica, text: texto).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(12).background(Cor.cartao, in: RoundedRectangle(cornerRadius: 10))
        }
    }
    private func entrar() {
        indo = true; erro = nil
        Task {
            do { try await Api.shared.entrar(servidor: servidor, senha: senha); m.entrou = true; m.iniciar() }
            catch { erro = error.localizedDescription }
            indo = false
        }
    }
}

// ---------- controle ----------
/// O controle embutido ao lado (ou embaixo) da transmissão no Calivix do iPhone: ganha os botões de tela cheia e de
/// fechar. Nil fora dali (Calivix Remote, iPad e Mac): nada muda.
public struct PainelControle {
    let expandido: Bool
    let expandir: () -> Void
    let fechar: () -> Void
    public init(expandido: Bool, expandir: @escaping () -> Void, fechar: @escaping () -> Void) {
        self.expandido = expandido; self.expandir = expandir; self.fechar = fechar
    }
}
private struct ChavePainel: EnvironmentKey { static let defaultValue: PainelControle? = nil }
extension EnvironmentValues { var painelControle: PainelControle? { get { self[ChavePainel.self] } set { self[ChavePainel.self] = newValue } } }

struct ControleView: View {
    @Environment(\.painelControle) private var painel
    @EnvironmentObject var m: Modelo
    @State private var escolher = false
    @State private var digitando = false
    @State private var texto = ""
    @FocusState private var focoTexto: Bool
    @FocusState private var focoTeclado: Bool
    @ObservedObject private var tecladoFisico = TecladoFisico.shared
    @State private var verAtalhos = false
    @State private var verExtras = false
    private let repete: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "REWIND", "FORWARD"]
    /// A tecla do teclado físico que aciona o botão (para a etiqueta), ou nil sem teclado ou com o Teclado desativado.
    private func kbd(_ t: String, ir: Bool = false) -> String? {
        guard m.tecladoAtivo, tecladoFisico.ligado else { return nil }
        return (ir ? EtiquetasTeclado.ir : EtiquetasTeclado.tv)[t]
    }

    var body: some View {
        ZStack {
            Cor.fundo.ignoresSafeArea()
            if let s = m.situacao, !s.ligado {
                aviso("O servidor ainda não está pronto para o controle remoto.", "Atualize o Calivix no servidor para a versão 2.0.0 ou mais nova.")
            } else if let s = m.superAtual {
                SuperView(sup: s)
            } else if let a = m.atual, a.pronto, a.infravermelho {
                receptor(a)
                    // teclado do iPad: setas, Enter, números e letras viram as teclas do controle infravermelho
                    .teclasFisicas(ativo: m.tecladoAtivo, foco: $focoTeclado) { k in teclaFisicaIr(k) }
            } else if let a = m.atual, a.pronto {
                controle(a).padding(.horizontal, 16).padding(.bottom, 10)
                    // teclado do iPad (ou Bluetooth): com Ativado, as teclas vão para a TV
                    .teclasFisicas(ativo: m.tecladoAtivo && !digitando, foco: $focoTeclado) { k in teclaFisica(k) }
            } else if m.situacao != nil {
                aviso("Nenhum aparelho pronto.", "Escolha um aparelho e pareie: a TV mostra um código para você digitar aqui.") { escolher = true }
            } else if let e = m.erro {
                aviso("Sem conexão", e) { Task { await m.atualizar() } }
            } else { ProgressView() }
        }
        .safeAreaInset(edge: .top) { topo }
        .overlay(alignment: .bottom) {
            if let t = m.aviso {
                Text(t).font(.footnote).padding(12).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12))
                    .padding().onTapGesture { m.aviso = nil }
            }
        }
        .sheet(isPresented: $escolher) { AparelhosView().environmentObject(m).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $verExtras) {
            if let a = m.atual {
                ScrollView { extras(a).padding(16) }.background(Cor.fundo).environmentObject(m).presentationDetents([.medium, .large])
                    .overlay(alignment: .bottom) { if let t = m.aviso { Text(t).font(.footnote).padding(12).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12)).padding().onTapGesture { m.aviso = nil } } }
            }
        }
        .onAppear { m.iniciar() }
    }

    /// No painel embutido estreito, as teclas do aparelho vão para uma segunda linha (não cabem ao lado do nome)
    private var duasLinhas: Bool { painel.map { !($0.expandido && alturaClasse == .compact) } ?? false }
    private var topo: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                escolhaAparelho
                Spacer(minLength: 0)
                if !duasLinhas { acoes }
                if let p = painel {
                    Button(action: p.expandir) {
                        Redondo(icone: p.expandido ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", cor: Cor.cartao2, tam: 44)
                    }.buttonStyle(.plain).accessibilityLabel(p.expandido ? "Mostrar a transmissão" : "Controle em tela cheia")
                    Button(action: p.fechar) { Redondo(icone: "xmark", cor: Cor.cartao2, tam: 44) }
                        .buttonStyle(.plain).accessibilityLabel("Fechar o controle")
                }
            }
            if duasLinhas, m.superAtual == nil, m.atual?.pronto == true {
                // à esquerda: o Ligar/desligar não pode ficar embaixo do Fechar (fácil de errar)
                HStack(spacing: 12) { acoes; Spacer(minLength: 0) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, painel == nil ? 8 : 6).background(Cor.fundo)
    }
    private var escolhaAparelho: some View {
            Button { escolher = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(m.superAtual?.nome ?? m.atual?.nome ?? "Escolher aparelho").font(.title3.bold()).lineLimit(1)
                        Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Cor.fraco)
                    }
                    Text(situacao).font(.footnote).foregroundStyle(Cor.fraco).lineLimit(1)
                }
            }.buttonStyle(.plain)
    }
    @ViewBuilder private var acoes: some View {
            if m.superAtual != nil {
                EmptyView()
            } else if let a = m.atual, a.pronto, a.infravermelho {
                if !m.editandoBotoes {
                    Button { m.ensinando.toggle() } label: {
                        Text(m.ensinando ? "Concluir" : "Ensinar").font(.footnote.bold())
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(m.ensinando ? Cor.acento.opacity(0.2) : Cor.cartao, in: Capsule())
                            .overlay(Capsule().stroke(m.ensinando ? Cor.acento : Cor.linha))
                    }.buttonStyle(.plain).foregroundStyle(m.ensinando ? Cor.acento : Cor.fraco)
                }
                if !m.ensinando {
                    // 2.0.47: editar os botões (nome, ícone, esquecer a tecla ensinada)
                    Button { m.editandoBotoes.toggle() } label: {
                        Text(m.editandoBotoes ? "Concluir" : "Editar").font(.footnote.bold())
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(m.editandoBotoes ? Cor.acento.opacity(0.2) : Cor.cartao, in: Capsule())
                            .overlay(Capsule().stroke(m.editandoBotoes ? Cor.acento : Cor.linha))
                    }.buttonStyle(.plain).foregroundStyle(m.editandoBotoes ? Cor.acento : Cor.fraco)
                }
                BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { Redondo(icone: "power", cor: Cor.vermelho, tam: 44).opacity(aprendida("POWER") ? 1 : 0.5) }
            } else if let a = m.atual, a.pronto {
                Menu {
                    Picker("Disposição do controle", selection: Binding(get: { m.disposicao ?? "" }, set: { m.disposicao = $0.isEmpty ? nil : $0 })) {
                        Text("Automática (\(Modelo.disposicoes.first { $0.id == m.disposicaoAutomatica }?.nome ?? ""))").tag("")
                        ForEach(Modelo.disposicoes, id: \.id) { d in Text(d.nome).tag(d.id) }
                    }
                } label: {
                    Image(systemName: "square.grid.2x2").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 44)
                }.foregroundStyle(Cor.fraco).accessibilityLabel("Disposição do controle")
                Button { verExtras = true } label: {
                    Image(systemName: m.anexo(de: a)?.itens.isEmpty == false ? "square.grid.3x3.square.fill" : "plus.square.on.square").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 44)
                }.foregroundStyle(Cor.fraco).accessibilityLabel("Meus botões")
                Button { m.tecladoAtivo.toggle(); focoTeclado = m.tecladoAtivo } label: {
                    Group {
                        if painelBaixo && duasLinhas { Image(systemName: "keyboard") } // estreito: só o ícone, aceso ou apagado
                        else { Label(m.tecladoAtivo ? "Ativado" : "Desativado", systemImage: "keyboard").lineLimit(1) }
                    }
                        .font(.footnote.bold()).accessibilityLabel(m.tecladoAtivo ? "Teclado ativado" : "Teclado desativado")
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(m.tecladoAtivo ? Cor.acento.opacity(0.2) : Cor.cartao, in: Capsule())
                        .overlay(Capsule().stroke(m.tecladoAtivo ? Cor.acento : Cor.linha))
                }.buttonStyle(.plain).foregroundStyle(m.tecladoAtivo ? Cor.acento : Cor.fraco)
                if a.texto == true {
                    Button { digitando.toggle(); focoTexto = digitando; if !digitando { texto = "" } } label: {
                        Redondo(icone: "keyboard", cor: digitando ? Cor.acento.opacity(0.3) : Cor.cartao2, tam: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Teclado")
                }
                BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { Redondo(icone: "power", cor: Cor.vermelho, tam: 44) }
            }
    }
    private var situacao: String {
        if let s = m.superAtual {
            let nomes = Array(Set(s.itens.compactMap { m.aparelho($0.aparelho)?.nome })).sorted()
            return "Super controle" + (nomes.isEmpty ? "" : " · " + nomes.joined(separator: ", "))
        }
        var p: [String] = []
        if let pl = m.placaDoAtual { p.append(pl.assistindo > 0 ? "No ar: \(pl.nome)" : "Placa \(pl.nome)") }
        if let e = m.atual?.estado {
            if e.ligada == false { p.append("Em espera") }
            if let v = e.volume { p.append(e.mudo == true ? "Mudo" : "Volume \(v)") }
        }
        if m.atual?.metodo == "adb" { p.append("pelo ADB") }
        if let a = m.atual, a.infravermelho {
            let n = a.aprendidas?.count ?? 0
            p.append(n == 0 ? "Nenhuma tecla ensinada" : n == 1 ? "1 tecla ensinada" : "\(n) teclas ensinadas")
        }
        return p.isEmpty ? "Pronto" : p.joined(separator: " · ")
    }

    // Superfície de toque (deslizar = setas ou a seta do mouse) com volume ao lado: tudo na tela, sem rolar.
    // Deitado (altura compacta): Voltar/Início/Menu/Play viram uma coluna ao lado do volume.
    @Environment(\.verticalSizeClass) private var alturaClasse
    @ViewBuilder private func controle(_ a: Aparelho) -> some View {
        switch m.disposicaoAtual {
        case "classico": classico(a)
        case "jogo": jogo(a)
        default: toque(a)
        }
    }

    // Botões: direcional redondo e uma grade de botões (deitado: o direcional à esquerda, a grade à direita)
    // (no painel embutido em pé também lado a lado: sobra pouca altura e o direcional ficaria pequeno)
    @ViewBuilder private func classico(_ a: Aparelho) -> some View {
        let deitado = alturaClasse == .compact || painel?.expandido == false
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            if deitado {
                HStack(spacing: 16) { dpad(max: 260); grade(baixo: true) }
            } else {
                dpad(max: 250)
                grade(baixo: false)
            }
            listaApps(a, deitado: deitado)
        }
    }
    private func grade(baixo: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { tecla("BACK", "arrow.uturn.backward", alto: baixo); tecla("HOME", "house", alto: baixo); tecla("MENU", "line.3.horizontal", alto: baixo) }
            HStack(spacing: 8) { tecla("VOL_DOWN", "speaker.minus", alto: baixo); tecla("MUTE", "speaker.slash", alto: baixo); tecla("VOL_UP", "speaker.plus", alto: baixo) }
            HStack(spacing: 8) { tecla("CH_DOWN", "", texto: "CH−", alto: baixo); tecla("PLAY_PAUSE", "playpause", alto: baixo); tecla("CH_UP", "", texto: "CH+", alto: baixo) }
            HStack(spacing: 8) { tecla("REWIND", "backward", alto: baixo); tecla("INPUT", "tv", alto: baixo); tecla("FORWARD", "forward", alto: baixo) }
            HStack(spacing: 8) { tecla("SETTINGS", "gearshape", texto: "Configurações", alto: baixo) }
        }
    }
    // Videogame: Voltar/Início/Menu | direcional | volume, e as outras teclas embaixo (deitado: dois lados)
    @ViewBuilder private func jogo(_ a: Aparelho) -> some View {
        let deitado = alturaClasse == .compact
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            if deitado {
                HStack(spacing: 16) {
                    VStack(spacing: 8) {
                        dpad(max: 230)
                        HStack(spacing: 8) { tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("MENU", "line.3.horizontal") }
                    }
                    VStack(spacing: 8) {
                        HStack(spacing: 8) { tecla("VOL_UP", "speaker.plus", alto: true); tecla("CH_UP", "", texto: "CH+", alto: true); tecla("PLAY_PAUSE", "playpause", alto: true) }
                        HStack(spacing: 8) { tecla("MUTE", "speaker.slash", alto: true); tecla("REWIND", "backward", alto: true); tecla("FORWARD", "forward", alto: true) }
                        HStack(spacing: 8) { tecla("VOL_DOWN", "speaker.minus", alto: true); tecla("CH_DOWN", "", texto: "CH−", alto: true); tecla("INPUT", "tv", alto: true) }
                        HStack(spacing: 8) { tecla("SETTINGS", "gearshape", texto: "Configurações", alto: true) }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    VStack(spacing: 8) { tecla("BACK", "arrow.uturn.backward", alto: true); tecla("HOME", "house", alto: true); tecla("MENU", "line.3.horizontal", alto: true) }.frame(width: 56)
                    dpad(max: 260)
                    VStack(spacing: 8) { tecla("VOL_UP", "speaker.plus", alto: true); tecla("MUTE", "speaker.slash", alto: true); tecla("VOL_DOWN", "speaker.minus", alto: true) }.frame(width: 56)
                }.frame(maxHeight: 280)
                HStack(spacing: 8) { tecla("CH_DOWN", "", texto: "CH−"); tecla("CH_UP", "", texto: "CH+"); tecla("REWIND", "backward"); tecla("PLAY_PAUSE", "playpause"); tecla("FORWARD", "forward") }
                HStack(spacing: 8) { tecla("INPUT", "tv"); tecla("SETTINGS", "gearshape") }
            }
            listaApps(a, deitado: deitado)
        }
    }
    // Direcional redondo: as quatro setas (repetem segurando) e o OK no meio
    private func dpad(max: CGFloat) -> some View {
        GeometryReader { g in
            let t = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Cor.cartao).overlay(Circle().stroke(Cor.linha))
                VStack(spacing: 0) {
                    seta("UP", "chevron.up", t)
                    HStack(spacing: 0) {
                        seta("LEFT", "chevron.left", t)
                        BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                            Text("OK").font(.system(size: t * 0.09, weight: .bold)).frame(width: t * 0.34, height: t * 0.34)
                                .background(Cor.cartao2, in: Circle()).overlay(Circle().stroke(Cor.linha))
                                .etiquetaTecla(kbd("OK"))
                        }
                        seta("RIGHT", "chevron.right", t)
                    }
                    seta("DOWN", "chevron.down", t)
                }
            }
            .frame(width: t, height: t).position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit).frame(maxWidth: max, maxHeight: max)
    }
    private func seta(_ t: String, _ i: String, _ tam: CGFloat) -> some View {
        BotaoTecla(repete: true, acao: { m.tecla(t) }) {
            Image(systemName: i).font(.system(size: tam * 0.1, weight: .bold)).frame(width: tam * 0.33, height: tam * 0.33)
                .etiquetaTecla(kbd(t))
        }
    }
    @ViewBuilder private func listaApps(_ a: Aparelho, deitado: Bool) -> some View {
        if let apps = a.apps, !apps.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(apps, id: \.pacote) { app in
                        Button { m.abrir(app.pacote) } label: {
                            Text(app.nome).font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, deitado ? 8 : 11)
                                .background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Cor.linha))
                        }.buttonStyle(.plain)
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }

    // Toque: a superfície de deslizar com o volume ao lado
    @ViewBuilder private func toque(_ a: Aparelho) -> some View {
        let deitado = alturaClasse == .compact
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            HStack(spacing: 8) {
                superficie(a)
                VStack(spacing: 8) {
                    tecla("VOL_UP", "speaker.plus", alto: true); tecla("MUTE", "speaker.slash", alto: true); tecla("VOL_DOWN", "speaker.minus", alto: true)
                }.frame(width: 56)
                if deitado {
                    VStack(spacing: 8) { tecla("BACK", "arrow.uturn.backward", alto: true); tecla("HOME", "house", alto: true); tecla("MENU", "line.3.horizontal", alto: true); tecla("PLAY_PAUSE", "playpause", alto: true) }.frame(width: 56)
                }
            }
            if !deitado {
                HStack(spacing: 8) { tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("MENU", "line.3.horizontal"); tecla("PLAY_PAUSE", "playpause") }
            }
            HStack(spacing: 8) {
                tecla("REWIND", "backward"); tecla("FORWARD", "forward")
                tecla("CH_DOWN", "", texto: "CH−"); tecla("CH_UP", "", texto: "CH+")
                tecla("INPUT", "tv"); tecla("SETTINGS", "gearshape")
            }
            listaApps(a, deitado: deitado)
        }
    }

    private func superficie(_ a: Aparelho) -> some View {
        let mouse = a.mouse == true && m.modoMouse
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 24).fill(Cor.cartao)
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(mouse ? Color.cyan.opacity(0.45) : Cor.linha))
            SuperficieToque(mouse: mouse, aoSeta: { m.tecla($0) }, aoMouse: { dx, dy in m.rato(dx: dx, dy: dy) },
                            aoBotao: { m.vibrar(); m.rato(botao: $0) }, aoRolar: { passo in if mouse { m.rato(roda: passo) } else { m.tecla(passo > 0 ? "UP" : "DOWN") } })
                .clipShape(RoundedRectangle(cornerRadius: 24))
            VStack(spacing: 6) {
                if a.mouse == true {
                    HStack(spacing: 0) {
                        modo("Setas", "hand.point.up", ativo: !mouse) { m.modoMouse = false }
                        modo("Mouse", "cursorarrow", ativo: mouse) { m.modoMouse = true }
                    }.padding(2).background(Cor.fundo, in: Capsule()).overlay(Capsule().stroke(Cor.linha))
                }
                Spacer()
                Text(mouse ? "Deslize: move a seta\nToque: clique · dois dedos: rolar\nSegure e arraste: arrastar" : "Deslize: move a seleção\nToque: OK · dois dedos: rolar")
                    .font(.caption).foregroundStyle(Cor.fraco).multilineTextAlignment(.center).allowsHitTesting(false)
                Spacer()
            }.padding(.top, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: .infinity)
    }
    private func modo(_ t: String, _ i: String, ativo: Bool, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Label(t, systemImage: i).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                .background(ativo ? Cor.cartao2 : Color.clear, in: Capsule())
                .foregroundStyle(ativo ? Color.white : Cor.fraco)
        }.buttonStyle(.plain)
    }

    // Teclado da tela: cada letra vai na hora para o campo selecionado na TV; apagar vira Backspace na TV
    @ViewBuilder private var caixaTexto: some View {
        VStack(spacing: 4) {
            TextField("Digite: o texto vai para a TV", text: $texto)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.send)
                .padding(12).background(Cor.cartao, in: RoundedRectangle(cornerRadius: 10))
                .focused($focoTexto)
                .onChange(of: texto) { antes, agora in
                    let a = Array(antes), n = Array(agora)
                    var i = 0
                    while i < a.count && i < n.count && a[i] == n[i] { i += 1 }
                    for _ in 0..<(a.count - i) { m.tecla("DEL") }
                    if i < n.count { m.digitar(String(n[i...])) }
                }
                .onSubmit { m.tecla("ENTER"); texto = ""; focoTexto = true }
            Text("Acentos saem sem o acento. Enter confirma na TV.").font(.caption).foregroundStyle(Cor.fraco)
        }
    }

    /// Atalhos do teclado físico para o controle infravermelho (os mesmos do Calivix no Mac e no Windows).
    static let atalhosIr: [String: String] = [
        "+": "VOL_UP", "=": "VOL_UP", "-": "VOL_DOWN", "m": "MUTE", "]": "CH_UP", "[": "CH_DOWN", "g": "GUIDE", "i": "INFO", "n": "MENU",
        "s": "EXIT", "x": "EXIT", "l": "LAST", "p": "POWER", " ": "PLAY_PAUSE", ",": "REWIND", ".": "FORWARD",
        "r": "RED", "v": "GREEN", "a": "YELLOW", "z": "BLUE",
    ]
    private func teclaFisicaIr(_ k: TeclaFisica) -> Bool {
        guard m.tecladoAtivo, !k.modificadores.contains(.command), !k.modificadores.contains(.control), !k.modificadores.contains(.option) else { return false }
        let mapa: [KeyEquivalent: String] = [.upArrow: "UP", .downArrow: "DOWN", .leftArrow: "LEFT", .rightArrow: "RIGHT",
                                             .return: "OK", .escape: "BACK", .delete: "BACK", .pageUp: "CH_UP", .pageDown: "CH_DOWN", .tab: "MENU"]
        if let t = mapa[k.tecla] { m.tecla(t); return true }
        let c = k.caracteres.lowercased()
        if c.count == 1, let d = c.first, d.isASCII, d.isNumber { m.tecla("NUM_\(d)"); return true }
        if let t = Self.atalhosIr[c] { m.tecla(t); return true }
        return false
    }
    private func teclaFisica(_ k: TeclaFisica) -> Bool {
        guard m.tecladoAtivo, !digitando, !k.modificadores.contains(.command), !k.modificadores.contains(.control) else { return false }
        if k.modificadores.contains(.option) {
            let alt: [KeyEquivalent: String] = [.upArrow: "VOL_UP", .downArrow: "VOL_DOWN", .leftArrow: "REWIND", .rightArrow: "FORWARD", .space: "PLAY_PAUSE"]
            let letras: [String: String] = ["h": "HOME", "m": "MUTE", "b": "BACK", "n": "MENU"]
            if let t = alt[k.tecla] ?? letras[k.tecla.character.lowercased()] { m.tecla(t); return true }
            return false
        }
        let mapa: [KeyEquivalent: String] = [.upArrow: "UP", .downArrow: "DOWN", .leftArrow: "LEFT", .rightArrow: "RIGHT",
                                             .return: "OK", .escape: "BACK", .delete: "DEL", .home: "HOME", .pageUp: "CH_UP", .pageDown: "CH_DOWN"]
        if let t = mapa[k.tecla] { m.tecla(t); return true }
        if m.atual?.texto == true, !k.caracteres.isEmpty, k.caracteres.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
            m.digitar(k.caracteres); return true
        }
        return false
    }

    /// No painel embutido baixo (iPhone deitado), as teclas encolhem um pouco para caberem todas
    private var painelBaixo: Bool { painel != nil && alturaClasse == .compact }
    private var alturaTecla: CGFloat { painelBaixo ? 34 : 44 }
    private func tecla(_ t: String, _ i: String, texto: String? = nil, alto: Bool = false) -> some View {
        BotaoTecla(repete: repete.contains(t), acao: { m.tecla(t) }) {
            Group {
                if let texto, !i.isEmpty { Label(texto, systemImage: i).font(.subheadline.bold()) }
                else if let texto { Text(texto).font(.subheadline.bold()) }
                else { Image(systemName: i).font(.system(size: 18, weight: .semibold)) }
            }
            .padding(.bottom, kbd(t) == nil ? 0 : 10)
            .frame(maxWidth: .infinity, minHeight: alturaTecla, maxHeight: alto ? .infinity : alturaTecla)
            .background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Cor.linha))
            .etiquetaTecla(kbd(t))
        }
    }
    // ---------- receptor por infravermelho (Broadlink) ----------
    // Os botões de um controle de receptor de TV a cabo. Tracejadas: teclas ainda não ensinadas. Com "Ensinar" ligado,
    // tocar num botão ensina essa tecla: aperta-se a mesma no controle original, apontado para o Broadlink.
    private func aprendida(_ t: String) -> Bool { m.atual?.aprendidas?.contains(t) == true }
    private func receptor(_ a: Aparelho) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                if m.ensinando {
                    VStack(alignment: .leading, spacing: 8) {
                        if let t = m.aprendendo {
                            Text("Aperte agora a tecla “\(Self.rotulosIr[t] ?? t)” no controle original, apontado para o emissor infravermelho e bem perto dele.").bold()
                        } else {
                            Text("Toque numa tecla aqui, aponte o controle original para o emissor infravermelho (bem perto) e aperte a mesma tecla nele. As tracejadas ainda não foram ensinadas.")
                            botaoProntos(a)
                        }
                    }
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Cor.acento.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Cor.acento.opacity(0.4)))
                }
                if m.editandoBotoes {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Toque num botão para trocar o nome ou o ícone, ou para esquecer o que foi ensinado nele.")
                        botaoProntos(a)
                    }
                    .font(.footnote).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Cor.acento.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Cor.acento.opacity(0.4)))
                }
                if a.layout == "tv-lg" { teclasLg } else { teclasReceptor }
                extras(a)
                if UIDevice.current.userInterfaceIdiom == .pad || m.tecladoFisico {
                    // discreto: só interessa a quem tem teclado ligado no iPad
                    Button { verAtalhos = true } label: { Label("Atalhos do teclado", systemImage: "keyboard").font(.caption) }
                        .foregroundStyle(Cor.fraco).padding(.top, 4)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .sheet(isPresented: $verAtalhos) { AtalhosIrView().presentationDetents([.medium, .large]) }
        .sheet(item: Binding(get: { m.teclaEditada.map(TeclaEditada.init) }, set: { m.teclaEditada = $0?.id })) { e in
            EditarTeclaView(tecla: e.id, padrao: Self.rotulosIr[e.id] ?? e.id).presentationDetents([.medium, .large])
        }
    }
    @ViewBuilder private func botaoProntos(_ a: Aparelho) -> some View {
        if let marca = a.codigosProntos {
            Button { m.usarCodigosProntos() } label: { Label("Usar os códigos da \(marca) nas teclas que faltam", systemImage: "wand.and.stars").font(.footnote.bold()) }
                .buttonStyle(.bordered).tint(Cor.acento)
        }
    }
    /// 2.0.47: o que um botão mostra: o ícone ou o nome escolhidos em "Editar", senão o padrão
    private func rotulo(_ t: String) -> Aparelho.Rotulo? { m.atual?.rotulos?[t] }
    // os botões do receptor de TV a cabo (o modelo de sempre)
    @ViewBuilder private var teclasReceptor: some View {
        if painelBaixo {
            // iPhone deitado: as teclas mais usadas ao lado do direcional, sem precisar rolar
            HStack(spacing: 12) {
                dpadIr.frame(maxWidth: 170)
                VStack(spacing: 8) {
                    HStack(spacing: 8) { teclaIr("VOL_UP", "speaker.plus"); teclaIr("CH_UP", "", texto: "CH+") }
                    HStack(spacing: 8) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("CH_DOWN", "", texto: "CH−") }
                    HStack(spacing: 8) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("MENU", "line.3.horizontal") }
                }
            }
            HStack(spacing: 8) { teclaIr("GUIDE", "", texto: "Guia"); teclaIr("INFO", "", texto: "Info"); teclaIr("MUTE", "speaker.slash") }
        } else {
            dpadIr.frame(maxWidth: 230)
            HStack(spacing: 8) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("MENU", "line.3.horizontal"); teclaIr("GUIDE", "", texto: "Guia") }
            HStack(spacing: 8) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("MUTE", "speaker.slash"); teclaIr("VOL_UP", "speaker.plus") }
            HStack(spacing: 8) { teclaIr("CH_DOWN", "", texto: "CH−"); teclaIr("INFO", "", texto: "Info"); teclaIr("CH_UP", "", texto: "CH+") }
        }
        ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { l in
            HStack(spacing: 8) { ForEach(l, id: \.self) { n in teclaIr("NUM_\(n)", "", texto: "\(n)") } }
        }
        HStack(spacing: 8) { teclaIr("LAST", "arrow.counterclockwise"); teclaIr("NUM_0", "", texto: "0"); teclaIr("EXIT", "", texto: "Sair") }
        HStack(spacing: 8) {
            teclaIr("RED", "", cor: .red); teclaIr("GREEN", "", cor: .green); teclaIr("YELLOW", "", cor: .yellow); teclaIr("BLUE", "", cor: .blue)
        }
        HStack(spacing: 8) { teclaIr("REWIND", "backward"); teclaIr("PLAY_PAUSE", "playpause"); teclaIr("FORWARD", "forward") }
    }
    // 2.0.45: o controle da TV LG (OLED CX e as da mesma linha), na ordem do controle original
    @ViewBuilder private var teclasLg: some View {
        HStack(spacing: 8) { teclaIr("INPUT", "", texto: "Entradas"); teclaIr("SETTINGS", "gearshape") }
        ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { l in
            HStack(spacing: 8) { ForEach(l, id: \.self) { n in teclaIr("NUM_\(n)", "", texto: "\(n)") } }
        }
        HStack(spacing: 8) { teclaIr("LIST", "", texto: "Lista"); teclaIr("NUM_0", "", texto: "0"); teclaIr("GUIDE", "", texto: "Guia") }
        HStack(spacing: 8) { teclaIr("VOL_UP", "speaker.plus"); teclaIr("HOME", "house"); teclaIr("CH_UP", "", texto: "CH+") }
        HStack(spacing: 8) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("MUTE", "speaker.slash"); teclaIr("CH_DOWN", "", texto: "CH−") }
        dpadIr.frame(maxWidth: 230)
        HStack(spacing: 8) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("EXIT", "", texto: "Sair") }
        HStack(spacing: 8) {
            teclaIr("RED", "", cor: .red); teclaIr("GREEN", "", cor: .green); teclaIr("YELLOW", "", cor: .yellow); teclaIr("BLUE", "", cor: .blue)
        }
        HStack(spacing: 8) { teclaIr("NETFLIX", "", texto: "Netflix"); teclaIr("PRIME", "", texto: "Prime Video") }
        HStack(spacing: 8) { teclaIr("REWIND", "backward"); teclaIr("PLAY", "play"); teclaIr("PAUSE", "pause"); teclaIr("STOP", "stop"); teclaIr("FORWARD", "forward") }
    }
    // ---------- 2.0.42: botões extras do controle (teclas a mais, atalhos de vários comandos, figuras) ----------
    @ViewBuilder private func extras(_ a: Aparelho) -> some View {
        if let s = m.anexo(de: a) {
            Divider().overlay(Cor.linha).padding(.top, 6)
            SuperView(sup: s, anexo: true)
        } else {
            Button { Task { _ = await m.criarAnexo(a) } } label: {
                Label("Botões", systemImage: "plus").font(.footnote.bold()).padding(.horizontal, 16).padding(.vertical, 8)
                    .overlay(Capsule().stroke(Cor.linha, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }.buttonStyle(.plain).foregroundStyle(Cor.fraco).padding(.top, 6)
                .accessibilityHint("Acrescentar botões a este controle: teclas a mais, atalhos de canal com vários comandos e figuras")
        }
    }
    static let rotulosIr: [String: String] = {
        var r = ["UP": "Cima", "DOWN": "Baixo", "LEFT": "Esquerda", "RIGHT": "Direita", "OK": "OK", "POWER": "Liga/desliga", "BACK": "Voltar",
                 "MENU": "Menu", "GUIDE": "Guia", "VOL_DOWN": "Volume −", "VOL_UP": "Volume +", "MUTE": "Mudo", "CH_DOWN": "Canal −", "CH_UP": "Canal +",
                 "INFO": "Info", "LAST": "Canal anterior", "EXIT": "Sair", "RED": "Vermelho", "GREEN": "Verde", "YELLOW": "Amarelo", "BLUE": "Azul",
                 "REWIND": "Voltar o vídeo", "PLAY_PAUSE": "Play/pausa", "FORWARD": "Avançar o vídeo",
                 "HOME": "Início", "SETTINGS": "Configurações", "INPUT": "Entradas", "LIST": "Lista de canais", "NETFLIX": "Netflix", "PRIME": "Prime Video",
                 "PLAY": "Play", "PAUSE": "Pausa", "STOP": "Parar"]
        for n in 0...9 { r["NUM_\(n)"] = "\(n)" }
        return r
    }()
    private var dpadIr: some View {
        GeometryReader { g in
            let t = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Cor.cartao).overlay(Circle().stroke(Cor.linha))
                VStack(spacing: 0) {
                    setaIr("UP", "chevron.up", t)
                    HStack(spacing: 0) {
                        setaIr("LEFT", "chevron.left", t)
                        BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                            Group {
                                if let s = IconesTecla.simbolo(rotulo("OK")?.icone) { Image(systemName: s).font(.system(size: t * 0.09, weight: .bold)) }
                                else { Text(rotulo("OK")?.texto ?? "OK").font(.system(size: t * 0.09, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5) }
                            }.frame(width: t * 0.34, height: t * 0.34)
                                .background(Cor.cartao2, in: Circle())
                                .overlay(Circle().stroke(m.aprendendo == "OK" ? Cor.acento : Cor.linha, style: StrokeStyle(lineWidth: 1.5, dash: aprendida("OK") ? [] : [5, 4])))
                                .etiquetaTecla(kbd("OK", ir: true))
                        }
                        setaIr("RIGHT", "chevron.right", t)
                    }
                    setaIr("DOWN", "chevron.down", t)
                }
            }
            .frame(width: t, height: t).position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
    private func setaIr(_ t: String, _ i: String, _ tam: CGFloat) -> some View {
        BotaoTecla(repete: !m.ensinando && !m.editandoBotoes, acao: { m.tecla(t) }) {
            Group {
                if let tx = rotulo(t)?.texto, IconesTecla.simbolo(rotulo(t)?.icone) == nil { Text(tx).font(.system(size: tam * 0.06, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5) }
                else { Image(systemName: IconesTecla.simbolo(rotulo(t)?.icone) ?? i).font(.system(size: tam * 0.1, weight: .bold)) }
            }.frame(width: tam * 0.33, height: tam * 0.33)
                .foregroundStyle(m.aprendendo == t ? Cor.acento : aprendida(t) ? .white : Cor.fraco)
                .etiquetaTecla(kbd(t, ir: true))
        }
    }
    private func teclaIr(_ t: String, _ i: String, texto: String? = nil, cor: Color? = nil) -> some View {
        let ok = aprendida(t), agora = m.aprendendo == t
        return BotaoTecla(repete: repete.contains(t) && !m.ensinando && !m.editandoBotoes, acao: { m.tecla(t) }) {
            Group {
                if let s = IconesTecla.simbolo(rotulo(t)?.icone) { Image(systemName: s).font(.system(size: 18, weight: .semibold)) }
                else if let tx = rotulo(t)?.texto { Text(tx).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.6) }
                else if let texto { Text(texto).font(.subheadline.bold()) }
                else if !i.isEmpty { Image(systemName: i).font(.system(size: 18, weight: .semibold)) }
                else { Color.clear }
            }
            .padding(.bottom, cor == nil && kbd(t, ir: true) != nil ? 10 : 0)
            .frame(maxWidth: .infinity, minHeight: cor == nil ? 44 : 30, maxHeight: cor == nil ? 44 : 30)
            .background(cor?.opacity(0.85) ?? Cor.cartao2, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(agora ? Cor.acento : Cor.linha, style: StrokeStyle(lineWidth: agora ? 2 : 1, dash: ok ? [] : [5, 4])))
            .etiquetaTecla(kbd(t, ir: true))
            .opacity(ok || agora ? 1 : 0.55)
        }
    }

    private func aviso(_ t: String, _ d: String, acao: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            Text(t).font(.headline)
            Text(d).font(.subheadline).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
            if let acao { Button("Continuar", action: acao).buttonStyle(.bordered).padding(.top, 6) }
        }.padding(30)
    }
}

// ---------- aparelhos ----------
struct AparelhosView: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    @State private var pareando: String?
    @State private var codigo = ""
    @State private var erro: String?
    @State private var ocupado = false
    @State private var novoNome = ""
    @State private var novoIp = ""
    @State private var achados: [Api.Emissor]?
    @State private var tuyas: Api.ListaTuya?
    @State private var irLayout = "receptor"
    @State private var conta: Api.ContaTuya?
    @State private var contaId = ""
    @State private var contaSegredo = ""
    @State private var contaRegiao = "us"
    /// o emissor escolhido: o MAC de um Broadlink ou "tuya:<id>"
    @State private var emissor: String?
    @State private var irNome = ""
    @State private var irIp = ""
    @State private var procurando = false
    @State private var renomeando: Aparelho?
    @State private var nomeSuper = ""
    @State private var novoNomeAparelho = ""
    // 2.0.47: ícones dos aparelhos (o de um aparelho já adicionado e os escolhidos ao adicionar)
    @State private var personalizando: Aparelho?
    @State private var visualNovo: Aparelho.Visual?
    @State private var visualIr: Aparelho.Visual?
    @State private var escolhendoIcone: String? // "novo" ou "ir"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GradeControles(escolher: { fechar() }, personalizando: $personalizando)
                } header: { Text("Controles") } footer: { Text("Toque num ícone para controlar. Tocar e segurar um aparelho troca o ícone dele (cor, símbolo ou uma figura).") }
                if let p = m.noAr, let id = p.aparelho, let a = m.aparelhos.first(where: { $0.id == id }) {
                    Section("No ar agora") {
                        linha(a, detalhe: "Ligado na placa \(p.nome)")
                    }
                }
                if let p = m.noAr {
                    Section {
                        Picker("Controle padrão", selection: Binding(get: { p.padrao ?? "" }, set: { novo in definirPadrao(p, novo) })) {
                            Text("Automático").tag("")
                            ForEach(m.aparelhos) { a in Text(a.nome).tag(a.id) }
                            if !m.supers.isEmpty {
                                Section("Super controles") { ForEach(m.supers) { s in Text(s.nome).tag("super:" + s.id) } }
                            }
                        }
                    } header: { Text("Placa \(p.nome)") } footer: { Text("Ao abrir esta placa, o controle já vem neste aparelho, em todos os apps. Automático: o aparelho detectado na imagem da placa.") }
                }
                Section {
                    ForEach(m.aparelhos) { a in
                        linha(a, detalhe: [a.local, a.modelo ?? (a.infravermelho ? (a.emissor == "tuya" ? "Infravermelho (emissor Tuya)" : "Infravermelho (Broadlink)") : nil), a.endereco].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · "))
                            .swipeActions(edge: .leading) { Button("Renomear") { renomear(a) }.tint(Cor.acento) }
                            .swipeActions {
                                if a.tvId == nil { Button("Tirar", role: .destructive) { tirar(a) } }
                                else { Button("Esquecer", role: .destructive) { m.esquecer(a, true) } }
                            }
                            .contextMenu {
                                Button("Renomear", systemImage: "pencil") { renomear(a) }
                                Button("Personalizar ícone", systemImage: "paintbrush") { personalizando = a }
                                if a.infravermelho {
                                    Menu("Modelo do controle") {
                                        ForEach(Self.modelosIr, id: \.0) { v, n in
                                            Button { mudarLayout(a, v) } label: { if (a.layout ?? "receptor") == v { Label(n, systemImage: "checkmark") } else { Text(n) } }
                                        }
                                    }
                                }
                                if a.tvId == nil { Button("Tirar do controle", systemImage: "trash", role: .destructive) { tirar(a) } }
                                else { Button("Esquecer", systemImage: "eye.slash", role: .destructive) { m.esquecer(a, true) } }
                            }
                    }
                } header: { Text("Aparelhos") } footer: { Text("Arraste um aparelho para a direita para trocar o nome, ou para a esquerda para esquecê-lo (ele some desta lista e a TV continua no Calivix; os adicionados só no controle são tirados). Tocar e segurar mostra as mesmas opções.") }
                if !m.esquecidos.isEmpty {
                    Section("Esquecidos") {
                        ForEach(m.esquecidos) { a in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.nome).bold()
                                    Text([a.local, a.endereco].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")).font(.footnote).foregroundStyle(Cor.fraco)
                                }
                                Spacer()
                                Button("Mostrar de novo") { m.esquecer(a, false) }.buttonStyle(.bordered).font(.footnote)
                            }
                        }
                    }
                }
                Section {
                    ForEach(m.supers) { s in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.nome).bold()
                                Text("\(s.itens.filter(\.botao).count) botões").font(.footnote).foregroundStyle(Cor.fraco)
                            }
                            Spacer()
                            Button("Montar") { m.usarSuper(s, montar: true); fechar() }.buttonStyle(.bordered).font(.footnote)
                            Button("Usar") { m.usarSuper(s); fechar() }.buttonStyle(.borderedProminent).font(.footnote)
                        }
                    }
                    HStack {
                        TextField("Nome do super controle (ex.: Sala)", text: $nomeSuper)
                        Button("Criar") { criarSuper() }.buttonStyle(.bordered).disabled(nomeSuper.trimmingCharacters(in: .whitespaces).isEmpty || ocupado)
                    }
                } header: { Text("Super controles") } footer: { Text("Um controle só, com botões de aparelhos diferentes (por exemplo, o volume da TV e os canais do receptor) e etiquetas sobre os grupos de botões.") }
                Section {
                    DisclosureGroup("Adicionar outro aparelho") {
                        Text("Para Android TV / Google TV que não estão no Calivix. O \"controle pelo celular\" precisa estar ligado nele.").font(.footnote).foregroundStyle(Cor.fraco)
                        TextField("Nome (ex.: TV do quarto)", text: $novoNome)
                        TextField("Endereço (IP da rede de casa ou da Tailnet)", text: $novoIp).keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
                        botaoIcone("novo", nome: novoNome, visualNovo)
                        Button("Adicionar") { adicionar(["nome": novoNome, "ip": novoIp].merging(visualNovo.map { ["visual": $0.json] } ?? [:]) { a, _ in a }) }.disabled(ocupado || novoNome.isEmpty || novoIp.isEmpty)
                    }
                    DisclosureGroup("Adicionar aparelho por infravermelho") {
                        Text("Para receptor de TV a cabo e outros aparelhos com controle infravermelho. Um emissor infravermelho no Wi-Fi de casa, de frente para o aparelho, repete os sinais do controle original (Broadlink, como RM Mini 3 e RM4, e os Tuya do app Smart Life, como o Geonav). Depois de adicionar, ensine as teclas com o controle original.").font(.footnote).foregroundStyle(Cor.fraco)
                        Button(procurando ? "Procurando…" : "Procurar emissor") { procurar(nil) }.disabled(procurando)
                        if let l = achados {
                            let ts = tuyas?.aparelhos ?? []
                            if l.isEmpty && ts.isEmpty {
                                Text("Nenhum emissor infravermelho respondeu. Confira se ele está na tomada e no Wi-Fi de casa (2,4 GHz). Se souber o IP dele, procure direto:").font(.footnote).foregroundStyle(Cor.fraco)
                            }
                            ForEach(l) { x in
                                Button { emissor = x.mac } label: {
                                    HStack {
                                        Image(systemName: emissor == x.mac ? "largecircle.fill.circle" : "circle").foregroundStyle(Cor.acento)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Emissor \(x.ip)").foregroundStyle(.white)
                                            Text("Broadlink · \(x.mac)" + (x.usadoPor.map { " · já usado por \($0)" } ?? "")).font(.caption).foregroundStyle(Cor.fraco)
                                            if x.travado == true { Text("Bloqueado: desligue \"Bloquear dispositivo\" no app BroadLink").font(.caption).foregroundStyle(Cor.vermelho) }
                                        }
                                    }
                                }
                            }
                            ForEach(ts) { x in
                                Button { emissor = "tuya:" + x.id } label: {
                                    HStack {
                                        Image(systemName: emissor == "tuya:" + x.id ? "largecircle.fill.circle" : "circle").foregroundStyle(Cor.acento)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(x.nome).foregroundStyle(.white)
                                            Text("Tuya · \(x.produto ?? x.categoria ?? "")" + (x.ir == true ? "" : " (não parece um emissor infravermelho)") + (x.online == false ? " · fora do ar" : "") + (x.usadoPor.map { " · já usado por \($0)" } ?? "")).font(.caption).foregroundStyle(Cor.fraco)
                                        }
                                    }
                                }
                            }
                            if let t = tuyas {
                                if !t.configurada { Text("Emissores Tuya (Geonav, Smart Life): coloque a conta Tuya logo abaixo para eles aparecerem aqui.").font(.footnote).foregroundStyle(Cor.fraco) }
                                else if let e = t.erro { Text("Conta Tuya: \(e)").font(.footnote).foregroundStyle(Cor.vermelho) }
                                else if ts.isEmpty { Text("A conta Tuya não tem aparelhos. O emissor precisa estar no app Smart Life, na conta ligada ao projeto da Tuya.").font(.footnote).foregroundStyle(Cor.fraco) }
                            }
                            if !l.isEmpty || !ts.isEmpty {
                                TextField("Nome do aparelho (ex.: TV LG do estúdio)", text: $irNome)
                                Picker("Modelo do controle", selection: $irLayout) { ForEach(Self.modelosIr, id: \.0) { v, n in Text(n).tag(v) } }
                                botaoIcone("ir", nome: irNome, visualIr)
                                Button(ocupado && emissor?.hasPrefix("tuya:") == true ? "Procurando o emissor na rede…" : "Adicionar") { adicionarIr(l) }.disabled(ocupado || emissor == nil)
                            }
                            HStack {
                                TextField("IP do emissor (ex.: 192.168.0.103)", text: $irIp).keyboardType(.numbersAndPunctuation).autocorrectionDisabled()
                                Button("Procurar neste IP") { procurar(irIp.trimmingCharacters(in: .whitespaces)) }.buttonStyle(.bordered).font(.footnote).disabled(procurando || irIp.isEmpty)
                            }
                        }
                    }
                    DisclosureGroup("Conta Tuya (emissores Tuya / Smart Life)") {
                        Text(conta?.configurada == true ? "Conta guardada (Access ID \(conta?.clientId ?? "")). Para trocar, preencha de novo."
                             : "No site iot.tuya.com, abra o projeto (Cloud › Development), ligue a conta do app Smart Life a ele (Devices › Link App Account) e copie o Access ID e o Access Secret. O Calivix usa a nuvem da Tuya só para achar o emissor e pegar a chave dele; as teclas vão direto pela rede de casa.").font(.footnote).foregroundStyle(Cor.fraco)
                        TextField("Access ID / Client ID", text: $contaId).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Access Secret / Client Secret", text: $contaSegredo)
                        Picker("Centro de dados", selection: $contaRegiao) {
                            ForEach((conta?.regioes ?? ["us": "América Ocidental (Brasil e EUA)"]).sorted(by: { $0.key < $1.key }), id: \.key) { k, n in Text(n).tag(k) }
                        }
                        Button("Guardar") { guardarConta() }.disabled(ocupado || contaId.isEmpty || contaSegredo.isEmpty)
                    }
                    .task { if conta == nil { conta = try? await Api.shared.contaTuya(); contaRegiao = conta?.regiao ?? "us" } }
                }
                if m.escolhido != nil {
                    Section { Button("Seguir o que está no ar") { m.usar(nil); fechar() } }
                        footer: { Text("Sem escolha, o controle vai para o aparelho ligado na placa que alguém está assistindo no No Ar.") }
                }
                Section { Button("Sair do servidor", role: .destructive) { m.sair() } }
                    footer: { Text(Api.shared.servidor) }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            .navigationTitle("Aparelhos").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto") { fechar() } } }
            .sheet(item: $personalizando) { a in
                EditarIconeAparelhoView(nome: a.nome, inicial: a.visual) { v in
                    Task { do { _ = try await Api.shared.mudarVisual(a.id, v); await m.atualizar() } catch { erro = error.localizedDescription } }
                }.environmentObject(m)
            }
            .sheet(item: Binding(get: { escolhendoIcone.map(TeclaEditada.init) }, set: { escolhendoIcone = $0?.id })) { e in
                EditarIconeAparelhoView(nome: e.id == "ir" ? irNome : novoNome, inicial: e.id == "ir" ? visualIr : visualNovo) { v in
                    if e.id == "ir" { visualIr = v } else { visualNovo = v }
                }.environmentObject(m)
            }
            .alert("Código da TV", isPresented: Binding(get: { pareando != nil }, set: { if !$0 { pareando = nil } })) {
                TextField("A1B2C3", text: $codigo).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Confirmar") { confirmar() }
                Button("Cancelar", role: .cancel) { pareando = nil }
            } message: { Text("Digite o código de 6 caracteres que apareceu na tela da TV.") }
            .alert("Renomear", isPresented: Binding(get: { renomeando != nil }, set: { if !$0 { renomeando = nil } })) {
                TextField("Nome", text: $novoNomeAparelho)
                Button("Salvar") { salvarNome() }
                Button("Cancelar", role: .cancel) { renomeando = nil }
            } message: { Text(renomeando?.tvId != nil ? "Nome deste aparelho no controle. Deixe vazio para voltar ao nome da TV no Calivix." : "Nome deste aparelho.") }
            .alert("Não deu certo", isPresented: Binding(get: { erro != nil }, set: { if !$0 { erro = nil } })) { Button("OK") {} } message: { Text(erro ?? "") }
        }
    }

    private func linha(_ a: Aparelho, detalhe: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.nome).bold()
                if !detalhe.isEmpty { Text(detalhe).font(.footnote).foregroundStyle(Cor.fraco) }
                Text(a.infravermelho ? "Infravermelho · \(a.aprendidas?.count ?? 0) teclas" : a.pronto ? (a.metodo == "adb" ? "Pelo ADB" : "Pareado") : "Não pareado").font(.caption).foregroundStyle(a.pronto ? Cor.fraco : Cor.acento)
            }
            Spacer()
            if a.metodo == "v2" {
                Button(a.pronto ? "Parear de novo" : "Parear") { parear(a) }.buttonStyle(.bordered).font(.footnote).disabled(ocupado)
            }
            if a.pronto {
                Button("Controlar") { m.usar(a); fechar() }.buttonStyle(.borderedProminent).font(.footnote)
            }
        }
    }
    private func procurar(_ ip: String?) {
        procurando = true
        Task {
            do {
                let r = try await Api.shared.procurarEmissores(ip: ip)
                let l = r.broadlinks, ts = r.tuya?.aparelhos ?? []
                achados = l; tuyas = r.tuya
                let ids = l.map(\.mac) + ts.map { "tuya:" + $0.id }
                if emissor == nil || !ids.contains(emissor!) { emissor = ts.first(where: { $0.ir == true }).map { "tuya:" + $0.id } ?? ids.first }
            }
            catch { erro = error.localizedDescription }
            procurando = false
        }
    }
    static let modelosIr = [("receptor", "Receptor de TV a cabo"), ("tv-lg", "TV LG (OLED, NanoCell, UHD)")]
    private func mudarLayout(_ a: Aparelho, _ layout: String) {
        Task { do { _ = try await Api.shared.mudarLayout(a.id, layout); await m.atualizar() } catch { erro = error.localizedDescription } }
    }
    private func guardarConta() {
        ocupado = true
        Task {
            do { conta = try await Api.shared.guardarContaTuya(id: contaId.trimmingCharacters(in: .whitespaces), segredo: contaSegredo.trimmingCharacters(in: .whitespaces), regiao: contaRegiao); contaSegredo = ""; procurar(nil) }
            catch { erro = error.localizedDescription }
            ocupado = false
        }
    }
    /// 2.0.47: o ícone escolhido ao adicionar (prévia pequena e o botão que abre a escolha)
    private func botaoIcone(_ qual: String, nome: String, _ v: Aparelho.Visual?) -> some View {
        Button { escolhendoIcone = qual } label: {
            HStack(spacing: 12) {
                IconeSuper(b: (v ?? Aparelho.Visual()).item(nome: nome.isEmpty ? "Aparelho" : nome), tam: 36)
                Text(v == nil ? "Escolher o ícone (opcional)" : "Trocar o ícone")
            }
        }
    }
    private func adicionarIr(_ l: [Api.Emissor]) {
        if let e = emissor, e.hasPrefix("tuya:") {
            var c: [String: Any] = ["metodo": "ir", "emissor": "tuya", "tuyaId": String(e.dropFirst(5)), "nome": irNome, "layout": irLayout]
            if let v = visualIr { c["visual"] = v.json }
            if !irIp.isEmpty { c["ip"] = irIp.trimmingCharacters(in: .whitespaces) }
            return adicionar(c, espera: true)
        }
        guard let x = l.first(where: { $0.mac == emissor }) else { return }
        var c: [String: Any] = ["metodo": "ir", "nome": irNome, "ip": x.ip, "mac": x.mac, "layout": irLayout]
        if let v = visualIr { c["visual"] = v.json }
        if let t = x.tipo { c["tipo"] = t }
        adicionar(c)
    }
    private func adicionar(_ corpo: [String: Any], espera: Bool = false) {
        ocupado = true
        Task {
            do {
                let a = try await Api.shared.adicionar(corpo, espera: espera ? 90 : 15)
                novoNome = ""; novoIp = ""; irNome = ""; achados = nil; visualNovo = nil; visualIr = nil
                await m.atualizar(); m.usar(m.aparelhos.first { $0.id == a.id } ?? a); fechar()
            } catch { erro = error.localizedDescription }
            ocupado = false
        }
    }
    private func definirPadrao(_ p: PlacaNoAr, _ id: String) {
        Task {
            do { try await Api.shared.padrao(fonte: p.placa, nome: p.nome, aparelho: id.isEmpty ? nil : id); await m.atualizar(); if !id.isEmpty { m.usar(nil) } }
            catch { erro = error.localizedDescription }
        }
    }
    private func criarSuper() {
        ocupado = true
        Task {
            do { let s = try await Api.shared.criarSuper(nomeSuper.trimmingCharacters(in: .whitespaces)); nomeSuper = ""; await m.atualizar(); m.usarSuper(s, montar: true); fechar() }
            catch { erro = error.localizedDescription }
            ocupado = false
        }
    }
    private func renomear(_ a: Aparelho) { novoNomeAparelho = a.nome; renomeando = a }
    private func salvarNome() {
        guard let a = renomeando else { return }
        renomeando = nil
        let nome = novoNomeAparelho.trimmingCharacters(in: .whitespaces)
        guard nome != a.nome else { return }
        Task {
            do { try await Api.shared.renomear(a.id, nome); await m.atualizar() }
            catch { erro = error.localizedDescription }
        }
    }
    private func tirar(_ a: Aparelho) {
        Task {
            do { try await Api.shared.tirar(a.id); if m.escolhido == a.id { m.usar(nil) }; await m.atualizar() }
            catch { erro = error.localizedDescription }
        }
    }
    private func parear(_ a: Aparelho) {
        ocupado = true
        Task {
            do { try await Api.shared.parear(a.id); codigo = ""; pareando = a.id }
            catch { erro = error.localizedDescription }
            ocupado = false
        }
    }
    private func confirmar() {
        guard let id = pareando else { return }
        Task {
            do { _ = try await Api.shared.codigo(id, codigo); pareando = nil; await m.atualizar(); m.usar(m.aparelhos.first { $0.id == id }); fechar() }
            catch { pareando = nil; erro = error.localizedDescription }
        }
    }
}

// ---------- superfície de toque ----------
/// Setas: cada trecho deslizado vira uma seta (na direção que mais andou); um toque é o OK.
/// Mouse: a seta do mouse na TV acompanha o dedo (com aceleração); toque = clique; segurar e arrastar = arrastar.
/// Dois dedos: rolar (setas para cima/baixo, ou a roda do mouse).
struct SuperficieToque: UIViewRepresentable {
    var mouse: Bool
    var aoSeta: (String) -> Void
    var aoMouse: (Double, Double) -> Void
    var aoBotao: (String) -> Void
    var aoRolar: (Double) -> Void

    func makeCoordinator() -> Coord { Coord() }
    func makeUIView(context: Context) -> UIView {
        let v = UIView(); v.backgroundColor = .clear; v.isMultipleTouchEnabled = true
        let c = context.coordinator
        let um = UIPanGestureRecognizer(target: c, action: #selector(Coord.um(_:))); um.maximumNumberOfTouches = 1
        let dois = UIPanGestureRecognizer(target: c, action: #selector(Coord.dois(_:))); dois.minimumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coord.toque(_:)))
        let segura = UILongPressGestureRecognizer(target: c, action: #selector(Coord.segura(_:))); segura.minimumPressDuration = 0.45
        [um, dois, tap, segura].forEach { v.addGestureRecognizer($0) }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.dono = self }

    final class Coord: NSObject {
        var dono: SuperficieToque?
        private let passo: CGFloat = 34
        private var ancora = CGPoint.zero, ultimo = CGPoint.zero, rola: CGFloat = 0, arrastando = false
        @objc func um(_ g: UIPanGestureRecognizer) {
            guard let d = dono, let v = g.view else { return }
            let p = g.translation(in: v)
            if g.state == .began { ancora = .zero; ultimo = .zero }
            guard g.state == .changed else { return }
            if d.mouse {
                let vel = g.velocity(in: v), mx = p.x - ultimo.x, my = p.y - ultimo.y
                ultimo = p
                let ganho = 1.6 + min(4, hypot(vel.x, vel.y) / 1000 * 2.2)
                d.aoMouse(Double(mx * ganho), Double(my * ganho))
                return
            }
            let dx = p.x - ancora.x, dy = p.y - ancora.y
            guard max(abs(dx), abs(dy)) >= passo else { return }
            if abs(dx) >= abs(dy) { d.aoSeta(dx > 0 ? "RIGHT" : "LEFT"); ancora.x += dx > 0 ? passo : -passo; ancora.y = p.y }
            else { d.aoSeta(dy > 0 ? "DOWN" : "UP"); ancora.y += dy > 0 ? passo : -passo; ancora.x = p.x }
        }
        @objc func dois(_ g: UIPanGestureRecognizer) {
            guard let d = dono, let v = g.view else { return }
            if g.state == .began { rola = 0; ultimo = .zero }
            guard g.state == .changed else { return }
            let p = g.translation(in: v)
            rola += p.y - ultimo.y; ultimo = p
            while abs(rola) >= 24 { let s: CGFloat = rola > 0 ? 1 : -1; rola -= s * 24; d.aoRolar(Double(s)) }
        }
        @objc func toque(_ g: UITapGestureRecognizer) {
            guard let d = dono else { return }
            if d.mouse { d.aoBotao("clique") } else { d.aoSeta("OK") }
        }
        @objc func segura(_ g: UILongPressGestureRecognizer) {
            guard let d = dono, let v = g.view else { return }
            let p = g.location(in: v)
            switch g.state {
            case .began:
                ultimo = p
                if d.mouse { arrastando = true; d.aoBotao("apertar") } else { d.aoSeta("OK") }
            case .changed:
                guard arrastando else { return }
                d.aoMouse(Double((p.x - ultimo.x) * 2), Double((p.y - ultimo.y) * 2)); ultimo = p
            default:
                if arrastando { arrastando = false; d.aoBotao("soltar") }
            }
        }
    }
}


/// Atalhos do teclado físico (iPad com teclado) para o controle infravermelho: os mesmos do Calivix no Mac e no Windows.
struct AtalhosIrView: View {
    @Environment(\.dismiss) private var fechar
    static let lista: [(String, String)] = [
        ("Setas, Enter", "Setas, OK"), ("Esc ou Apagar", "Voltar"), ("0 a 9", "Números"), ("] e [ (ou Page Up e Page Down)", "Canal + e −"),
        ("+ ou =, − e M", "Volume +, Volume − e Mudo"), ("G", "Guia"), ("I", "Info"), ("N ou Tab", "Menu"), ("S ou X", "Sair"), ("L", "Canal anterior"),
        ("P", "Liga/desliga"), ("Espaço", "Tocar/pausar"), (", e .", "Voltar e avançar o vídeo"), ("R, V, A e Z", "Vermelho, Verde, Amarelo e Azul"),
    ]
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Self.lista, id: \.0) { k, v in
                        HStack(alignment: .top) {
                            Text(k).font(.system(.callout, design: .monospaced).bold()).frame(maxWidth: .infinity, alignment: .leading)
                            Text(v).font(.callout).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                } footer: { Text("Com o teclado físico ativado, estas teclas vão para o aparelho infravermelho.") }
            }
            .navigationTitle("Atalhos do teclado").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { fechar() } } }
        }
    }
}

// ---------- 2.0.47: editar um botão do controle infravermelho ----------
struct TeclaEditada: Identifiable { let id: String }
struct EditarTeclaView: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let tecla: String
    let padrao: String
    @State private var texto = ""
    @State private var icone = ""
    @State private var confirmarEsquecer = false
    private var a: Aparelho? { m.atual }
    var body: some View {
        NavigationStack {
            Form {
                Section("Nome") { TextField(padrao, text: $texto).textInputAutocapitalization(.sentences) }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                        celula(nil, "textformat")
                        ForEach(IconesTecla.lista, id: \.nome) { i in celula(i.nome, i.simbolo) }
                    }.padding(.vertical, 4)
                } header: { Text("Ícone") } footer: { Text("O ícone aparece no lugar do nome. O primeiro mostra o nome.") }
                if a?.rotulos?[tecla] != nil {
                    Section { Button("Nome e ícone padrão") { m.rotular(tecla, texto: "", icone: ""); fechar() } }
                }
                Section {
                    if a?.aprendidas?.contains(tecla) == true {
                        Button("Esquecer o que foi ensinado", role: .destructive) { confirmarEsquecer = true }
                    } else {
                        Text("Esta tecla ainda não foi ensinada.").foregroundStyle(.secondary)
                    }
                    if let marca = a?.codigosProntos {
                        Button("Usar o código da \(marca)") { m.usarCodigosProntos(tecla); fechar() }
                    }
                } header: { Text("Tecla") }
            }
            .navigationTitle("Botão “\(padrao)”").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { m.rotular(tecla, texto: texto.trimmingCharacters(in: .whitespaces), icone: icone); fechar() } }
            }
            .confirmationDialog("Esquecer a tecla “\(padrao)”?", isPresented: $confirmarEsquecer, titleVisibility: .visible) {
                Button("Esquecer", role: .destructive) { m.esquecerTecla(tecla); fechar() }
            } message: { Text("O botão volta a ficar tracejado; ensine de novo quando quiser.") }
            .onAppear { texto = a?.rotulos?[tecla]?.texto ?? ""; icone = a?.rotulos?[tecla]?.icone ?? "" }
        }
    }
    private func celula(_ nome: String?, _ simbolo: String) -> some View {
        let on = icone == (nome ?? "")
        return Button { icone = nome ?? "" } label: {
            Image(systemName: simbolo).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? Cor.acento : Cor.linha))
                .foregroundStyle(on ? Cor.acento : .primary)
        }.buttonStyle(.plain)
    }
}
