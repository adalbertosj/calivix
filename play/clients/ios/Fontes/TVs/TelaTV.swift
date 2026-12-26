// Uma TV: as mesmas abas da página /tvs/ (Visão geral, Limpeza, Recursos, Tela inicial, Apps, Controle,
// Tarefas, Ajustes da TV). Cada alteração vira uma tarefa no servidor.
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct TelaTV: View {
    @EnvironmentObject var g: GestaoTVs
    let id: String
    @State private var aba = "geral"
    static let abas: [(String, String)] = [("geral", "Visão geral"), ("limpeza", "Limpeza"), ("recursos", "Recursos"), ("launcher", "Tela inicial"),
                                           ("apps", "Apps"), ("controle", "Controle"), ("tarefas", "Tarefas"), ("config", "Ajustes da TV")]
    var body: some View {
        ScrollView {
            if let tv = g.tv(id) {
                VStack(alignment: .leading, spacing: 14) {
                    Text([tv.local, tv.sondagem.map { "\($0.fabricante ?? "") \($0.modelo ?? "") (\($0.plataforma ?? "?"))" }, tv.endereco]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Cor.fraco)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.abas, id: \.0) { (k, n) in
                                let p = k == "tarefas" ? g.pendentes(tv) : 0
                                let on = k == aba
                                Button { aba = k } label: {
                                    Text(p > 0 ? "\(n) (\(p))" : n).font(.subheadline.weight(on ? .semibold : .regular))
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(on ? Cor.acento : Cor.cartao, in: Capsule())
                                        .overlay(Capsule().stroke(on ? Cor.acento : Cor.linha))
                                        .foregroundStyle(on ? Color(red: 0.1, green: 0.07, blue: 0.02) : .primary)
                                }
                            }
                        }
                    }
                    switch aba {
                    case "limpeza": AbaLimpeza(tv: tv)
                    case "recursos": AbaRecursos(tv: tv)
                    case "launcher": AbaLauncher(tv: tv)
                    case "apps": AbaApps(tv: tv)
                    case "controle": AbaControleTV(tv: tv)
                    case "tarefas": AbaTarefas(tv: tv)
                    case "config": AbaConfigTV(tv: tv)
                    default: AbaGeral(tv: tv)
                    }
                }
                .padding(16)
            } else {
                Vazio(texto: "Esta TV não está mais no Calivix.")
            }
        }
        .background(Cor.fundo)
        .navigationTitle(g.tv(id)?.nome ?? "TV")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await g.atualizar() }
    }
}

/// Aviso de "leia a TV primeiro" (Limpeza, Recursos, Tela inicial e Apps precisam do inventário)
struct PrecisaLer: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    var body: some View {
        Caixa {
            Text("A TV ainda não foi lida").font(.headline)
            Text("O Calivix precisa ler a lista de apps desta TV antes de sugerir ajustes.").font(.subheadline).foregroundStyle(Cor.fraco)
            Button("Ler a TV agora") { Task { await g.pedir(tv, "Leitura da TV", [["tipo": "sondar"], ["tipo": "inventario"], ["tipo": "captura"]]) } }
                .buttonStyle(.tv(.pri))
        }
    }
}

// ---------- Visão geral ----------
struct AbaGeral: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var aplicar = false
    var body: some View {
        let s = tv.sondagem
        let inv = tv.inventario
        VStack(alignment: .leading, spacing: 14) {
            Caixa {
                TelaCaptura(url: g.capturaURL(tv))
                HStack {
                    Text("Captura \(TVDados.quando(tv.capturaEm))").font(.caption).foregroundStyle(Cor.fraco)
                    Spacer()
                    Button { Task { await g.pedir(tv, "Captura de tela", [["tipo": "captura"]], silencioso: true) } } label: { Label("Nova captura", systemImage: "arrow.clockwise") }
                        .buttonStyle(.tv(pequeno: true))
                }
            }
            Caixa {
                Text("Sobre esta TV").font(.headline)
                let linhas: [(String, String?)] = [
                    ("Modelo", "\(s?.fabricante ?? "—") \(s?.modelo ?? "")"), ("Plataforma", s?.plataforma),
                    ("Android", s?.android.map { "\($0) (SDK \(s?.sdk ?? "?"))" }), ("Firmware", s?.firmware), ("Rede", tv.rede),
                    ("Endereço", tv.endereco + ((tv.tailnetIp ?? "").isEmpty ? "" : " · Tailnet \(tv.tailnetIp!)")),
                    ("Memória", s?.ramMB.map { "\($0) MB" }),
                    ("Apps", inv.map { "\($0.pacotes.count) instalados · \($0.desativados.count) desativados" }),
                    ("Tela inicial", inv?.home.flatMap { $0.split(separator: "/").first.map { TVDados.nome(String($0)) } }),
                ]
                ForEach(linhas.filter { !($0.1 ?? "").trimmingCharacters(in: .whitespaces).isEmpty }, id: \.0) { (k, v) in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(k).font(.caption).foregroundStyle(Cor.fraco)
                        Text(v ?? "").font(.subheadline)
                    }
                }
                HStack {
                    Button { Task { await g.pedir(tv, "Leitura da TV", [["tipo": "sondar"], ["tipo": "inventario"], ["tipo": "captura"]]) } } label: {
                        Label("Ler a TV de novo", systemImage: "arrow.clockwise")
                    }.buttonStyle(.tv(pequeno: true))
                    Button("Conferir após atualização") {
                        Task { await g.pedir(tv, "Conferir o que o firmware religou", [["tipo": "conferir", "params": ["esperados": tv.perfil.desativados]]]) }
                    }.buttonStyle(.tv(pequeno: true))
                }
                .padding(.top, 6)
            }
            Caixa {
                Text("Presets").font(.headline)
                Text("Aplique de uma vez um conjunto de ajustes (apps, tela inicial, papéis de parede, limpeza) ou guarde o jeito desta TV para repetir em outras.")
                    .font(.footnote).foregroundStyle(Cor.fraco)
                HStack {
                    Button { Task { await criarPresetDaTv(g, tv) } } label: { Label("Criar preset desta TV", systemImage: "square.stack.3d.up") }
                        .buttonStyle(.tv(pequeno: true))
                    if !(g.e?.presets.isEmpty ?? true) { Button("Aplicar preset…") { aplicar = true }.buttonStyle(.tv(.pri, pequeno: true)) }
                }
            }
            if s?.adbSeguro == "0" {
                Caixa { Text("Esta TV aceita ADB pela rede sem pedir permissão. Desligue a depuração quando não estiver usando.").font(.footnote) }
            }
        }
        .sheet(isPresented: $aplicar) { JanelaAplicarPreset(preset: nil, tv: tv).environmentObject(g) }
    }
}

