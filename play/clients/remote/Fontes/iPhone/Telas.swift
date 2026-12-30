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
/// O controle embutido ao lado (ou embaixo) da transmissão no Calivix (iPhone, iPad e Mac): ganha os botões de tela cheia
/// e de fechar. Nil fora dali (Calivix Remote e o controle da aba TVs): nada muda.
public struct PainelControle {
    let expandido: Bool
    /// painel alto e estreito (ao lado da imagem no iPad deitado): os botões ficam empilhados
    let alto: Bool
    let expandir: () -> Void
    let fechar: () -> Void
    public init(expandido: Bool, alto: Bool = false, expandir: @escaping () -> Void, fechar: @escaping () -> Void) {
        self.expandido = expandido; self.alto = alto; self.expandir = expandir; self.fechar = fechar
    }
}
/// O controle da imagem que está aberta no app: o mouse sobre ela (CamadaMouse) vai para o aparelho dele
private struct ChaveDaImagem: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var controleDaImagem: Bool { get { self[ChaveDaImagem.self] } set { self[ChaveDaImagem.self] = newValue } } }
private struct ChaveCena: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues { var cenaPropria: Bool { get { self[ChaveCena.self] } set { self[ChaveCena.self] = newValue } } }
private struct ChavePainel: EnvironmentKey { static let defaultValue: PainelControle? = nil }
extension EnvironmentValues { var painelControle: PainelControle? { get { self[ChavePainel.self] } set { self[ChavePainel.self] = newValue } } }

/// Botões lado a lado que passam para a linha de baixo quando não cabem
struct FluxoApps: Layout {
    var vao: CGFloat = 8
    private func lugares(_ largura: CGFloat, _ itens: Subviews) -> ([CGRect], CGSize) {
        var r: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, linha: CGFloat = 0, maior: CGFloat = 0
        for v in itens {
            var t = v.sizeThatFits(.unspecified)
            if t.width > largura { t = v.sizeThatFits(ProposedViewSize(width: largura, height: nil)) }
            if x > 0, x + t.width > largura { x = 0; y += linha + vao; linha = 0 }
            r.append(CGRect(origin: CGPoint(x: x, y: y), size: t))
            x += t.width + vao; linha = max(linha, t.height); maior = max(maior, x - vao)
        }
        return (r, CGSize(width: maior, height: y + linha))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { lugares(proposal.width ?? .infinity, subviews).1 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, lugares(b.width, subviews).0) { v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: ProposedViewSize(r.size)) }
    }
}
/// Todos os apps do aparelho, para quando são muitos
private struct TodosOsApps: View {
    let apps: [Aparelho.App]
    let abrir: (String) -> Void
    @Environment(\.dismiss) private var fechar
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach(apps, id: \.pacote) { app in
                        Button { abrir(app.pacote); fechar() } label: {
                            Text(app.nome).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48)
                                .vidro(RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(EstiloVidro())
                    }
                }.padding(16)
            }
            .background(Cor.fundo).navigationTitle("Apps").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() }.fontWeight(.semibold).foregroundStyle(Cor.acento) } }
        }
    }
}

