// Calivix Remote no Apple Watch: o mesmo controle do iPhone, feito para o pulso.
// Tela principal: direcional (Botões/Videogame) ou superfície de deslizar (Toque); a coroa é o volume
// (no modo Mouse, a roda). Embaixo: Voltar, Início e "Mais" (todas as teclas, teclado, apps e a disposição).
// O acesso ao servidor vem do iPhone pela Ponte; dá para entrar direto no relógio também.
import SwiftUI
import WatchKit

@main
struct CalivixRelogioApp: App {
    @StateObject private var m = Modelo()
    @Environment(\.scenePhase) private var fase
    var body: some Scene {
        WindowGroup {
            Group { if m.entrou { PrincipalRelogio() } else { EntrarRelogio() } }
                .environmentObject(m)
                .tint(Cor.acento)
        }
        .onChange(of: fase) { _, f in
            if f == .active { if m.entrou { m.iniciar() } else { Ponte.shared.pedir() } } else if f == .background { m.parar() }
        }
    }
}

// ---------- entrar ----------
struct EntrarRelogio: View {
    @EnvironmentObject var m: Modelo
    @State private var servidor = Api.shared.servidor
    @State private var senha = ""
    @State private var erro: String?
    @State private var indo = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Calivix Remote").font(.headline)
                Text("Abra o Calivix Remote no iPhone: o relógio entra sozinho.").font(.footnote).foregroundStyle(Cor.fraco)
                Divider().padding(.vertical, 4)
                Text("Ou entre aqui:").font(.footnote).foregroundStyle(Cor.fraco)
                TextField("Servidor (100.67.135.90:8798)", text: $servidor).textContentType(.URL)
                SecureField("Senha do Calivix", text: $senha)
                if let erro { Text(erro).font(.footnote).foregroundStyle(Cor.vermelho) }
                Button(indo ? "Entrando…" : "Entrar") { entrar() }.disabled(indo || servidor.isEmpty || senha.isEmpty)
            }
        }
        .onAppear { Ponte.shared.pedir() }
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
// O nome do aparelho fica no alto; embaixo, uma fileira de botões com nome: Voltar, Início, Mais e Ligar.
// Trocar de aparelho fica em Mais › Aparelhos.
struct PrincipalRelogio: View {
    @EnvironmentObject var m: Modelo
    @State private var coroa = 0.0
    @State private var passos = 0
    var body: some View {
        NavigationStack {
            Group {
                if let s = m.situacao, !s.ligado {
                    aviso("Servidor sem controle remoto", "Atualize o Calivix no Umbrel.")
                } else if let s = m.superAtual {
                    SuperRelogio(sup: s)
                } else if let a = m.atual, a.pronto {
                    VStack(spacing: 4) {
                        controle(a).frame(maxHeight: .infinity)
                        rodape
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else if m.situacao != nil {
                    ScrollView {
                        VStack(spacing: 8) {
                            aviso("Nenhum aparelho pronto", "Escolha e pareie um aparelho.")
                            NavigationLink("Aparelhos") { AparelhosRelogio() }
                        }
                    }
                } else if let e = m.erro {
                    ScrollView { VStack(spacing: 8) { aviso("Sem conexão", e); Button("Tentar de novo") { Task { await m.atualizar() } } } }
                } else { ProgressView() }
            }
            .navigationTitle(m.superAtual?.nome ?? m.atual?.nome ?? "Calivix")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .top) {
                if let t = m.aviso {
                    Text(t).font(.caption2).padding(6).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 8))
                        .onTapGesture { m.aviso = nil }
                }
            }
        }
        .onAppear { m.iniciar() }
    }

    private var rodape: some View {
        HStack(spacing: 4) {
            BotaoTecla(repete: false, acao: { m.tecla("BACK") }) { rotulo("Voltar", "arrow.uturn.backward") }
            if m.atual?.infravermelho == true {
                BotaoTecla(repete: true, acao: { m.tecla("CH_UP") }) { rotulo("Canal +", "chevron.up") }
            } else {
                BotaoTecla(repete: false, acao: { m.tecla("HOME") }) { rotulo("Início", "house") }
            }
            NavigationLink { MaisRelogio() } label: { rotulo("Mais", "ellipsis") }.buttonStyle(.plain)
            BotaoTecla(repete: false, acao: { m.tecla("POWER") }) { rotulo("Ligar", "power", cor: Cor.vermelho) }
        }
        .padding(.horizontal, 2).padding(.bottom, 4)
    }
    private func rotulo(_ t: String, _ i: String, cor: Color = .white) -> some View {
        VStack(spacing: 1) {
            Image(systemName: i).font(.system(size: 14, weight: .semibold))
            Text(t).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 36)
        .vidro(RoundedRectangle(cornerRadius: 11), tinta: cor == .white ? nil : cor)
    }

    private var mouse: Bool { m.atual?.mouse == true && m.modoMouse && m.disposicaoAtual == "toque" }

    @ViewBuilder private func controle(_ a: Aparelho) -> some View {
        Group {
            switch m.disposicaoAtual {
            case "toque": SuperficieRelogio(mouse: mouse)
            case "jogo":
                HStack(spacing: 4) {
                    DirecionalRelogio()
                    VStack(spacing: 4) { tecla("VOL_UP", "speaker.plus"); tecla("MUTE", "speaker.slash"); tecla("VOL_DOWN", "speaker.minus") }.frame(width: 34)
                }
            default: DirecionalRelogio()
            }
        }
        // Coroa: volume (no modo Mouse, a roda do mouse); um "clique" da coroa = um passo
        .focusable()
        .digitalCrownRotation($coroa, from: -1_000_000, through: 1_000_000, by: 1, sensitivity: .medium, isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: coroa) { _, v in
            let n = Int(v.rounded())
            while passos < n { passos += 1; girou(1) }
            while passos > n { passos -= 1; girou(-1) }
        }
    }
    private func girou(_ s: Int) {
        if mouse { m.rato(roda: Double(-s)) } else { m.tecla(s > 0 ? "VOL_UP" : "VOL_DOWN") }
    }
    private func tecla(_ t: String, _ i: String) -> some View {
        BotaoTecla(repete: t.hasPrefix("VOL"), acao: { m.tecla(t) }) {
            Image(systemName: i).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
                .vidro(RoundedRectangle(cornerRadius: 11), tecla: t)
        }
    }
    private func aviso(_ t: String, _ d: String) -> some View {
        VStack(spacing: 4) {
            Text(t).font(.headline).multilineTextAlignment(.center)
            Text(d).font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
        }
    }
}