@MainActor func criarPresetDaTv(_ g: GestaoTVs, _ tv: TV) async {
    guard tv.inventario != nil else { g.avisar("Leia a TV primeiro (Visão geral › Ler a TV de novo)"); return }
    do {
        g.rascunho = try await g.chamar("GET", "/tvs/\(tv.id)/como-preset")
        g.rascunho?.id = "novo"
        g.caminho.append(RotaTV.preset("novo"))
    } catch { g.avisar(error.localizedDescription) }
}

// ---------- Limpeza ----------
struct AbaLimpeza: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var marcados: Set<String> = []
    @State private var montadoPara = ""
    @State private var confirmar = false
    @State private var procurar = false
    @State private var busca = ""

    var body: some View {
        if tv.inventario == nil { PrecisaLer(tv: tv) }
        else if let cat = g.catalogo { corpo(cat) }
        else { Text("Carregando as listas testadas…").font(.subheadline).foregroundStyle(Cor.fraco).task { await g.carregarCatalogo() } }
    }

    private func corpo(_ cat: CatalogoListas) -> some View {
        let sug = cat.sugerir(tv.sondagem)
        let escolhida = cat.itens.first { $0.id == tv.lista } ?? sug.first
        let inv = tv.inventario!
        let inst = Set(inv.pacotes), desat = Set(inv.desativados), manter = Set(tv.perfil.manter)
        let pacotes = escolhida?.pacotes.filter { inst.contains($0.p) } ?? []
        var grupos: [(String, [ListaTestada.Pacote])] = []
        for p in pacotes {
            let n = TVDados.grupo(p.g)
            if let i = grupos.firstIndex(where: { $0.0 == n }) { grupos[i].1.append(p) } else { grupos.append((n, [p])) }
        }
        let livres = pacotes.filter { !desat.contains($0.p) }.map(\.p)
        let chave = (escolhida?.id ?? "") + livres.joined()
        let opcoes = sug.contains { $0.id == escolhida?.id } || escolhida == nil ? sug : [escolhida!] + sug
        return VStack(alignment: .leading, spacing: 12) {
            Caixa {
                Text("Lista testada").font(.headline)
                Text(escolhida.map { "\($0.titulo) · \($0.pacotes.count) pacotes (\(pacotes.count) existem nesta TV)" }
                     ?? "Nenhuma lista testada combina com esta TV. O Claude pode montar uma (área Claude).")
                    .font(.footnote).foregroundStyle(Cor.fraco)
                Menu {
                    ForEach(opcoes) { i in Button(String(i.titulo.prefix(60))) { Task { await trocar(i.id) } } }
                    Button("Outra lista…") { procurar = true }
                } label: { Label(escolhida.map { String($0.titulo.prefix(40)) } ?? "Escolher lista", systemImage: "list.bullet") }
                    .buttonStyle(.tv(pequeno: true))
                Text("Nada é desinstalado: os apps são desativados e podem voltar a qualquer momento (aba Recursos, Apps ou \"Restaurar tudo\"). O Calivix aplica as mesmas travas do CleanYourTV: nunca toca no núcleo do Android, nas entradas HDMI nem nas Configurações.")
                    .font(.caption).foregroundStyle(Cor.fraco)
            }
            if !pacotes.isEmpty {
                HStack {
                    Button("Marcar todos") { marcados = Set(livres) }.buttonStyle(.tv(pequeno: true))
                    Button("Desmarcar") { marcados = [] }.buttonStyle(.tv(pequeno: true))
                    Spacer()
                    Text("\(marcados.count) de \(livres.count) selecionados").font(.caption).foregroundStyle(Cor.fraco)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(grupos, id: \.0) { (n, itens) in
                        Text(n).font(.caption.weight(.bold)).foregroundStyle(Cor.acento).padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
                        ForEach(itens, id: \.p) { p in
                            let ja = desat.contains(p.p)
                            Toggle(isOn: Binding(get: { ja || marcados.contains(p.p) }, set: { v in if v { marcados.insert(p.p) } else { marcados.remove(p.p) } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(TVDados.nome(p.p)).font(.subheadline.weight(.medium))
                                        if ja { Selo(texto: "desativado", tipo: .ok) } else if manter.contains(p.p) { Selo(texto: "você mantém") }
                                    }
                                    Text(p.p + ((p.c ?? "").isEmpty ? "" : " — " + p.c!)).font(.caption).foregroundStyle(Cor.fraco)
                                }
                            }
                            .toggleStyle(CaixaMarcar()).disabled(ja)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                        }
                    }
                }
                .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 14))
                HStack { Spacer(); Button("Desativar selecionados") { if marcados.isEmpty { g.avisar("Nada selecionado") } else { confirmar = true } }.buttonStyle(.tv(.grad)) }
            }
        }
        .onAppear { montar(chave, livres, manter) }
        .onChange(of: chave) { _, c in montar(c, livres, manter) }
        .alert("Desativar \(marcados.count) apps?", isPresented: $confirmar) {
            Button("Cancelar", role: .cancel) {}
            Button("Desativar") { Task { await aplicar(escolhida, livres) } }
        } message: { Text("Antes de mudar qualquer coisa, o Calivix guarda o estado atual da TV no seu servidor para poder desfazer tudo depois.") }
        .alert("Procurar lista", isPresented: $procurar) {
            TextField("Modelo, marca ou plataforma (ex.: tcl g10)", text: $busca)
            Button("Cancelar", role: .cancel) {}
            Button("Procurar") {
                let q = busca.lowercased()
                if let a = cat.itens.first(where: { ($0.id + " " + $0.titulo).lowercased().contains(q) }) { g.avisar("Lista: " + a.titulo); Task { await trocar(a.id) } }
                else { g.avisar("Nenhuma lista encontrada") }
            }
        }
    }

    /// Começa com tudo marcado, menos o que você escolheu manter
    private func montar(_ c: String, _ livres: [String], _ manter: Set<String>) {
        guard c != montadoPara else { return }
        montadoPara = c; marcados = Set(livres.filter { !manter.contains($0) })
    }
    private func trocar(_ id: String) async { if await g.fazer("PATCH", "/tvs/\(tv.id)", ["lista": id]) { await g.atualizar() } }
    private func aplicar(_ l: ListaTestada?, _ livres: [String]) async {
        guard let l else { return }
        let sel = livres.filter { marcados.contains($0) }, nao = livres.filter { !marcados.contains($0) }
        let manter = Array(Set(tv.perfil.manter.filter { !sel.contains($0) } + nao))
        await g.fazer("PATCH", "/tvs/\(tv.id)", ["lista": l.id, "perfil": ["manter": manter]])
        await g.pedir(tv, "Limpeza: \(sel.count) apps (\(l.id))", [["tipo": "desativar", "params": ["pacotes": sel]], ["tipo": "captura"]])
    }
}