struct ControleView: View {
    @Environment(\.painelControle) private var painel
    @Environment(\.controleDaImagem) private var daImagem
    @Environment(\.cenaPropria) private var cenaPropria
    @EnvironmentObject var m: Modelo
    @AppStorage(Visual.chave) private var visual: Visual = .cristal
    @State private var escolher = false
    @State private var digitando = false
    @State private var texto = ""
    @FocusState private var focoTexto: Bool
    @FocusState private var focoTeclado: Bool
    @ObservedObject private var tecladoFisico = TecladoFisico.shared
    @State private var verAtalhos = false
    @State private var verExtras = false
    @State private var verApps = false
    private let repete: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "REWIND", "FORWARD"]
    /// A tecla do teclado físico que aciona o botão (para a etiqueta), ou nil sem teclado ou com o Teclado desativado.
    private func kbd(_ t: String, ir: Bool = false) -> String? {
        guard m.tecladoAtivo, tecladoFisico.ligado else { return nil }
        return (ir ? EtiquetasTeclado.ir : EtiquetasTeclado.tv)[t]
    }

    var body: some View {
        VStack(spacing: 0) {
        topo
        ZStack {
            if let s = m.situacao, !s.ligado {
                aviso("O servidor ainda não está pronto para o controle remoto.", "Atualize o Calivix no servidor para a versão 2.0.0 ou mais nova.")
            } else if let s = m.superAtual {
                SuperView(sup: s)
            } else if let a = m.atual, a.pronto, a.infravermelho {
                receptor(a)
                    // teclado do iPad: setas, Enter, números e letras viram as teclas do controle infravermelho
                    .teclasFisicas(ativo: m.tecladoAtivo, foco: $focoTeclado) { k in !escFechaVideo(k) && teclaFisicaIr(k) }
            } else if let a = m.atual, a.pronto {
                controle(a).padding(.horizontal, 16).padding(.bottom, 10)
                    // teclado do iPad (ou Bluetooth): com Ativado, as teclas vão para a TV
                    .teclasFisicas(ativo: m.tecladoAtivo && !digitando, foco: $focoTeclado) { k in !escFechaVideo(k) && teclaFisica(k) }
            } else if m.situacao != nil, m.placa != nil, m.detectando {
                VStack(spacing: 12) { ProgressView(); Text("Descobrindo o aparelho ligado nesta placa…").font(.subheadline).foregroundStyle(Cor.fraco) }.padding(30)
            } else if m.situacao != nil, m.placa != nil, m.aparelhos.contains(where: \.pronto) {
                aviso("Qual aparelho está ligado nesta placa?", "O Calivix não conseguiu descobrir pela imagem. Escolha uma vez: ele fica guardado nesta placa, em todos os apps.", botao: "Escolher") { escolher = true }
            } else if m.situacao != nil {
                aviso("Nenhum aparelho pronto.", "Escolha um aparelho e pareie: a TV mostra um código para você digitar aqui.") { escolher = true }
            } else if let e = m.erro {
                aviso("Sem conexão", e) { Task { await m.atualizar() } }
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { if cenaPropria { CenaVidro().ignoresSafeArea() } }
        .onChange(of: visual) { Ponte.shared.enviar() } // o relógio usa o mesmo visual
        .overlay(alignment: .bottom) {
            if let t = m.aviso {
                Text(t).font(.footnote).padding(12).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12))
                    .padding().onTapGesture { m.aviso = nil }
            }
        }
        .sheet(isPresented: $escolher) { AparelhosView().environmentObject(m).folha() }
        .sheet(isPresented: $verExtras) {
            if let a = m.atual { MeusBotoesView(aparelho: a).environmentObject(m).folha() }
        }
        .onAppear { m.iniciar() }
        // o mouse sobre a imagem da TV (CamadaMouse) vale com o controle aberto ou fechado (Mac, e iPad com mouse)
        .onAppear { avisarMouse() }
        .onChange(of: mouseNaImagem) { avisarMouse() }
        .onDisappear {
            if MouseNaImagem.shared.modelo === m { MouseNaImagem.shared.modelo = nil }
            if daImagem, m.setaNaTv { m.rato(fim: true) }
        }
    }
    private var mouseNaImagem: Bool { daImagem && painel?.expandido != true && m.superAtual == nil && m.atual?.mouse == true && m.mouseNaImagem }
    private func avisarMouse() {
        if mouseNaImagem { MouseNaImagem.shared.modelo = m } else if MouseNaImagem.shared.modelo === m { MouseNaImagem.shared.modelo = nil }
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
                        Redondo(icone: p.expandido ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", tam: 44)
                    }.buttonStyle(.plain).accessibilityLabel(p.expandido ? "Mostrar a transmissão" : "Controle em tela cheia")
                    Button(action: p.fechar) { Redondo(icone: "xmark", tam: 44) }
                        .buttonStyle(.plain).accessibilityLabel("Fechar o controle")
                }
            }
            if duasLinhas, m.superAtual == nil, m.atual?.pronto == true {
                // à esquerda: o Ligar/desligar não pode ficar embaixo do Fechar (fácil de errar)
                HStack(spacing: 12) { acoes; Spacer(minLength: 0) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, painel == nil ? 8 : 6)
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
                            .background(m.ensinando ? Cor.acento.opacity(0.2) : Color.white.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(m.ensinando ? Cor.acento : Color.white.opacity(0.2)))
                    }.buttonStyle(.plain).foregroundStyle(m.ensinando ? Cor.acento : Cor.fraco)
                }
                if !m.ensinando {
                    // 2.0.47: editar os botões (nome, ícone, esquecer a tecla ensinada)
                    Button { m.editandoBotoes.toggle() } label: {
                        Text(m.editandoBotoes ? "Concluir" : "Editar").font(.footnote.bold())
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(m.editandoBotoes ? Cor.acento.opacity(0.2) : Color.white.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(m.editandoBotoes ? Cor.acento : Color.white.opacity(0.2)))
                    }.buttonStyle(.plain).foregroundStyle(m.editandoBotoes ? Cor.acento : Cor.fraco)
                }
                BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { Redondo(icone: "power", tecla: "POWER", tinta: Cor.vermelho, tam: 44).opacity(aprendida("POWER") ? 1 : 0.5) }
            } else if let a = m.atual, a.pronto {
                Menu {
                    Picker("Disposição do controle", selection: Binding(get: { m.disposicao ?? "" }, set: { m.disposicao = $0.isEmpty ? nil : $0 })) {
                        Text("Automática (\(Modelo.disposicoes.first { $0.id == m.disposicaoAutomatica }?.nome ?? ""))").tag("")
                        ForEach(Modelo.disposicoes, id: \.id) { d in Text(d.nome).tag(d.id) }
                    }
                    EscolhaVisual()
                } label: {
                    Image(systemName: "square.grid.2x2").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 44)
                }.buttonStyle(.plain).foregroundStyle(Cor.fraco).accessibilityLabel("Disposição e visual do controle")
                Button { verExtras = true } label: {
                    Image(systemName: m.anexo(de: a)?.itens.isEmpty == false ? "square.grid.3x3.square.fill" : "plus.square.on.square").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 44)
                }.buttonStyle(.plain).foregroundStyle(Cor.fraco).accessibilityLabel("Meus botões")
                Button { m.tecladoAtivo.toggle(); focoTeclado = m.tecladoAtivo } label: {
                    Group {
                        if painelBaixo && duasLinhas { Image(systemName: "keyboard") } // estreito: só o ícone, aceso ou apagado
                        else { Label(m.tecladoAtivo ? "Ativado" : "Desativado", systemImage: "keyboard").lineLimit(1) }
                    }
                        .font(.footnote.bold()).accessibilityLabel(m.tecladoAtivo ? "Teclado ativado" : "Teclado desativado")
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(m.tecladoAtivo ? Cor.acento.opacity(0.2) : Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(m.tecladoAtivo ? Cor.acento : Color.white.opacity(0.2)))
                }.buttonStyle(.plain).foregroundStyle(m.tecladoAtivo ? Cor.acento : Cor.fraco)
                if a.texto == true {
                    Button { digitando.toggle(); focoTexto = digitando; if !digitando { texto = "" } } label: {
                        Redondo(icone: "keyboard", tinta: digitando ? Cor.acento : nil, tam: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Teclado")
                }
                BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { Redondo(icone: "power", tecla: "POWER", tinta: Cor.vermelho, tam: 44) }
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
        if a.appleTv { apple(a) } else {
        switch m.disposicaoAtual {
        case "classico": classico(a)
        case "jogo": jogo(a)
        default: toque(a)
        }
        }
    }

    // Apple TV: a cara do Siri Remote. A superfície (ou, nas disposições Botões e Videogame, o anel de setas) e as duas
    // colunas do controle original; embaixo, a mídia e o que o Siri Remote faz com gestos (Central de Controle).
    @ViewBuilder private func apple(_ a: Aparelho) -> some View {
        #if targetEnvironment(macCatalyst)
        let deitado = alturaClasse == .compact
        #else
        let deitado = alturaClasse == .compact || (painel?.expandido == false && painel?.alto == false)
        #endif
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            let anel = m.disposicaoAtual != "toque"
            if deitado {
                HStack(spacing: 14) {
                    if anel { dpad(max: 260) } else { superficie(a) }
                    colunasApple(alto: true).frame(maxWidth: 220)
                }
            } else {
                if anel { dpad(max: Self.dpadMax) } else { superficie(a) }
                colunasApple(alto: false).frame(maxWidth: 300)
            }
            HStack(spacing: visual.vao) {
                tecla("PREV", "backward.end"); tecla("REWIND", "gobackward.10"); tecla("FORWARD", "goforward.10"); tecla("NEXT", "forward.end")
                tecla("CONTROL_CENTER", "switch.2")
            }
            listaApps(a, deitado: deitado)
        }
    }
    private func colunasApple(alto: Bool) -> some View {
        HStack(spacing: visual.vao) {
            VStack(spacing: visual.vao) { tecla("BACK", "chevron.left", alto: alto); tecla("PLAY_PAUSE", "playpause", alto: alto); tecla("APPS", "square.on.square", alto: alto) }
            VStack(spacing: visual.vao) { tecla("HOME", "tv", alto: alto); tecla("VOL_UP", "speaker.plus", alto: alto); tecla("VOL_DOWN", "speaker.minus", alto: alto) }
        }
    }

    // Botões: direcional redondo e uma grade de botões (deitado: o direcional à esquerda, a grade à direita)
    // (no painel embutido em pé também lado a lado: sobra pouca altura e o direcional ficaria pequeno)
    @ViewBuilder private func classico(_ a: Aparelho) -> some View {
        #if targetEnvironment(macCatalyst)
        let deitado = alturaClasse == .compact // o painel do Mac é alto e estreito
        #else
        let deitado = alturaClasse == .compact || (painel?.expandido == false && painel?.alto == false)
        #endif
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            if deitado {
                HStack(spacing: 16) { dpad(max: 260); grade(baixo: true) }
            } else {
                dpad(max: Self.dpadMax)
                grade(baixo: false)
            }
            botaoMouse(a)
            listaApps(a, deitado: deitado)
        }
    }
    #if targetEnvironment(macCatalyst)
    private static let dpadMax: CGFloat = 420 // cresce com a janela
    #else
    private static let dpadMax: CGFloat = 250
    #endif
    /// Ao lado da imagem: liga e desliga o mouse deste aparelho sobre a imagem da TV
    @ViewBuilder private func botaoMouse(_ a: Aparelho) -> some View {
        if daImagem, a.mouse == true, UIDevice.current.userInterfaceIdiom != .phone {
            Button { m.mouseNaImagem.toggle() } label: {
                Label(m.mouseNaImagem ? "Mouse ligado na imagem da TV" : "Mouse desligado na imagem da TV", systemImage: "cursorarrow")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                    .vidro(RoundedRectangle(cornerRadius: 16), borda: m.mouseNaImagem ? Color.cyan.opacity(0.6) : nil)
            }.buttonStyle(EstiloVidro())
        }
    }
    private func grade(baixo: Bool) -> some View {
        VStack(spacing: visual.vao) {
            HStack(spacing: visual.vao) { tecla("BACK", "arrow.uturn.backward", alto: baixo); tecla("HOME", "house", alto: baixo); tecla("MENU", "line.3.horizontal", alto: baixo) }
            HStack(spacing: visual.vao) { tecla("VOL_DOWN", "speaker.minus", alto: baixo); tecla("MUTE", "speaker.slash", alto: baixo); tecla("VOL_UP", "speaker.plus", alto: baixo) }
            HStack(spacing: visual.vao) { tecla("CH_DOWN", "", texto: "CH−", alto: baixo); tecla("PLAY_PAUSE", "playpause", alto: baixo); tecla("CH_UP", "", texto: "CH+", alto: baixo) }
            HStack(spacing: visual.vao) { tecla("REWIND", "backward", alto: baixo); tecla("INPUT", "tv", alto: baixo); tecla("FORWARD", "forward", alto: baixo) }
            HStack(spacing: visual.vao) { tecla("SETTINGS", "gearshape", texto: "Configurações", alto: baixo) }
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
                        HStack(spacing: visual.vao) { tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("MENU", "line.3.horizontal") }
                    }
                    VStack(spacing: 8) {
                        HStack(spacing: visual.vao) { tecla("VOL_UP", "speaker.plus", alto: true); tecla("CH_UP", "", texto: "CH+", alto: true); tecla("PLAY_PAUSE", "playpause", alto: true) }
                        HStack(spacing: visual.vao) { tecla("MUTE", "speaker.slash", alto: true); tecla("REWIND", "backward", alto: true); tecla("FORWARD", "forward", alto: true) }
                        HStack(spacing: visual.vao) { tecla("VOL_DOWN", "speaker.minus", alto: true); tecla("CH_DOWN", "", texto: "CH−", alto: true); tecla("INPUT", "tv", alto: true) }
                        HStack(spacing: visual.vao) { tecla("SETTINGS", "gearshape", texto: "Configurações", alto: true) }
                    }
                }
            } else {
                HStack(spacing: visual.vao) {
                    VStack(spacing: visual.vao) { tecla("BACK", "arrow.uturn.backward", alto: true); tecla("HOME", "house", alto: true); tecla("MENU", "line.3.horizontal", alto: true) }.frame(width: 56)
                    dpad(max: 260)
                    VStack(spacing: visual.vao) { tecla("VOL_UP", "speaker.plus", alto: true); tecla("MUTE", "speaker.slash", alto: true); tecla("VOL_DOWN", "speaker.minus", alto: true) }.frame(width: 56)
                }.frame(maxHeight: 280)
                HStack(spacing: visual.vao) { tecla("CH_DOWN", "", texto: "CH−"); tecla("CH_UP", "", texto: "CH+"); tecla("REWIND", "backward"); tecla("PLAY_PAUSE", "playpause"); tecla("FORWARD", "forward") }
                HStack(spacing: visual.vao) { tecla("INPUT", "tv"); tecla("SETTINGS", "gearshape") }
            }
            botaoMouse(a)
            listaApps(a, deitado: deitado)
        }
    }
    // Direcional redondo: as quatro setas (repetem segurando) e o OK no meio
    private func dpad(max: CGFloat) -> some View {
        GeometryReader { g in
            let t = min(g.size.width, g.size.height)
            ZStack {
                Color.clear.vidro(Circle())
                VStack(spacing: 0) {
                    seta("UP", "chevron.up", t)
                    HStack(spacing: 0) {
                        seta("LEFT", "chevron.left", t)
                        BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                            Text("OK").font(.system(size: t * 0.09, weight: .bold)).frame(width: t * 0.34, height: t * 0.34)
                                .vidro(Circle())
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
                .vidro(Circle(), semFundo: true)
                .etiquetaTecla(kbd(t))
        }
    }
    @ViewBuilder private func listaApps(_ a: Aparelho, deitado: Bool) -> some View {
        if let apps = a.apps, !apps.isEmpty {
            Group {
                if deitado {
                    // pouca altura: uma linha só, com quantos couberem
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array(stride(from: min(apps.count, 12), through: 1, by: -1)), id: \.self) { n in
                            HStack(spacing: visual.vao) { atalhos(apps, n, deitado: true) }
                        }
                    }
                } else {
                    FluxoApps(vao: visual.vao) { atalhos(apps, apps.count > 9 ? 8 : apps.count, deitado: false) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .sheet(isPresented: $verApps) { TodosOsApps(apps: apps) { m.abrir($0) }.folha() }
        }
    }
    /// Os primeiros apps e, se sobrar algum, o botão que mostra todos
    @ViewBuilder private func atalhos(_ apps: [Aparelho.App], _ n: Int, deitado: Bool) -> some View {
        ForEach(apps.prefix(n), id: \.pacote) { app in
            Button { m.abrir(app.pacote) } label: { rotuloApp(app.nome, deitado: deitado) }.buttonStyle(EstiloVidro())
        }
        if n < apps.count {
            Button { verApps = true } label: { rotuloApp("Mais \(apps.count - n)", deitado: deitado).foregroundStyle(Color.cyan) }
                .buttonStyle(EstiloVidro()).accessibilityLabel("Mostrar todos os apps")
        }
    }
    private func rotuloApp(_ t: String, deitado: Bool) -> some View {
        Text(t).font(.subheadline.bold()).lineLimit(1).padding(.horizontal, 14).padding(.vertical, deitado ? 8 : 11)
            .vidro(RoundedRectangle(cornerRadius: 14))
    }

    // Toque: a superfície de deslizar com o volume ao lado
    @ViewBuilder private func toque(_ a: Aparelho) -> some View {
        let deitado = alturaClasse == .compact
        VStack(spacing: deitado ? 8 : 12) {
            if digitando { caixaTexto }
            HStack(spacing: visual.vao) {
                superficie(a)
                VStack(spacing: 8) {
                    tecla("VOL_UP", "speaker.plus", alto: true); tecla("MUTE", "speaker.slash", alto: true); tecla("VOL_DOWN", "speaker.minus", alto: true)
                }.frame(width: 56)
                if deitado {
                    VStack(spacing: visual.vao) { tecla("BACK", "arrow.uturn.backward", alto: true); tecla("HOME", "house", alto: true); tecla("MENU", "line.3.horizontal", alto: true); tecla("PLAY_PAUSE", "playpause", alto: true) }.frame(width: 56)
                }
            }
            if !deitado {
                HStack(spacing: visual.vao) { tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("MENU", "line.3.horizontal"); tecla("PLAY_PAUSE", "playpause") }
            }
            HStack(spacing: visual.vao) {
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
            Color.clear.vidro(RoundedRectangle(cornerRadius: 28), borda: mouse ? Color.cyan.opacity(0.45) : nil)
            SuperficieToque(mouse: mouse, aoSeta: { m.tecla($0) }, aoMouse: { dx, dy in m.rato(dx: dx, dy: dy) }, aoPonto: { x, y in m.rato(x: x, y: y) },
                            aoBotao: { m.vibrar(); m.rato(botao: $0) }, aoRolar: { passo in if mouse { m.rato(roda: passo) } else { m.tecla(passo > 0 ? "UP" : "DOWN") } })
                .clipShape(RoundedRectangle(cornerRadius: 28))
            VStack(spacing: 6) {
                if a.mouse == true {
                    HStack(spacing: 0) {
                        modo("Setas", "hand.point.up", ativo: !mouse) { m.modoMouse = false }
                        modo("Mouse", "cursorarrow", ativo: mouse) { m.modoMouse = true }
                    }.padding(2).background(.black.opacity(0.3), in: Capsule())
                }
                Spacer()
                Text(mouse ? dicaMouse : "Deslize: move a seleção\nToque: OK · dois dedos: rolar")
                    .font(.caption).foregroundStyle(Cor.fraco).multilineTextAlignment(.center).allowsHitTesting(false)
                Spacer()
            }.padding(.top, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: .infinity)
    }
    private var dicaMouse: String {
        #if targetEnvironment(macCatalyst)
        "Passe o mouse aqui: a seta anda na TV\nClique: clicar · dois dedos: rolar" + (painel?.expandido == false ? "\nOu clique direto na imagem da TV" : "")
        #else
        "Deslize: move a seta\nToque: clique · dois dedos: rolar\nSegure e arraste: arrastar"
        #endif
    }
    private func modo(_ t: String, _ i: String, ativo: Bool, acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            Label(t, systemImage: i).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                .background(ativo ? Color.white.opacity(0.18) : Color.clear, in: Capsule())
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
            Text(m.atual?.appleTv == true ? "Abra antes um campo de texto na Apple TV." : "Acentos saem sem o acento. Enter confirma na TV.").font(.caption).foregroundStyle(Cor.fraco)
        }
    }

    /// Atalhos do teclado físico para o controle infravermelho (os mesmos do Calivix no Mac e no Windows).
    static let atalhosIr: [String: String] = [
        "+": "VOL_UP", "=": "VOL_UP", "-": "VOL_DOWN", "m": "MUTE", "]": "CH_UP", "[": "CH_DOWN", "g": "GUIDE", "i": "INFO", "n": "MENU",
        "s": "EXIT", "x": "EXIT", "l": "LAST", "p": "POWER", " ": "PLAY_PAUSE", ",": "REWIND", ".": "FORWARD",
        "r": "RED", "v": "GREEN", "a": "YELLOW", "z": "BLUE",
    ]
    /// Com a imagem aberta no app, o Esc é sempre do app (fecha a transmissão), com o painel aberto ou fechado: o Voltar
    /// do aparelho é o Tab, que existe em todo teclado (as capas-teclado do iPad não têm Esc).
    private func escFechaVideo(_ k: TeclaFisica) -> Bool { daImagem && k.tecla == .escape }
    private func teclaFisicaIr(_ k: TeclaFisica) -> Bool {
        guard m.tecladoAtivo, !k.modificadores.contains(.command), !k.modificadores.contains(.control), !k.modificadores.contains(.option) else { return false }
        let mapa: [KeyEquivalent: String] = [.upArrow: "UP", .downArrow: "DOWN", .leftArrow: "LEFT", .rightArrow: "RIGHT",
                                             .return: "OK", .escape: "BACK", .delete: "BACK", .pageUp: "CH_UP", .pageDown: "CH_DOWN", .tab: "BACK"]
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
                                             .return: "OK", .tab: "BACK", .escape: "BACK", .delete: "DEL", .home: "HOME", .pageUp: "CH_UP", .pageDown: "CH_DOWN"]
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
            .vidro(RoundedRectangle(cornerRadius: visual.canto), tecla: t)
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
                if a.layout == "tv-lg" || a.layout == "tv" { teclasLg } else { teclasReceptor }
                extras(a)
                if UIDevice.current.userInterfaceIdiom == .pad || m.tecladoFisico {
                    // discreto: só interessa a quem tem teclado ligado no iPad
                    Button { verAtalhos = true } label: { Label("Atalhos do teclado", systemImage: "keyboard").font(.caption) }
                        .foregroundStyle(Cor.fraco).padding(.top, 4)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .sheet(isPresented: $verAtalhos) { AtalhosIrView().folha() }
        .sheet(item: Binding(get: { m.teclaEditada.map(TeclaEditada.init) }, set: { m.teclaEditada = $0?.id })) { e in
            EditarTeclaView(tecla: e.id, padrao: Self.rotulosIr[e.id] ?? e.id).environmentObject(m).folha()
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
                    HStack(spacing: visual.vao) { teclaIr("VOL_UP", "speaker.plus"); teclaIr("CH_UP", "", texto: "CH+") }
                    HStack(spacing: visual.vao) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("CH_DOWN", "", texto: "CH−") }
                    HStack(spacing: visual.vao) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("MENU", "line.3.horizontal") }
                }
            }
            HStack(spacing: visual.vao) { teclaIr("GUIDE", "", texto: "Guia"); teclaIr("INFO", "", texto: "Info"); teclaIr("MUTE", "speaker.slash") }
        } else {
            dpadIr.frame(maxWidth: 230)
            HStack(spacing: visual.vao) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("MENU", "line.3.horizontal"); teclaIr("GUIDE", "", texto: "Guia") }
            HStack(spacing: visual.vao) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("MUTE", "speaker.slash"); teclaIr("VOL_UP", "speaker.plus") }
            HStack(spacing: visual.vao) { teclaIr("CH_DOWN", "", texto: "CH−"); teclaIr("INFO", "", texto: "Info"); teclaIr("CH_UP", "", texto: "CH+") }
        }
        ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { l in
            HStack(spacing: visual.vao) { ForEach(l, id: \.self) { n in teclaIr("NUM_\(n)", "", texto: "\(n)") } }
        }
        HStack(spacing: visual.vao) { teclaIr("LAST", "arrow.counterclockwise"); teclaIr("NUM_0", "", texto: "0"); teclaIr("EXIT", "", texto: "Sair") }
        HStack(spacing: visual.vao) {
            teclaIr("RED", "", cor: .red); teclaIr("GREEN", "", cor: .green); teclaIr("YELLOW", "", cor: .yellow); teclaIr("BLUE", "", cor: .blue)
        }
        HStack(spacing: visual.vao) { teclaIr("REWIND", "backward"); teclaIr("PLAY_PAUSE", "playpause"); teclaIr("FORWARD", "forward") }
    }
    // 2.0.45: o controle da TV LG (OLED CX e as da mesma linha), na ordem do controle original
    @ViewBuilder private var teclasLg: some View {
        HStack(spacing: visual.vao) { teclaIr("INPUT", "", texto: "Entradas"); teclaIr("SETTINGS", "gearshape") }
        ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { l in
            HStack(spacing: visual.vao) { ForEach(l, id: \.self) { n in teclaIr("NUM_\(n)", "", texto: "\(n)") } }
        }
        HStack(spacing: visual.vao) { teclaIr("LIST", "", texto: "Lista"); teclaIr("NUM_0", "", texto: "0"); teclaIr("GUIDE", "", texto: "Guia") }
        HStack(spacing: visual.vao) { teclaIr("VOL_UP", "speaker.plus"); teclaIr("HOME", "house"); teclaIr("CH_UP", "", texto: "CH+") }
        HStack(spacing: visual.vao) { teclaIr("VOL_DOWN", "speaker.minus"); teclaIr("MUTE", "speaker.slash"); teclaIr("CH_DOWN", "", texto: "CH−") }
        dpadIr.frame(maxWidth: 230)
        HStack(spacing: visual.vao) { teclaIr("BACK", "arrow.uturn.backward"); teclaIr("EXIT", "", texto: "Sair") }
        HStack(spacing: visual.vao) {
            teclaIr("RED", "", cor: .red); teclaIr("GREEN", "", cor: .green); teclaIr("YELLOW", "", cor: .yellow); teclaIr("BLUE", "", cor: .blue)
        }
        HStack(spacing: visual.vao) { teclaIr("NETFLIX", "", texto: "Netflix"); teclaIr("PRIME", "", texto: "Prime Video") }
        HStack(spacing: visual.vao) { teclaIr("REWIND", "backward"); teclaIr("PLAY", "play"); teclaIr("PAUSE", "pause"); teclaIr("STOP", "stop"); teclaIr("FORWARD", "forward") }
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
                Color.clear.vidro(Circle())
                VStack(spacing: 0) {
                    setaIr("UP", "chevron.up", t)
                    HStack(spacing: 0) {
                        setaIr("LEFT", "chevron.left", t)
                        BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                            Group {
                                if let s = IconesTecla.simbolo(rotulo("OK")?.icone) { Image(systemName: s).font(.system(size: t * 0.09, weight: .bold)) }
                                else { Text(rotulo("OK")?.texto ?? "OK").font(.system(size: t * 0.09, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5) }
                            }.frame(width: t * 0.34, height: t * 0.34)
                                .vidro(Circle(), borda: m.aprendendo == "OK" ? Cor.acento : nil, tracejada: !aprendida("OK"))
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
                .vidro(Circle(), borda: nil, semFundo: true)
                .opacity(aprendida(t) || m.aprendendo == t ? 1 : 0.5)
                .overlay { if m.aprendendo == t { Circle().stroke(Cor.acento, lineWidth: 2) } }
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
            .vidro(RoundedRectangle(cornerRadius: cor == nil ? visual.canto : 15), tecla: t, tinta: cor, borda: agora ? Cor.acento : nil, tracejada: !ok)
            .etiquetaTecla(kbd(t, ir: true))
            .opacity(ok || agora ? 1 : 0.55)
        }
    }

    private func aviso(_ t: String, _ d: String, botao: String = "Continuar", acao: (() -> Void)? = nil) -> some View {
        VStack(spacing: 10) {
            Text(t).font(.headline)
            Text(d).font(.subheadline).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
            if let acao { Button(botao, action: acao).buttonStyle(.bordered).padding(.top, 6) }
        }.padding(30)
    }
}

extension View {
    /// Janela por cima do controle: no iPhone e no iPad sobe pela metade; no Mac tem tamanho de página (sem isto
    /// ela abria do tamanho do conteúdo, estreita e sem botão para fechar).
    @ViewBuilder func folha() -> some View {
        #if targetEnvironment(macCatalyst)
        if #available(macCatalyst 18.0, *) { presentationSizing(.page) } else { frame(minWidth: 520, minHeight: 640) }
        #else
        presentationDetents([.medium, .large])
        #endif
    }
}

// ---------- Meus botões (a janela) ----------
struct MeusBotoesView: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let aparelho: Aparelho
    @State private var criando = false
    var body: some View {
        NavigationStack {
            Group {
                if let s = m.anexo(de: aparelho) {
                    ScrollView { SuperView(sup: s, anexo: true).padding(20).frame(maxWidth: .infinity) }
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "square.grid.3x3.square").font(.system(size: 44)).foregroundStyle(Cor.acento)
                        Text("Seus atalhos para \(aparelho.nome)").font(.title3.bold()).multilineTextAlignment(.center)
                        Text("Botões só seus: uma tecla que falta no controle, um canal com vários comandos ou um app, com a cor e a figura que você quiser.")
                            .font(.subheadline).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                        Button {
                            criando = true
                            Task { _ = await m.criarAnexo(aparelho); criando = false }
                        } label: { Label("Adicionar botões", systemImage: "plus").font(.headline).padding(.horizontal, 10).padding(.vertical, 4) }
                            .buttonStyle(.borderedProminent).disabled(criando).padding(.top, 6)
                    }
                    .frame(maxWidth: 380).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Cor.fundo.ignoresSafeArea())
            .overlay(alignment: .bottom) { if let t = m.aviso { Text(t).font(.footnote).padding(12).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 12)).padding().onTapGesture { m.aviso = nil } } }
            .navigationTitle("Botões de \(aparelho.nome)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() }.fontWeight(.semibold).foregroundStyle(Cor.acento) } }
        }
        .tint(Cor.acento)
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
    @State private var appleTvs: [Api.AppleTvAchada]?
    @State private var nomeApple = "Apple TV"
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
                Section { EscolhaVisual() } footer: { Text("O desenho dos botões e a luz de cada toque, neste aparelho e no Apple Watch.") }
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
                    DisclosureGroup("Adicionar Apple TV") {
                        Text("A Apple TV precisa estar ligada e na rede de casa. Ela mostra 4 números na tela para confirmar.").font(.footnote).foregroundStyle(Cor.fraco)
                        TextField("Nome no controle", text: $nomeApple)
                        Button(procurando ? "Procurando…" : "Procurar Apple TV") { procurarApple() }.disabled(procurando)
                        if let l = appleTvs {
                            if l.isEmpty { Text("Nenhuma Apple TV respondeu. Ela está ligada e na mesma rede do servidor?").font(.footnote).foregroundStyle(Cor.fraco) }
                            ForEach(l) { x in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(x.nome)
                                        Text([x.modelo, x.ip, x.usadoPor.map { "já adicionada como \($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Cor.fraco)
                                    }
                                    Spacer()
                                    if x.usadoPor == nil { Button("Adicionar") { adicionarApple(x) }.buttonStyle(.bordered).font(.footnote).disabled(ocupado || nomeApple.trimmingCharacters(in: .whitespaces).isEmpty) }
                                }
                            }
                        }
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { fechar() }.fontWeight(.semibold).foregroundStyle(Cor.acento) } }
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
                TextField(pareandoApple ? "1234" : "A1B2C3", text: $codigo).keyboardType(pareandoApple ? .numberPad : .default).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Confirmar") { confirmar() }
                Button("Cancelar", role: .cancel) { pareando = nil }
            } message: { Text(pareandoApple ? "Digite os 4 números que apareceram na tela da Apple TV (valem por pouco tempo). Se não apareceram, veja se o AirPlay dela está com senha (Ajustes › AirPlay e Apple Home): com senha, eles não aparecem." : "Digite o código de 6 caracteres que apareceu na tela da TV.") }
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
            if a.pareavel {
                Button(a.pronto ? "Parear de novo" : "Parear") { parear(a) }.buttonStyle(.bordered).font(.footnote).disabled(ocupado)
            }
            if a.pronto {
                Button("Controlar") { m.usar(a); fechar() }.buttonStyle(.borderedProminent).font(.footnote)
            }
        }
        #if targetEnvironment(macCatalyst)
        .padding(.vertical, 6) // no Mac a linha da lista não dá respiro nenhum
        #endif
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
    static let modelosIr = [("receptor", "Receptor de TV a cabo"), ("tv-lg", "TV LG (OLED, NanoCell, UHD)"), ("tv", "TV de outra marca")]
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
    private var pareandoApple: Bool { m.aparelhos.first { $0.id == pareando }?.appleTv == true }
    private func procurarApple() {
        procurando = true
        Task {
            do { appleTvs = try await Api.shared.procurarAppleTv() } catch { erro = error.localizedDescription }
            procurando = false
        }
    }
    /// Adiciona e já pede os 4 números na tela dela
    private func adicionarApple(_ x: Api.AppleTvAchada) {
        ocupado = true
        Task {
            do {
                let a = try await Api.shared.adicionar(["metodo": "apple", "nome": nomeApple.trimmingCharacters(in: .whitespaces), "ip": x.ip], espera: 15)
                appleTvs = nil
                await m.atualizar(); parear(a)
            } catch { erro = error.localizedDescription; ocupado = false }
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
/// No Mac o mouse não precisa ser arrastado: a superfície vale pela tela da TV, e a seta dela vai para o mesmo ponto
/// em que o ponteiro está aqui; clicar clica, segurar e arrastar arrasta.
struct SuperficieToque: UIViewRepresentable {
    var mouse: Bool
    var aoSeta: (String) -> Void
    var aoMouse: (Double, Double) -> Void
    var aoPonto: (Double, Double) -> Void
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
        #if targetEnvironment(macCatalyst)
        let rolar = UIPanGestureRecognizer(target: c, action: #selector(Coord.dois(_:))); rolar.allowedScrollTypesMask = .all; rolar.allowedTouchTypes = []
        let passa = UIHoverGestureRecognizer(target: c, action: #selector(Coord.passa(_:)))
        [rolar, passa].forEach { v.addGestureRecognizer($0) }
        #endif
        [um, dois, tap, segura].forEach { v.addGestureRecognizer($0) }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.dono = self }

    final class Coord: NSObject {
        var dono: SuperficieToque?
        private let passo: CGFloat = 34
        private var ancora = CGPoint.zero, ultimo = CGPoint.zero, rola: CGFloat = 0, arrastando = false
        #if targetEnvironment(macCatalyst)
        /// o ponto da superfície → o ponto da tela da TV (com uma folga nas bordas, para alcançar os cantos)
        private func ponto(_ g: UIGestureRecognizer) {
            guard let d = dono, let v = g.view, v.bounds.width > 40, v.bounds.height > 40 else { return }
            let r = v.bounds.insetBy(dx: 12, dy: 12), p = g.location(in: v)
            d.aoPonto(Double(max(0, min(1, (p.x - r.minX) / r.width))), Double(max(0, min(1, (p.y - r.minY) / r.height))))
        }
        @objc func passa(_ g: UIHoverGestureRecognizer) { if dono?.mouse == true, g.state == .began || g.state == .changed { ponto(g) } }
        #endif
        @objc func um(_ g: UIPanGestureRecognizer) {
            guard let d = dono, let v = g.view else { return }
            #if targetEnvironment(macCatalyst)
            if d.mouse { // arrastar com o botão apertado
                switch g.state {
                case .began: arrastando = true; d.aoBotao("apertar")
                case .changed: ponto(g)
                default: if arrastando { arrastando = false; d.aoBotao("soltar") }
                }
                return
            }
            #endif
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
            #if targetEnvironment(macCatalyst)
            if d.mouse { return } // no Mac quem segura é o arrasto
            #endif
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

// ---------- mouse do Mac e do iPad sobre a imagem da TV ----------
/// Liga a camada da imagem (No Ar e Na Mão) ao controle dela, aberto ou fechado. `modelo` só existe se o aparelho aceita mouse.
final class MouseNaImagem: ObservableObject {
    static let shared = MouseNaImagem()
    @Published var modelo: Modelo?
}
/// Uma camada transparente sobre a imagem da TV: o clique vira um toque naquele ponto da tela da TV; arrastar e rolar vão
/// junto e o botão direito é o Voltar. A única seta é a deste aparelho: a do Android some. No iPad, o dedo continua
/// mostrando e escondendo os botões (aoDedo) e a pinça continua sendo o encaixe da imagem (aoPinca).
public struct CamadaMouse: View {
    @ObservedObject private var liga = MouseNaImagem.shared
    let imagem: CGSize
    let preencher: Bool
    let aoMexer: () -> Void, aoDedo: () -> Void, aoPinca: (Bool) -> Void
    /// Altura de faixa preta em que os botões do vídeo cabem sem cobrir a imagem
    public static let faixaDosBotoes: CGFloat = 72
    /// imagem: o tamanho do vídeo, para saber onde ficam as faixas pretas
    public init(imagem: CGSize, preencher: Bool, aoMexer: @escaping () -> Void, aoDedo: @escaping () -> Void, aoPinca: @escaping (Bool) -> Void) {
        self.imagem = imagem; self.preencher = preencher; self.aoMexer = aoMexer; self.aoDedo = aoDedo; self.aoPinca = aoPinca
    }
    public var body: some View {
        if let m = liga.modelo { VistaDoMouse(m: m, imagem: imagem, preencher: preencher, aoMexer: aoMexer, aoDedo: aoDedo, aoPinca: aoPinca) }
    }
}
private struct VistaDoMouse: UIViewRepresentable {
    let m: Modelo
    let imagem: CGSize
    let preencher: Bool
    let aoMexer: () -> Void, aoDedo: () -> Void, aoPinca: (Bool) -> Void
    func makeUIView(context: Context) -> Vista { Vista() }
    func updateUIView(_ v: Vista, context: Context) { v.dono = self }

    final class Vista: UIView, UIContextMenuInteractionDelegate {
        func contextMenuInteraction(_ i: UIContextMenuInteraction, configurationForMenuAtLocation p: CGPoint) -> UIContextMenuConfiguration? {
            voltar(); return nil // nenhum menu
        }
        var dono: VistaDoMouse?
        private var dedo: UITouch?, rola: CGFloat = 0, ultimaRola: CGFloat = 0
        init() {
            super.init(frame: .zero)
            addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(passou(_:))))
            let r = UIPanGestureRecognizer(target: self, action: #selector(rolou(_:)))
            r.allowedScrollTypesMask = .all; r.allowedTouchTypes = []
            addGestureRecognizer(r)
            // botão direito (ou clique com dois dedos no trackpad) = Voltar. O Mac só o entrega a quem abre menu.
            #if targetEnvironment(macCatalyst)
            addInteraction(UIContextMenuInteraction(delegate: self))
            #else
            let v = UITapGestureRecognizer(target: self, action: #selector(voltar)); v.buttonMaskRequired = .secondary
            v.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
            addGestureRecognizer(v)
            let dedo = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            let t = UITapGestureRecognizer(target: self, action: #selector(tocou)); t.allowedTouchTypes = dedo
            let p = UIPinchGestureRecognizer(target: self, action: #selector(pincou(_:))); p.allowedTouchTypes = dedo
            addGestureRecognizer(t); addGestureRecognizer(p)
            #endif
        }
        @objc private func voltar() { dono?.m.tecla("BACK") }
        #if targetEnvironment(macCatalyst)
        private func doMouse(_ t: UITouch) -> Bool { true }
        #else
        private func doMouse(_ t: UITouch) -> Bool { t.type == .indirectPointer }
        @objc private func tocou() { dono?.aoDedo() }
        @objc private func pincou(_ g: UIPinchGestureRecognizer) { if g.state == .ended { dono?.aoPinca(g.scale > 1) } }
        #endif
        /// A seta do Android (ligada pela superfície do controle) some: só vale a deste aparelho
        private func semSeta() { if let m = dono?.m, m.setaNaTv { m.rato(fim: true) } }
        required init?(coder: NSCoder) { fatalError() }
        /// o ponto da tela → a fração da imagem da TV; nil nas faixas pretas (com `preso`, encosta na borda)
        private func fracao(_ p: CGPoint, preso: Bool) -> (Double, Double)? {
            guard let d = dono, d.imagem.width > 0, d.imagem.height > 0, bounds.width > 0, bounds.height > 0 else { return nil }
            let a = bounds.width / d.imagem.width, b = bounds.height / d.imagem.height, k = d.preencher ? max(a, b) : min(a, b)
            let w = d.imagem.width * k, h = d.imagem.height * k
            let x = (p.x - (bounds.width - w) / 2) / w, y = (p.y - (bounds.height - h) / 2) / h
            if !preso, x < 0 || x > 1 || y < 0 || y > 1 { return nil }
            return (Double(max(0, min(1, x))), Double(max(0, min(1, y))))
        }
        private func mandar(_ tipo: String, _ p: CGPoint, preso: Bool = true, roda: Double = 0) -> Bool {
            guard let f = fracao(p, preso: preso) else { return false }
            dono?.m.tocarTela(tipo, x: f.0, y: f.1, roda: roda); return true
        }
        override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) {
            guard dedo == nil, let t = ts.first, doMouse(t) else { return }
            semSeta()
            if e?.buttonMask.contains(.secondary) == true { return } // o Voltar sai em voltar()
            if mandar("baixo", t.location(in: self), preso: false) { dedo = t }
        }
        override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) { if let t = dedo, ts.contains(t) { _ = mandar("mover", t.location(in: self)) } }
        override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { if let t = dedo, ts.contains(t) { dedo = nil; _ = mandar("cima", t.location(in: self)) } }
        override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { touchesEnded(ts, with: e) }
        /// Os botões do vídeo aparecem quando o mouse mexe; se não há faixa preta para eles, só com o mouse encostado em
        /// cima ou embaixo, para não cobrirem o que se quer clicar na TV.
        @objc private func passou(_ g: UIHoverGestureRecognizer) {
            guard g.state == .began || g.state == .changed, let d = dono, d.imagem.width > 0 else { return }
            semSeta()
            let faixa = (bounds.height - bounds.width * d.imagem.height / d.imagem.width) / 2, y = g.location(in: self).y
            if faixa >= CamadaMouse.faixaDosBotoes || y < 16 || y > bounds.height - 16 { d.aoMexer() }
        }
        @objc private func rolou(_ g: UIPanGestureRecognizer) {
            if g.state == .began { rola = 0; ultimaRola = 0 }
            guard g.state == .changed else { return }
            let y = g.translation(in: self).y
            rola += y - ultimaRola; ultimaRola = y
            let n = (rola / 50).rounded(.towardZero)
            if n != 0 { rola -= n * 50; _ = mandar("rolar", g.location(in: self), preso: false, roda: Double(n)) }
        }
    }
}

/// Atalhos do teclado físico (iPad com teclado) para o controle infravermelho: os mesmos do Calivix no Mac e no Windows.
struct AtalhosIrView: View {
    @Environment(\.dismiss) private var fechar
    static let lista: [(String, String)] = [
        ("Setas, Enter", "Setas, OK"), ("Tab ou Apagar", "Voltar"), ("0 a 9", "Números"), ("] e [ (ou Page Up e Page Down)", "Canal + e −"),
        ("+ ou =, − e M", "Volume +, Volume − e Mudo"), ("G", "Guia"), ("I", "Info"), ("N", "Menu"), ("S ou X", "Sair"), ("L", "Canal anterior"),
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