// Direcional redondo: setas (repetem segurando) e OK no meio, do tamanho da tela
struct DirecionalRelogio: View {
    @EnvironmentObject var m: Modelo
    var body: some View {
        GeometryReader { g in
            let t = min(g.size.width, g.size.height)
            ZStack {
                Color.clear.vidro(Circle())
                VStack(spacing: 0) {
                    seta("UP", "chevron.up", t)
                    HStack(spacing: 0) {
                        seta("LEFT", "chevron.left", t)
                        BotaoTecla(repete: false, acao: { m.tecla("OK") }) {
                            Text("OK").font(.system(size: t * 0.12, weight: .bold)).frame(width: t * 0.34, height: t * 0.34)
                                .vidro(Circle())
                        }
                        seta("RIGHT", "chevron.right", t)
                    }
                    seta("DOWN", "chevron.down", t)
                }
            }
            .frame(width: t, height: t).position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }
    private func seta(_ t: String, _ i: String, _ tam: CGFloat) -> some View {
        BotaoTecla(repete: true, acao: { m.tecla(t) }) {
            Image(systemName: i).font(.system(size: tam * 0.13, weight: .bold)).frame(width: tam * 0.33, height: tam * 0.33)
                .vidro(Circle(), semFundo: true)
        }
    }
}

/// Superfície de deslizar. Setas: cada trecho deslizado vira uma seta; toque = OK; segurar = OK.
/// Mouse: a seta do mouse acompanha o dedo; toque = clique; segurar e arrastar = arrastar. A coroa rola.
struct SuperficieRelogio: View {
    @EnvironmentObject var m: Modelo
    let mouse: Bool
    @State private var inicio: Date?
    @State private var ancora = CGSize.zero
    @State private var ultimo = CGSize.zero
    @State private var moveu = false
    @State private var segurando = false
    @State private var vez = 0
    private let passo: CGFloat = 22