/// Caixinha de marcar (no lugar do interruptor) para listas longas
struct CaixaMarcar: ToggleStyle {
    @Environment(\.isEnabled) private var ligado
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: c.isOn ? "checkmark.square.fill" : "square").font(.title3)
                    .foregroundStyle(c.isOn ? Cor.acento : Cor.fraco)
                c.label.frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(ligado ? 1 : 0.6)
    }
}

// ---------- Recursos ----------
struct AbaRecursos: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var mudados: [String: Bool] = [:]
    var body: some View {
        if let inv = tv.inventario {
            let inst = Set(inv.pacotes), desat = Set(inv.desativados)
            let rec = TVDados.recursos.filter { $0.pacotes.contains(where: inst.contains) }
            VStack(alignment: .leading, spacing: 10) {
                Text("Recursos que ficam instalados e podem ser ligados quando precisar.").font(.subheadline).foregroundStyle(Cor.fraco)
                if rec.isEmpty { Text("Nenhum recurso conhecido nesta TV.").font(.footnote).foregroundStyle(Cor.fraco) }
                ForEach(rec) { r in
                    let ps = r.pacotes.filter(inst.contains)
                    let ligado = !ps.allSatisfy(desat.contains)
                    Caixa(padding: 12) {
                        Toggle(isOn: Binding(get: { mudados[r.id] ?? ligado }, set: { v in
                            mudados[r.id] = v
                            Task { await g.pedir(tv, "\(v ? "Ligar" : "Desligar"): \(r.nome)", [["tipo": v ? "ativar" : "desativar", "params": ["pacotes": ps]]]) }
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.nome).font(.subheadline.weight(.semibold))
                                Text(r.desc).font(.caption).foregroundStyle(Cor.fraco)
                            }
                        }.tint(Cor.acento)
                    }
                }
            }
            .onChange(of: inv) { _, _ in mudados = [:] }
        } else { PrecisaLer(tv: tv) }
    }
}