    var body: some View {
        Color.clear.vidro(RoundedRectangle(cornerRadius: 18), borda: mouse ? Color.cyan.opacity(0.5) : nil)
            .overlay {
                Text(mouse ? "Deslize: seta\nToque: clique\nCoroa: rolar" : "Deslize: setas\nToque: OK\nCoroa: volume")
                    .font(.caption2).foregroundStyle(Cor.fraco).multilineTextAlignment(.center).allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged(mudou).onEnded(acabou))
    }
    private func mudou(_ g: DragGesture.Value) {
        let t = g.translation
        if inicio == nil {
            inicio = Date(); ancora = .zero; ultimo = .zero; moveu = false; segurando = false
            vez += 1; let esta = vez
            // segurou parado: no Mouse aperta o botão (para arrastar); nas Setas, OK
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                guard esta == vez, inicio != nil, !moveu else { return }
                segurando = true; m.vibrar()
                if mouse { m.rato(botao: "apertar") } else { m.tecla("OK") }
            }
        }
        if hypot(t.width, t.height) > 6 { moveu = true }
        guard moveu else { return }
        if mouse || segurando {
            let dx = t.width - ultimo.width, dy = t.height - ultimo.height
            ultimo = t
            let v = g.velocity, ganho = 3.0 + min(5, hypot(v.width, v.height) / 600)
            if mouse { m.rato(dx: dx * ganho, dy: dy * ganho) }
            return
        }
        let dx = t.width - ancora.width, dy = t.height - ancora.height
        guard max(abs(dx), abs(dy)) >= passo else { return }
        if abs(dx) >= abs(dy) { m.tecla(dx > 0 ? "RIGHT" : "LEFT"); ancora.width += dx > 0 ? passo : -passo; ancora.height = t.height }
        else { m.tecla(dy > 0 ? "DOWN" : "UP"); ancora.height += dy > 0 ? passo : -passo; ancora.width = t.width }
    }
    private func acabou(_ g: DragGesture.Value) {
        if segurando { if mouse { m.rato(botao: "soltar") } }
        else if !moveu { if mouse { m.vibrar(); m.rato(botao: "clique") } else { m.tecla("OK") } }
        inicio = nil; segurando = false; vez += 1
    }
}