func appsDisponiveis(_ tv: TV) -> [String] {
    guard let inv = tv.inventario else { return [] }
    let fixos = TVDados.fixosDock + ["com.google.android.youtube.tvmusic", "com.tcl.tv"]
    var v: [String] = []
    for p in inv.terceiros + fixos.filter(inv.pacotes.contains) where !v.contains(p) && !inv.desativados.contains(p) && p != TVDados.launcher { v.append(p) }
    return v
}

// ---------- Tela inicial (launcher limpo e papéis de parede) ----------
struct AbaLauncher: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var dock: [String] = []
    @State private var colunas = 4
    @State private var minutos = 30
    @State private var ordem = "sequential"
    @State private var substituir = false
    @State private var montado = false
    @State private var confirmarInstalar = false
    @State private var confirmarTirar = false
    @State private var fotos: [PhotosPickerItem] = []
    @State private var enviando = false

    private var cfgBase: [String: JSONValor] {
        if let c = tv.perfil.launcherConfig?.objeto { return c }
        let tcl = tv.inventario?.pacotes.contains("com.tcl.tv") ?? false
        var c: [String: JSONValor] = ["dock_apps": .lista(appsDisponiveis(tv).prefix(4).map { .texto($0) }),
                                      "hidden_apps": .lista(tcl ? [.texto("com.tcl.tv"), .texto("com.tcl.suspension")] : []),
                                      "columns": .numero(4), "rows_below_dock": .numero(0)]
        if tcl { c["live_tv_package"] = .texto("com.tcl.tv") }
        return c
    }
    private var novaCfg: [String: Any] {
        var c = cfgBase.mapValues(\.qualquer)
        c["dock_apps"] = dock; c["columns"] = colunas
        return c
    }

    var body: some View {
        if let inv = tv.inventario { corpo(inv) } else { PrecisaLer(tv: tv) }
    }

    private func corpo(_ inv: Inventario) -> some View {
        let instalado = inv.home?.hasPrefix(TVDados.launcher + "/") ?? false
        let disp = appsDisponiveis(tv).filter { !dock.contains($0) }
        let papeis = tv.perfil.papeis
        return VStack(alignment: .leading, spacing: 14) {
            Caixa {
                HStack {
                    Text(instalado ? "Launcher limpo ativo" : "Tela inicial sem anúncios").font(.headline)
                    Spacer()
                    if instalado { Selo(texto: "Ativo", tipo: .ok) }
                }
                Text(instalado ? "A tela inicial desta TV é o launcher limpo, estilo Apple TV."
                     : "Hoje a tela inicial é: \(TVDados.nome(String((inv.home ?? "").split(separator: "/").first ?? "")))). O launcher limpo do CleanYourTV troca a tela cheia de anúncios por um dock com seus apps, relógio e entradas HDMI.")
                    .font(.footnote).foregroundStyle(Cor.fraco)
            }
            Text("Dock (apps em destaque, da esquerda para a direita)").font(.headline)
            EditorDock(dock: $dock, nome: TVDados.nome)
            HStack {
                Menu {
                    ForEach(disp, id: \.self) { p in Button(TVDados.nome(p)) { if dock.count >= 7 { g.avisar("O dock aceita até 7 apps") } else { dock.append(p) } } }
                } label: { Label("Adicionar app ao dock", systemImage: "plus") }.buttonStyle(.tv(pequeno: true)).disabled(disp.isEmpty)
                Spacer()
                Picker("Colunas", selection: $colunas) { ForEach(4...7, id: \.self) { Text("\($0) colunas").tag($0) } }.tint(.primary)
            }
            HStack {
                Spacer()
                if instalado {
                    Button("Salvar dock na TV") { Task { await salvarPerfil(); await g.pedir(tv, "Dock do launcher", [["tipo": "config_launcher", "params": ["config": novaCfg]], ["tipo": "captura"]]) } }
                        .buttonStyle(.tv(.pri))
                } else {
                    Button("Instalar launcher limpo") { confirmarInstalar = true }.buttonStyle(.tv(.grad))
                }
            }
            if !instalado {
                Text("O Calivix guarda o estado atual antes, desativa a tela do Google TV só depois de o launcher abrir, e devolve a original se a TV não aceitar."
                     + (inv.pacotes.contains(TVDados.setup) && !inv.desativados.contains(TVDados.setup) ? " Dica: faça a Limpeza primeiro (ela desativa o assistente de configuração, que em Google TV disputa a tela inicial)." : ""))
                    .font(.caption).foregroundStyle(Cor.fraco)
            } else {
                Caixa {
                    Text("Papel de parede").font(.headline)
                    Text("Fotos ou vídeos atrás do dock e no protetor de tela do relógio. O Calivix ajusta cada foto para 1920×1080; deixe o assunto longe do relógio (alto à esquerda) e do dock (embaixo). Vídeo vira papel animado: toca em laço, sem som (1080p, até 40 MB)."
                         + (papeis.isEmpty ? "" : " Na TV agora: \(papeis.joined(separator: ", ")).")).font(.footnote).foregroundStyle(Cor.fraco)
                    Picker("Trocar", selection: $minutos) {
                        ForEach([(1440, "uma vez por dia"), (15, "a cada 15 min"), (30, "a cada 30 min"), (60, "a cada hora"), (180, "a cada 3 horas")], id: \.0) { Text($0.1).tag($0.0) }
                    }
                    Picker("Ordem", selection: $ordem) { Text("em sequência").tag("sequential"); Text("aleatória").tag("shuffle") }
                    Toggle("Substituir os que já estão na TV", isOn: $substituir).tint(Cor.acento)
                    HStack {
                        if !papeis.isEmpty { Button("Tirar todos") { confirmarTirar = true }.buttonStyle(.tv(pequeno: true)) }
                        Spacer()
                        if enviando { ProgressView() }
                        PhotosPicker(selection: $fotos, matching: .any(of: [.images, .videos]), photoLibrary: .shared()) {
                            Text("Enviar fotos ou vídeos…")
                        }.buttonStyle(.tv(.pri, pequeno: true)).disabled(enviando)
                    }
                }
            }
        }
        .onAppear { montar() }
        .onChange(of: tv.perfil.launcherConfig) { _, _ in montado = false; montar() }
        .onChange(of: fotos) { _, l in guard !l.isEmpty else { return }; Task { await enviarFotos(l) } }
        .alert("Instalar o launcher limpo?", isPresented: $confirmarInstalar) {
            Button("Cancelar", role: .cancel) {}
            Button("Instalar") { Task { await salvarPerfil(); await g.pedir(tv, "Instalar launcher limpo", [["tipo": "instalar_launcher", "params": ["config": novaCfg]], ["tipo": "captura"]]) } }
        } message: { Text("A tela inicial do Google TV será desativada (não desinstalada) e o launcher limpo vira a tela inicial. Os botões Netflix/Prime/YouTube do controle deixam de abrir os apps. Dá para desfazer em Ajustes da TV › Restaurar tudo.") }
        .alert("Tirar os papéis de parede?", isPresented: $confirmarTirar) {
            Button("Cancelar", role: .cancel) {}
            Button("Tirar") { Task { await enviarPapeis([], substituir: true) } }
        } message: { Text("As imagens saem da TV e a tela inicial volta ao fundo do tema.") }
    }

    private func montar() {
        guard !montado else { return }
        montado = true
        let c = cfgBase
        dock = c["dock_apps"]?.textos ?? []
        colunas = Int(c["columns"]?.numero ?? 4)
        minutos = Int(c["wallpaper_rotation_minutes"]?.numero ?? 30)
        ordem = c["wallpaper_order"]?.texto ?? "sequential"
    }
    private func salvarPerfil() async {
        var l = tv.perfil.launcher?.objeto?.mapValues(\.qualquer) ?? [:]
        l["config"] = novaCfg
        await g.fazer("PATCH", "/tvs/\(tv.id)", ["perfil": ["launcher": l]])
    }
    private func enviarPapeis(_ arquivos: [String], substituir: Bool) async {
        await g.pedir(tv, arquivos.isEmpty ? "Tirar papéis de parede" : "Papel de parede (\(arquivos.count))", [
            ["tipo": "papel_de_parede", "params": ["arquivos": arquivos, "substituir": substituir, "minutos": minutos, "ordem": ordem]],
            ["tipo": "tecla", "params": ["tecla": "HOME"]], ["tipo": "captura"]])
    }
    private func enviarFotos(_ l: [PhotosPickerItem]) async {
        enviando = true; defer { enviando = false; fotos = [] }
        g.avisar("Preparando \(l.count) arquivo(s)…")
        do {
            let arquivos = try await g.enviarPapeis(l)
            if !arquivos.isEmpty { await enviarPapeis(arquivos, substituir: substituir) }
        } catch { g.avisar("Não deu para enviar: " + error.localizedDescription) }
    }
}

/// Os apps do dock em fichas, com ‹ › para mudar a ordem e ✕ para tirar
struct EditorDock: View {
    @Binding var dock: [String]
    let nome: (String) -> String
    var body: some View {
        if dock.isEmpty { Text("vazio").font(.footnote).foregroundStyle(Cor.fraco) }
        Fluxo {
            ForEach(Array(dock.enumerated()), id: \.element) { (i, p) in
                HStack(spacing: 4) {
                    Button { if i > 0 { dock.swapAt(i, i - 1) } } label: { Image(systemName: "chevron.left") }.disabled(i == 0)
                    Text(nome(p)).font(.subheadline).padding(.horizontal, 4)
                    Button { if i < dock.count - 1 { dock.swapAt(i, i + 1) } } label: { Image(systemName: "chevron.right") }.disabled(i == dock.count - 1)
                    Button { dock.remove(at: i) } label: { Image(systemName: "xmark").foregroundStyle(Cor.fraco) }
                }
                .buttonStyle(.plain).font(.caption.weight(.bold))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Cor.cartao2, in: Capsule()).overlay(Capsule().stroke(Cor.linha))
            }
        }
    }
}

// ---------- Apps ----------
struct AbaApps: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var filtro = ""
    @State private var sistema = false
    @State private var outro = ""
    @State private var apk = false
    @State private var mudados: [String: Bool] = [:]
    @State private var enviando = false

    var body: some View {
        if let inv = tv.inventario { corpo(inv) } else { PrecisaLer(tv: tv) }
    }
    private func corpo(_ inv: Inventario) -> some View {
        let desat = Set(inv.desativados), terc = Set(inv.terceiros), tem = Set(inv.pacotes)
        let f = filtro.lowercased()
        let lista = inv.pacotes.filter { p in (sistema || terc.contains(p) || desat.contains(p)) && (f.isEmpty || (p + " " + TVDados.nome(p)).lowercased().contains(f)) }
        return VStack(alignment: .leading, spacing: 12) {
            Caixa {
                Text("Instalar app").font(.headline)
                Text("Pela Play Store da própria TV, com a conta Google dela: o Calivix abre a página do app e aperta Instalar. Só apps gratuitos (assinaturas continuam sendo feitas no app).")
                    .font(.caption).foregroundStyle(Cor.fraco)
                ForEach(TVDados.tiposLoja, id: \.self) { tipo in
                    Text(tipo).font(.caption.weight(.bold)).padding(.top, 4)
                    Fluxo {
                        ForEach(TVDados.loja.filter { $0.tipo == tipo }) { a in
                            if tem.contains(a.pacote) { Selo(texto: a.nome + " ✓", tipo: .ok) }
                            else { Escolha(texto: a.nome, marcado: false) { instalar(a.pacote, a.nome) } }
                        }
                    }
                }
                HStack {
                    TextField("Outro app: link da Play Store ou pacote", text: $outro).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Instalar") {
                        let p = TVDados.pacoteDe(outro)
                        if !TVDados.pacoteValido(p) { g.avisar("Cole o link da página do app na Play Store (play.google.com/store/apps/details?id=…) ou o nome do pacote") }
                        else if tem.contains(p) { g.avisar(TVDados.nome(p) + " já está instalado nesta TV") }
                        else { instalar(p, nil); outro = "" }
                    }.buttonStyle(.tv(.pri, pequeno: true))
                }.padding(.top, 6)
            }
            HStack {
                TextField("Procurar app…", text: $filtro).textFieldStyle(.roundedBorder)
                Button { apk = true } label: { if enviando { ProgressView() } else { Text("Instalar APK…") } }.buttonStyle(.tv(pequeno: true)).disabled(enviando)
            }
            Toggle("Mostrar apps do sistema", isOn: $sistema).tint(Cor.acento).font(.subheadline)
            VStack(spacing: 0) {
                if lista.isEmpty { Text("Nada encontrado").font(.footnote).foregroundStyle(Cor.fraco).padding(12) }
                ForEach(lista, id: \.self) { p in
                    let nucleo = TVDados.nucleo(p)
                    let ativo = !desat.contains(p)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) { Text(TVDados.nome(p)).font(.subheadline.weight(.medium)); if !terc.contains(p) { Selo(texto: "sistema") } }
                            Text(p).font(.caption).foregroundStyle(Cor.fraco)
                        }
                        Spacer()
                        if ativo && terc.contains(p) {
                            Button("Abrir") { Task { await g.pedir(tv, "Abrir \(TVDados.nome(p))", [["tipo": "abrir_app", "params": ["pacote": p]]], silencioso: true) } }
                                .buttonStyle(.tv(pequeno: true))
                        }
                        Toggle("", isOn: Binding(get: { mudados[p] ?? ativo }, set: { v in
                            mudados[p] = v
                            Task { await g.pedir(tv, "\(v ? "Ativar" : "Desativar") \(TVDados.nome(p))", [["tipo": v ? "ativar" : "desativar", "params": ["pacotes": [p]]]]) }
                        })).labelsHidden().tint(Cor.acento).disabled(nucleo)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    Divider().overlay(Cor.linha)
                }
            }
            .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 14))
        }
        .onChange(of: inv) { _, _ in mudados = [:] }
        .fileImporter(isPresented: $apk, allowedContentTypes: [UTType(filenameExtension: "apk") ?? .data]) { r in
            guard case .success(let url) = r else { return }
            Task { await enviarApk(url) }
        }
    }
    private func instalar(_ p: String, _ nome: String?) {
        Task { await g.pedir(tv, "Instalar \(nome ?? TVDados.nome(p))", [["tipo": "instalar_loja", "params": ["pacote": p]]]) }
    }
    private func enviarApk(_ url: URL) async {
        enviando = true; defer { enviando = false }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            g.avisar("Enviando \(url.lastPathComponent)…")
            let d = try Data(contentsOf: url)
            let a = try await g.enviarArquivo(nome: url.lastPathComponent, dados: d)
            await g.pedir(tv, "Instalar " + url.lastPathComponent, [["tipo": "instalar_apk", "params": ["arquivo": a]]])
        } catch { g.avisar(error.localizedDescription) }
    }
}