// ---------- mais: aparelhos, todas as teclas, teclado, apps e a disposição ----------
// Em lista (a lista do relógio respeita as bordas arredondadas da tela e rola com a coroa).
struct MaisRelogio: View {
    @EnvironmentObject var m: Modelo
    @State private var texto = ""
    private let repete: Set<String> = ["VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "REWIND", "FORWARD", "DEL"]
    var body: some View {
        List {
            NavigationLink { AparelhosRelogio() } label: {
                Label { VStack(alignment: .leading) { Text("Aparelhos"); Text(m.atual?.nome ?? "Escolher").font(.caption2).foregroundStyle(Cor.fraco) } }
                    icon: { Image(systemName: "tv") }
            }
            // 2.0.44: os “Meus botões” do aparelho, como ícones (montados no iPhone, no iPad, na web ou na box)
            if let sup = m.anexo(de: m.atual), sup.itens.contains(where: \.botao) {
                Section("Meus botões") { IconesRelogio(sup: sup) }
            }
            if m.atual?.infravermelho == true {
                // Receptor por infravermelho: as teclas de um controle de TV a cabo (ensinadas no iPhone ou na web)
                Section("Teclas") {
                    linha([("CH_DOWN", "chevron.down", "Canal −"), ("LAST", "arrow.counterclockwise", "Anterior"), ("CH_UP", "chevron.up", "Canal +")])
                    linha([("VOL_DOWN", "speaker.minus", "Vol −"), ("MUTE", "speaker.slash", "Mudo"), ("VOL_UP", "speaker.plus", "Vol +")])
                    linha([("GUIDE", "list.bullet.rectangle", "Guia"), ("INFO", "info.circle", "Info"), ("MENU", "line.3.horizontal", "Menu")])
                    linha([("BACK", "arrow.uturn.backward", "Voltar"), ("EXIT", "xmark", "Sair"), ("POWER", "power", "Ligar")])
                }
                Section("Números") {
                    linha([("NUM_1", "1.circle", "1"), ("NUM_2", "2.circle", "2"), ("NUM_3", "3.circle", "3")])
                    linha([("NUM_4", "4.circle", "4"), ("NUM_5", "5.circle", "5"), ("NUM_6", "6.circle", "6")])
                    linha([("NUM_7", "7.circle", "7"), ("NUM_8", "8.circle", "8"), ("NUM_9", "9.circle", "9")])
                    linha([("NUM_0", "0.circle", "0")])
                }
            } else if m.atual?.appleTv == true {
                Section("Teclas") {
                    linha([("BACK", "chevron.left", "Voltar"), ("HOME", "tv", "Início"), ("APPS", "square.on.square", "Apps")])
                    linha([("VOL_DOWN", "speaker.minus", "Vol −"), ("PLAY_PAUSE", "playpause", "Play"), ("VOL_UP", "speaker.plus", "Vol +")])
                    linha([("PREV", "backward.end", "Anterior"), ("CONTROL_CENTER", "switch.2", "Central"), ("NEXT", "forward.end", "Próximo")])
                    linha([("REWIND", "gobackward.10", "−10 s"), ("FORWARD", "goforward.10", "+10 s"), ("POWER", "power", "Ligar")])
                }
            } else {
            Section("Teclas") {
                linha([("BACK", "arrow.uturn.backward", "Voltar"), ("HOME", "house", "Início"), ("MENU", "line.3.horizontal", "Menu")])
                linha([("VOL_DOWN", "speaker.minus", "Vol −"), ("MUTE", "speaker.slash", "Mudo"), ("VOL_UP", "speaker.plus", "Vol +")])
                linha([("CH_DOWN", "chevron.down", "Canal −"), ("PLAY_PAUSE", "playpause", "Play"), ("CH_UP", "chevron.up", "Canal +")])
                linha([("REWIND", "backward", "Voltar"), ("INPUT", "tv", "Entrada"), ("FORWARD", "forward", "Avançar")])
                linha([("SETTINGS", "gearshape", "Ajustes"), ("POWER", "power", "Ligar")])
            }
            }
            if let a = m.atual {
                if a.texto == true {
                    Section("Teclado") {
                        TextField("Digitar na TV", text: $texto).onSubmit { m.digitar(texto); texto = "" }
                        linha([("DEL", "delete.left", "Apagar"), ("ENTER", "return", "Enter")])
                    }
                }
                if let apps = a.apps, !apps.isEmpty {
                    Section("Apps") {
                        ForEach(apps, id: \.pacote) { app in Button(app.nome) { m.abrir(app.pacote) } }
                    }
                }
                Section("Controle") {
                    Picker("Disposição", selection: Binding(get: { m.disposicao ?? "" }, set: { m.disposicao = $0.isEmpty ? nil : $0 })) {
                        Text("Automática (\(Modelo.disposicoes.first { $0.id == m.disposicaoAutomatica }?.nome ?? ""))").tag("")
                        ForEach(Modelo.disposicoes, id: \.id) { d in Text(d.nome).tag(d.id) }
                    }
                    if a.mouse == true && m.disposicaoAtual == "toque" {
                        Picker("Superfície", selection: $m.modoMouse) { Text("Setas").tag(false); Text("Mouse").tag(true) }
                    }
                }
            }
        }
        .navigationTitle("Mais")
    }
    private func linha(_ l: [(String, String, String)]) -> some View {
        HStack(spacing: 4) {
            ForEach(l, id: \.0) { (t, i, nome) in
                BotaoTecla(repete: repete.contains(t), acao: { m.tecla(t) }) {
                    VStack(spacing: 1) {
                        Image(systemName: i).font(.system(size: 14, weight: .semibold))
                        Text(nome).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .vidro(RoundedRectangle(cornerRadius: 11), tecla: t, tinta: t == "POWER" ? Cor.vermelho : nil)
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowBackground(Color.clear)
    }
}

// ---------- aparelhos ----------
struct AparelhosRelogio: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    @State private var pareando: String?
    @State private var codigo = ""
    @State private var erro: String?
    @State private var casa = Api.shared.casa
    var body: some View {
        List {
            Section("Aparelhos") {
                ForEach(m.aparelhos) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(a.nome).bold().lineLimit(2)
                            if a.id == m.atual?.id { Spacer(); Image(systemName: "checkmark").foregroundStyle(Cor.acento) }
                        }
                        Text(detalhe(a)).font(.caption2).foregroundStyle(a.pronto ? Cor.fraco : Cor.acento)
                        if a.pronto && a.id != m.atual?.id { Button("Controlar") { m.usar(a); fechar() } }
                        if a.pareavel { Button(a.pronto ? "Parear de novo" : "Parear") { parear(a) } }
                        if pareando == a.id {
                            TextField(a.appleTv ? "4 números na TV" : "Código da TV", text: $codigo).onSubmit { confirmar() }
                            Button("Confirmar") { confirmar() }.disabled(codigo.count < (a.appleTv ? 4 : 6))
                        }
                    }
                    .swipeActions { Button("Esquecer", role: .destructive) { m.esquecer(a, true) } }
                }
            }
            if !m.supers.isEmpty {
                Section {
                    ForEach(m.supers) { s in
                        Button { m.usarSuper(s); fechar() } label: {
                            HStack { Text(s.nome).bold().lineLimit(2); if s.id == m.superAtual?.id { Spacer(); Image(systemName: "checkmark").foregroundStyle(Cor.acento) } }
                        }
                    }
                } header: { Text("Super controles") } footer: { Text("Monte no iPhone, no iPad ou no Calivix.") }
            }
            if let p = m.noAr {
                Section {
                    Picker("Padrão", selection: Binding(get: { p.padrao ?? "" }, set: { novo in definirPadrao(p, novo) })) {
                        Text("Automático").tag("")
                        ForEach(m.aparelhos) { a in Text(a.nome).tag(a.id) }
                        ForEach(m.supers) { s in Text("★ " + s.nome).tag("super:" + s.id) }
                    }
                } header: { Text("Placa \(p.nome)") } footer: { Text("O controle que vem ao abrir esta placa.") }
            }
            if !m.esquecidos.isEmpty {
                Section("Esquecidos") {
                    ForEach(m.esquecidos) { a in Button("Mostrar \(a.nome)") { m.esquecer(a, false) } }
                }
            }
            if m.escolhido != nil || m.superEscolhido != nil {
                Section { Button("Seguir o que está no ar") { m.usar(nil); fechar() } }
            }
            if let erro { Section { Text(erro).font(.footnote).foregroundStyle(Cor.vermelho) } }
            Section {
                TextField("Endereço em casa (192.168…:8798)", text: $casa)
                    .onSubmit { Api.shared.casa = casa; Task { await Api.shared.escolher(); await m.atualizar() } }
            } header: { Text("Servidor") } footer: {
                Text("Em uso: \(Api.shared.ativo ?? Api.shared.servidor)\(Api.shared.ultimoTempo.map { " · \($0) ms" } ?? "")\nCom o endereço de casa, o relógio usa o que responder mais rápido (e funciona longe do iPhone).")
            }
            Section { Button("Sair do servidor", role: .destructive) { m.sair() } }
        }
        .navigationTitle("Aparelhos")
    }
    private func definirPadrao(_ p: PlacaNoAr, _ novo: String) {
        Task {
            do { try await Api.shared.padrao(fonte: p.placa, nome: p.nome, aparelho: novo); await m.atualizar(); m.usar(nil) }
            catch { erro = error.localizedDescription }
        }
    }
    private func detalhe(_ a: Aparelho) -> String {
        var p: [String] = []
        if let l = a.local, !l.isEmpty { p.append(l) }
        if let e = a.estado?.volume { p.append(a.estado?.mudo == true ? "Mudo" : "Vol. \(e)") }
        p.append(a.pronto ? (a.metodo == "adb" ? "ADB" : "Pareado") : "Não pareado")
        return p.joined(separator: " · ")
    }
    private func parear(_ a: Aparelho) {
        erro = nil
        Task {
            do { try await Api.shared.parear(a.id); codigo = ""; pareando = a.id }
            catch { erro = error.localizedDescription }
        }
    }
    private func confirmar() {
        guard let id = pareando else { return }
        Task {
            do { _ = try await Api.shared.codigo(id, codigo.uppercased()); pareando = nil; await m.atualizar(); m.usar(m.aparelhos.first { $0.id == id }); fechar() }
            catch { pareando = nil; erro = error.localizedDescription }
        }
    }
}


// ---------- super controle ----------
// A mesma grade de 4 colunas do iPhone, em escala de pulso: botões e etiquetas nos mesmos lugares; a coroa rola.
// Montar fica no iPhone, no iPad e no Calivix.
struct SuperRelogio: View {
    @EnvironmentObject var m: Modelo
    let sup: SuperControle
    @State private var segurando = false // dedo no trackpad: a rolagem para
    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if sup.itens.isEmpty {
                    Text("Super controle vazio: monte no iPhone ou no Calivix.").font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                } else { grade }
                NavigationLink { AparelhosRelogio() } label: { Label("Aparelhos", systemImage: "tv").font(.footnote) }
            }
        }
        .scrollDisabled(segurando)
    }
    private var grade: some View {
        GeometryReader { g in
            let col = g.size.width / SuperTabela.colunas, L = Self.linha
            ZStack(alignment: .topLeading) {
                ForEach(sup.itens.filter(\.botao)) { b in
                    botao(b).frame(width: CGFloat(b.w ?? 1) * col - 3, height: CGFloat(b.h ?? 1) * L - 3)
                        .offset(x: CGFloat(b.x) * col + 1.5, y: CGFloat(b.y) * L + 1.5)
                }
                ForEach(sup.itens.filter(\.trackpad)) { t in
                    let a = m.aparelho(t.aparelho)
                    let falta = a == nil || (a?.infravermelho == true && !SuperTabela.setasTrackpad.allSatisfy { (a?.aprendidas ?? []).contains($0) })
                    TrackpadView(nome: a?.nome ?? "?", falta: falta, ativo: true, passo: 22, aoSegurar: { segurando = $0 }) { tecla in
                        m.enviar(ItemSuper(id: t.id, tipo: "botao", aparelho: t.aparelho, tecla: tecla, x: 0, y: 0), em: sup)
                    }
                    .frame(width: CGFloat(t.w ?? 3) * col - 3, height: CGFloat(t.h ?? 3) * L - 3)
                    .offset(x: CGFloat(t.x) * col + 1.5, y: CGFloat(t.y) * L + 1.5)
                }
                ForEach(sup.itens.filter { $0.tipo == "etiqueta" }) { e in
                    Text((e.texto ?? "").uppercased()).font(.system(size: 8, weight: .bold)).foregroundStyle(Cor.acento).fixedSize()
                        .offset(x: CGFloat(e.x) * col, y: CGFloat(e.y) * L - 1).allowsHitTesting(false)
                }
            }
        }
        .frame(height: CGFloat(max(1, SuperTabela.fim(sup.itens))) * Self.linha)
    }
    static let linha: CGFloat = 36
    private func botao(_ b: ItemSuper) -> some View {
        let falta = b.lista.contains { c in let a = m.aparelho(c.aparelho); return a == nil || (a?.infravermelho == true && !(a?.aprendidas ?? []).contains(c.tecla)) }
        let destaque = b.cor == "destaque", cor = SuperTabela.cor(b.cor ?? "")
        let texto = (b.icone?.isEmpty == false ? b.icone : nil) ?? (b.rotulo?.isEmpty == false ? b.rotulo : nil) ?? SuperTabela.nome(b.tecla)
        return BotaoTecla(repete: !b.varios && SuperTabela.repete.contains(b.tecla ?? ""), acao: { m.enviar(b, em: sup) }) {
            if let f = b.figura, !f.isEmpty {
                // 2.0.44: a figura do botão, como no iPhone e na web
                ZStack { (cor?.opacity(0.35) ?? Cor.cartao2); FiguraRelogio(id: f).padding(3) }
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(cor ?? Cor.linha, style: StrokeStyle(lineWidth: 1, dash: falta ? [3, 2] : [])))
                    .opacity(falta ? 0.5 : 1)
            } else {
            Text(texto).font(.system(size: b.icone?.isEmpty == false ? 14 : 10, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .vidro(RoundedRectangle(cornerRadius: 10), tinta: destaque ? Cor.acento : cor, tracejada: falta)
                .opacity(falta ? 0.5 : 1)
            }
        }
    }
}