// ---------- Controle (teclas por ADB, com a tela atualizada depois de cada toque) ----------
struct AbaControleTV: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Caixa {
                TelaCaptura(url: g.capturaURL(tv))
                Text("A tela é atualizada depois de cada toque. O servidor precisa alcançar a TV. Para o dia a dia, o Controle remoto (no alto da aba TVs) é mais rápido.")
                    .font(.caption).foregroundStyle(Cor.fraco)
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow { Color.clear.frame(height: 1); tecla("UP", "chevron.up"); Color.clear.frame(height: 1) }
                GridRow { tecla("LEFT", "chevron.left"); tecla("OK", nil, "OK"); tecla("RIGHT", "chevron.right") }
                GridRow { Color.clear.frame(height: 1); tecla("DOWN", "chevron.down"); Color.clear.frame(height: 1) }
                GridRow { tecla("BACK", "arrow.uturn.backward"); tecla("HOME", "house"); tecla("SETTINGS", "gearshape") }
                GridRow { tecla("VOL_DOWN", "speaker.wave.1"); tecla("MUTE", "speaker.slash"); tecla("VOL_UP", "speaker.wave.3") }
            }
            .frame(maxWidth: 320).frame(maxWidth: .infinity)
        }
    }
    private func tecla(_ k: String, _ icone: String?, _ texto: String? = nil) -> some View {
        Button { Task { await g.pedir(tv, "Tecla " + k, [["tipo": "tecla", "params": ["tecla": k]], ["tipo": "captura"]], silencioso: true) } } label: {
            Group { if let icone { Image(systemName: icone) } else { Text(texto ?? k) } }
                .font(.title3.weight(.semibold)).frame(width: 72, height: 56)
                .background(k == "OK" ? Cor.acento.opacity(0.25) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(k == "OK" ? Cor.acento : Cor.linha))
        }.buttonStyle(.plain)
    }
}

// ---------- Tarefas ----------
struct AbaTarefas: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    static let status: [String: (TipoSelo, String)] = ["pendente": (.av, "Pendente"), "executando": (.info, "Executando"), "concluida": (.ok, "Concluída"),
                                                       "falhou": (.ruim, "Falhou"), "cancelada": (.neutro, "Cancelada")]
    var body: some View {
        let ts = g.tarefas(tv).reversed()
        VStack(spacing: 10) {
            if ts.isEmpty { Text("Nenhuma tarefa ainda.").font(.subheadline).foregroundStyle(Cor.fraco) }
            ForEach(Array(ts)) { t in
                let (tipo, nome) = Self.status[t.status] ?? (.neutro, t.status)
                Caixa(padding: 12) {
                    DisclosureGroup {
                        let linhas = t.log + (g.logs[t.id] ?? []).filter { !t.log.contains($0) }
                        Text(linhas.joined(separator: "\n")).font(.caption.monospaced()).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10).background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8)).textSelection(.enabled)
                        if t.status == "pendente" {
                            HStack {
                                Button("Tentar pelo servidor") { Task { await tentar(t) } }.buttonStyle(.tv(.pri, pequeno: true))
                                Button("Cancelar") { Task { await g.fazer("POST", "/tarefas/\(t.id)/cancelar"); await g.atualizar() } }.buttonStyle(.tv(.perigo, pequeno: true))
                            }
                        }
                    } label: {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.titulo).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text([g.nomeAparelho(t.criadaPor) + " · " + TVDados.quando(t.criadaEm), t.assumidaPor.map { "executada por " + g.nomeAparelho($0) }, t.resumo, t.erro]
                                        .compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Cor.fraco).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Selo(texto: nome, tipo: tipo)
                        }
                    }
                    .tint(Cor.fraco)
                }
            }
        }
    }
    private func tentar(_ t: Tarefa) async {
        struct R: Decodable { let ok: Bool }
        do { let r: R = try await g.chamar("POST", "/tarefas/\(t.id)/servidor", espera: 600); g.avisar(r.ok ? "Executada pelo servidor" : "O servidor não alcança esta TV agora") }
        catch { g.avisar(error.localizedDescription) }
        await g.atualizar()
    }
}