// ---------- figuras e “Meus botões” (2.0.44) ----------
/// A figura de um botão, guardada no servidor (a imagem de um id nunca muda: fica em cache enquanto o app está aberto).
struct FiguraRelogio: View {
    let id: String
    var preencher = false
    @State private var img: UIImage?
    private static let cache = NSCache<NSString, UIImage>()
    var body: some View {
        Group {
            if let img = img ?? Self.cache.object(forKey: id as NSString) { Image(uiImage: img).resizable().aspectRatio(contentMode: preencher ? .fill : .fit) }
            else { Color.clear }
        }
        .task(id: id) {
            if Self.cache.object(forKey: id as NSString) != nil { return }
            if let d = try? await Api.shared.figura(id), let i = UIImage(data: d) { Self.cache.setObject(i, forKey: id as NSString); img = i }
        }
        .accessibilityHidden(true)
    }
}

/// Os “Meus botões” de um aparelho no relógio: ícones como os do iPhone (cor ou figura), com o nome embaixo; tocar envia.
struct IconesRelogio: View {
    @EnvironmentObject var m: Modelo
    let sup: SuperControle
    var body: some View {
        let bs = sup.itens.filter(\.botao).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
            ForEach(bs) { b in
                BotaoTecla(repete: !b.varios && SuperTabela.repete.contains(b.tecla ?? ""), acao: { m.enviar(b, em: sup) }) {
                    VStack(spacing: 2) {
                        IconeRelogio(b: b, tam: 40)
                        Text(nome(b)).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white)
                    }.frame(maxWidth: .infinity)
                }
            }
        }
        .listRowBackground(Color.clear)
    }
    private func nome(_ b: ItemSuper) -> String { (b.rotulo?.isEmpty == false ? b.rotulo : nil) ?? SuperTabela.nome(b.tecla) }
}