// ---------- Ajustes da TV ----------
struct AbaConfigTV: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    @State private var nome = ""
    @State private var local = ""
    @State private var endereco = ""
    @State private var tailnet = ""
    @State private var tipo = "tv"
    @State private var portaPar = ""
    @State private var codigo = ""
    @State private var pareando = false
    @State private var restaurar = false
    @State private var remover = false
    @State private var montado = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Caixa {
                campo("Nome", $nome)
                campo("Local", $local, "Casa, Sala, Casa da praia…")
                campo("Endereço na rede da TV (com :porta se não for 5555)", $endereco).keyboardType(.decimalPad)
                campo("Endereço na Tailnet (opcional, se a TV tiver o app Tailscale)", $tailnet, "100.x.y.z").keyboardType(.decimalPad)
                Picker("Tipo", selection: $tipo) { Text("TV ou TV box").tag("tv"); Text("Box de carro (CarPlay / Android Auto)").tag("carro") }.tint(.primary)
                HStack { Spacer(); Button("Salvar") { Task { await salvar() } }.buttonStyle(.tv(.pri)) }
            }
            Titulo2(texto: "Depuração por Wi-Fi")
            Caixa {
                Text(tv.adbTls ? "Esta TV usa a depuração por Wi-Fi (porta \(tv.porta), que muda quando ela é religada; o servidor procura sozinho). Só o servidor fala com ela."
                     : "Use se a TV só tiver a Depuração por Wi-Fi com código de pareamento (Android 11+).").font(.footnote).foregroundStyle(Cor.fraco)
                HStack {
                    campo("Porta de pareamento", $portaPar).keyboardType(.numberPad)
                    campo("Código", $codigo).keyboardType(.numberPad)
                }
                HStack { Spacer(); if pareando { ProgressView() }; Button("Parear") { Task { await parear() } }.buttonStyle(.tv()).disabled(pareando) }
            }
            Titulo2(texto: "Desfazer")
            Caixa {
                Text(tv.registroEm.map { "Estado anterior guardado em \(TVDados.dataHora($0)) (\(tv.registroPacotes ?? 0) pacotes)." }
                     ?? "Ainda não há estado anterior guardado (nada foi alterado pelo Calivix).").font(.footnote).foregroundStyle(Cor.fraco)
                Button("Restaurar tudo como estava") { restaurar = true }.buttonStyle(.tv(.perigo)).disabled(tv.registroEm == nil)
                if tv.perfil.testeLauncher {
                    Text("O launcher do Calivix está em teste como tela inicial. A de fábrica (\(tv.perfil.homeDeFabrica ?? "")) continua instalada.").font(.footnote).foregroundStyle(Cor.fraco)
                    Button("Voltar à tela inicial de fábrica") { Task { await g.pedir(tv, "Voltar à tela inicial de fábrica", [["tipo": "voltar_tela_inicial"], ["tipo": "captura"]]) } }
                        .buttonStyle(.tv(.pri))
                }
            }
            Titulo2(texto: "Remover")
            Caixa {
                Text("Tira a TV do Calivix. Nada muda na TV.").font(.footnote).foregroundStyle(Cor.fraco)
                Button("Remover esta TV") { remover = true }.buttonStyle(.tv(.perigo))
            }
        }
        .onAppear {
            guard !montado else { return }
            montado = true
            nome = tv.nome; local = tv.local ?? ""; endereco = tv.endereco; tailnet = tv.tailnetIp ?? ""; tipo = tv.carro ? "carro" : "tv"
        }
        .alert("Restaurar tudo?", isPresented: $restaurar) {
            Button("Cancelar", role: .cancel) {}
            Button("Restaurar", role: .destructive) { Task { await g.pedir(tv, "Restaurar tudo", [["tipo": "restaurar"], ["tipo": "captura"]]) } }
        } message: { Text("Reativa tudo o que estava ativado antes do Calivix e devolve a tela inicial original.") }
        .alert("Remover \(tv.nome)?", isPresented: $remover) {
            Button("Cancelar", role: .cancel) {}
            Button("Remover", role: .destructive) {
                Task {
                    if await g.fazer("DELETE", "/tvs/\(tv.id)") { if !g.caminho.isEmpty { g.caminho.removeLast() }; await g.atualizar() }
                }
            }
        } message: { Text("O perfil, as tarefas pendentes e a captura serão apagados do servidor. A TV não é alterada.") }
    }

    private func campo(_ rotulo: String, _ v: Binding<String>, _ dica: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(rotulo).font(.caption).foregroundStyle(Cor.fraco)
            TextField(dica, text: v).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }
    private func salvar() async {
        guard let end = TVDados.lerEndereco(endereco) else { g.avisar("Endereço inválido (ex.: 192.168.0.43 ou 192.168.0.4:5188)"); return }
        if await g.fazer("PATCH", "/tvs/\(tv.id)", ["nome": nome, "local": local, "ip": end.ip, "porta": end.porta,
                                                    "tailnetIp": tailnet.trimmingCharacters(in: .whitespaces), "tipo": tipo]) {
            g.avisar("Salvo"); await g.atualizar()
        }
    }
    private func parear() async {
        guard !portaPar.isEmpty, codigo.range(of: "^\\d{6}$", options: .regularExpression) != nil else { g.avisar("Informe a porta de pareamento e o código de 6 dígitos"); return }
        pareando = true; defer { pareando = false }
        struct R: Decodable { let portaConexao: JSONValor? }
        do {
            let r: R = try await g.chamar("POST", "/tvs/\(tv.id)/parear", ["portaPareamento": portaPar, "codigo": codigo], espera: 120)
            g.avisar(r.portaConexao?.numero != nil ? "Pareado. Lendo a TV…" : "Pareado. A leitura fica pendente até a TV voltar ao alcance.")
            portaPar = ""; codigo = ""
            await g.atualizar()
        } catch { g.avisar(error.localizedDescription) }
    }
}