/// O quadrado do ícone: a figura preenche (ou fica inteira sobre a cor); sem figura, a cor e o símbolo ou as iniciais.
struct IconeRelogio: View {
    let b: ItemSuper
    var tam: CGFloat = 40
    var body: some View {
        let cor = b.cor ?? "", temFig = b.figura?.isEmpty == false, inteira = b.encaixe == "inteira"
        let fundo: Color = cor == "destaque" ? Cor.acento : SuperTabela.cor(cor) ?? (temFig ? (inteira ? Color(white: 0.94) : Color(red: 0.04, green: 0.06, blue: 0.12)) : Color(red: 0.23, green: 0.25, blue: 0.29))
        let escuro = cor == "destaque" || SuperTabela.claro(cor) || (cor.isEmpty && temFig && inteira)
        let forma = RoundedRectangle(cornerRadius: tam * 0.2237, style: .continuous)
        ZStack {
            fundo
            LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom)
            if let f = b.figura, temFig {
                if inteira { FiguraRelogio(id: f).padding(tam * 0.08) }
                else { FiguraRelogio(id: f, preencher: true).frame(width: tam, height: tam).clipped() }
            } else {
                let sig = SuperTabela.sigla(b.rotulo ?? "")
                let txt = (b.icone?.isEmpty == false ? b.icone! : nil) ?? (sig.isEmpty ? SuperTabela.nome(b.tecla) : sig)
                Text(txt).font(.system(size: txt.count > 3 ? tam * 0.22 : tam * 0.4, weight: .bold)).lineLimit(2).minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center).padding(2)
                    .foregroundStyle(escuro ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            }
        }
        .frame(width: tam, height: tam).clipShape(forma)
        .overlay(forma.stroke(.white.opacity(0.18), lineWidth: 0.5))
    }
}
