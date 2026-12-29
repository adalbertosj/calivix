// Presets: conjuntos de ajustes com nome (apps, tela inicial limpa e dock, papéis de parede, limpeza, DNS) que
// viram uma tarefa em qualquer TV. As ações saem do próprio servidor (POST /tvs/api/tvs/:id/preset/:pid),
// com a mesma regra da web.
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct TelaPresets: View {
    @EnvironmentObject var g: GestaoTVs
    @State private var aplicar: Preset?
    @State private var apagar: Preset?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Conjuntos de ajustes prontos para repetir em outras TVs: apps para instalar de uma vez, a tela inicial limpa com o dock, papéis de parede, limpeza e DNS.")
                    .font(.subheadline).foregroundStyle(Cor.fraco)
                Button { g.rascunho = Preset(); g.caminho.append(RotaTV.preset("novo")) } label: { Label("Novo preset", systemImage: "plus") }.buttonStyle(.tv(.pri))
                let ps = g.e?.presets ?? []
                if ps.isEmpty {
                    Caixa {
                        Text("Nenhum preset ainda").font(.headline)
                        Text("Crie um do zero ou, numa TV que já está do seu jeito, use Visão geral › Criar preset desta TV.").font(.footnote).foregroundStyle(Cor.fraco)
                        Fluxo {
                            ForEach(g.e?.tvs ?? []) { t in
                                Button { Task { await criarPresetDaTv(g, t) } } label: { Label("A partir da \(t.nome)", systemImage: "square.stack.3d.up") }.buttonStyle(.tv(pequeno: true))
                            }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                    ForEach(ps) { p in
                        Caixa {
                            Text(p.nome).font(.headline)
                            if !p.descricao.isEmpty { Text(p.descricao).font(.footnote).foregroundStyle(Cor.fraco) }
                            Fluxo { ForEach(p.descricaoCurta.components(separatedBy: " · "), id: \.self) { Selo(texto: $0, tipo: .info) } }
                            Text("Atualizado \(TVDados.quando(p.atualizadoEm))").font(.caption2).foregroundStyle(Cor.fraco)
                            Fluxo {
                                Button("Aplicar numa TV") { aplicar = p }.buttonStyle(.tv(.pri, pequeno: true))
                                Button("Editar") { g.rascunho = nil; g.caminho.append(RotaTV.preset(p.id)) }.buttonStyle(.tv(pequeno: true))
                                Button("Duplicar") {
                                    var c = p; c.id = "novo"; c.nome += " (cópia)"; g.rascunho = c; g.caminho.append(RotaTV.preset("novo"))
                                }.buttonStyle(.tv(pequeno: true))
                                Button("Apagar") { apagar = p }.buttonStyle(.tv(.perigo, pequeno: true))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background { CenaVidro(marca: true).ignoresSafeArea() }
        .navigationTitle("Presets")
        .sheet(item: $aplicar) { p in JanelaAplicarPreset(preset: p, tv: nil).environmentObject(g) }
        .alert("Apagar o preset?", isPresented: Binding(get: { apagar != nil }, set: { if !$0 { apagar = nil } }), presenting: apagar) { p in
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) { Task { if await g.fazer("DELETE", "/presets/\(p.id)") { await g.atualizar() } } }
        } message: { p in Text("“\(p.nome)” deixa de existir. As TVs onde ele já foi aplicado não mudam.") }
    }
}

struct EditorPreset: View {
    @EnvironmentObject var g: GestaoTVs
    let pid: String
    @State private var p = Preset()
    @State private var montado = false
    @State private var outro = ""
    @State private var desativarTexto = ""
    @State private var fotos: [PhotosPickerItem] = []
    @State private var apk = false
    @State private var enviando = false
    @State private var salvando = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Marque só o que o preset deve mudar; o resto da TV fica como está.").font(.subheadline).foregroundStyle(Cor.fraco)
                Caixa {
                    TextField("Nome (ex.: Benilab, Quarto das crianças, TV box nova)", text: $p.nome).textFieldStyle(.roundedBorder)
                    TextField("Descrição (opcional)", text: $p.descricao).textFieldStyle(.roundedBorder)
                }
                secaoApps
                secaoLauncher
                secaoPapeis
                Caixa {
                    HStack { Text("Desativar apps").font(.headline); Spacer(); Text("\(p.desativar.count) pacote(s)").font(.caption).foregroundStyle(Cor.fraco) }
                    Text("Um pacote por linha. Em cada TV só os que existirem nela são desativados, sempre com as travas do CleanYourTV (núcleo do Android e o que a TV precisa ficam de fora).")
                        .font(.caption).foregroundStyle(Cor.fraco)
                    TextEditor(text: $desativarTexto).font(.caption.monospaced()).frame(minHeight: 110).scrollContentBackground(.hidden)
                        .padding(6).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: desativarTexto) { _, t in p.desativar = t.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init) }
                }
                Caixa {
                    Toggle(isOn: Binding(get: { p.dns != nil }, set: { p.dns = $0 ? "" : nil })) { Text("DNS privado").font(.headline) }.tint(Cor.acento)
                    if p.dns != nil {
                        TextField("ex.: dns.adguard-dns.com (vazio = desligar o DNS privado)", text: Binding(get: { p.dns ?? "" }, set: { p.dns = $0.trimmingCharacters(in: .whitespaces) }))
                            .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } else { Text("Desligado: o preset não mexe no DNS.").font(.caption).foregroundStyle(Cor.fraco) }
                }
                Text("Este preset: " + p.descricaoCurta).font(.footnote).foregroundStyle(Cor.fraco)
            }
            .padding(16)
        }
        .background { CenaVidro(marca: true).ignoresSafeArea() }
        .navigationTitle(pid == "novo" ? "Novo preset" : "Editar preset")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if salvando { ProgressView() } else { Button("Salvar") { Task { await salvar() } }.fontWeight(.semibold) }
            }
        }
        .onAppear {
            guard !montado else { return }
            montado = true
            if pid == "novo" { p = g.rascunho ?? Preset() } else if let x = g.e?.presets.first(where: { $0.id == pid }) { p = x }
            desativarTexto = p.desativar.joined(separator: "\n")
            Task { await g.carregarArquivos() }
        }
        .onChange(of: fotos) { _, l in guard !l.isEmpty else { return }; Task { await enviarFotos(l) } }
        .fileImporter(isPresented: $apk, allowedContentTypes: [UTType(filenameExtension: "apk") ?? .data]) { r in
            guard case .success(let url) = r else { return }
            Task { await enviarApk(url) }
        }
    }

    private var secaoApps: some View {
        let outros = p.apps.filter { a in !TVDados.loja.contains { $0.pacote == a } }
        let apks = g.arquivos.filter(\.apk)
        return Caixa {
            HStack { Text("Apps para instalar").font(.headline); Spacer(); Text("\(p.apps.count) escolhido(s)").font(.caption).foregroundStyle(Cor.fraco) }
            Text("Pela Play Store de cada TV, com a conta Google dela. Um app que não estiver disponível numa TV é pulado com aviso.").font(.caption).foregroundStyle(Cor.fraco)
            ForEach(TVDados.tiposLoja, id: \.self) { tipo in
                Text(tipo).font(.caption.weight(.bold)).padding(.top, 4)
                Fluxo {
                    ForEach(TVDados.loja.filter { $0.tipo == tipo }) { a in
                        Escolha(texto: a.nome, marcado: p.apps.contains(a.pacote)) { alternar(&p.apps, a.pacote) }
                    }
                }
            }
            if !outros.isEmpty {
                Text("Outros").font(.caption.weight(.bold)).padding(.top, 4)
                Fluxo { ForEach(outros, id: \.self) { x in Escolha(texto: TVDados.nome(x), marcado: true) { alternar(&p.apps, x) } } }
            }
            HStack {
                TextField("Outro app: link da Play Store ou pacote", text: $outro).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Adicionar") {
                    let x = TVDados.pacoteDe(outro)
                    if !TVDados.pacoteValido(x) { g.avisar("Cole o link da página do app na Play Store ou o nome do pacote"); return }
                    if !p.apps.contains(x) { p.apps.append(x) }; outro = ""
                }.buttonStyle(.tv(pequeno: true))
            }
            if !apks.isEmpty {
                Text("APKs guardados no servidor").font(.caption.weight(.bold)).padding(.top, 4)
                Fluxo { ForEach(apks) { a in Escolha(texto: a.nome, marcado: p.apks.contains(a.arquivo)) { alternar(&p.apks, a.arquivo) } } }
            }
            HStack { Spacer(); Button { apk = true } label: { if enviando { ProgressView() } else { Text("Enviar APK…") } }.buttonStyle(.tv(pequeno: true)).disabled(enviando) }
        }
    }

    private var secaoLauncher: some View {
        let paraDock = (p.apps + TVDados.fixosDock).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.filter { !p.dock.contains($0) }
        return Caixa {
            Toggle(isOn: Binding(get: { p.launcher != nil }, set: { on in
                if on {
                    p.launcher = .objeto(["config": .objeto([:])])
                    p.dock = Array(p.apps.filter { a in TVDados.loja.contains { $0.pacote == a && $0.tipo != "Rede" && $0.tipo != "Ferramentas" } }.prefix(5))
                    p.colunas = 4
                } else { p.launcher = nil }
            })) { Text("Tela inicial limpa").font(.headline) }.tint(Cor.acento)
            Text("Instala o launcher do CleanYourTV (ou atualiza o que já está) e aplica o dock. A tela de fábrica é desativada só depois de o launcher abrir.")
                .font(.caption).foregroundStyle(Cor.fraco)
            if p.launcher != nil {
                Text("Dock (da esquerda para a direita; apps que a TV não tiver ficam de fora)").font(.caption.weight(.bold)).padding(.top, 4)
                EditorDock(dock: $p.dock, nome: TVDados.nome)
                HStack {
                    Menu {
                        ForEach(paraDock, id: \.self) { x in Button(TVDados.nome(x)) { if p.dock.count >= 7 { g.avisar("O dock aceita até 7 apps") } else { p.dock.append(x) } } }
                    } label: { Label("Adicionar ao dock", systemImage: "plus") }.buttonStyle(.tv(pequeno: true))
                    Spacer()
                    Picker("Colunas", selection: $p.colunas) { ForEach(4...7, id: \.self) { Text("\($0) colunas").tag($0) } }.tint(.primary)
                }
            }
        }
    }

    private var secaoPapeis: some View {
        let imagens = g.arquivos.filter { !$0.apk }
        return Caixa {
            HStack { Text("Papéis de parede").font(.headline); Spacer(); Text(p.papeis.map { "\($0.arquivos.count) escolhido(s)" } ?? "nenhum").font(.caption).foregroundStyle(Cor.fraco) }
            Text("Toque para escolher (a ordem do toque é a ordem na TV). Vídeos viram papel animado. Precisa da tela inicial limpa na TV.").font(.caption).foregroundStyle(Cor.fraco)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(imagens) { a in
                    let i = p.papeis?.arquivos.firstIndex(of: a.arquivo)
                    Button { alternarPapel(a.arquivo) } label: {
                        ZStack(alignment: .topLeading) {
                            Group {
                                if a.video { ZStack { Color.black.opacity(0.4); Image(systemName: "play.rectangle.fill").font(.title).foregroundStyle(Cor.fraco) } }
                                else { AsyncImage(url: g.arquivoURL(a.arquivo)) { f in if let im = f.image { im.resizable().scaledToFill() } else { Color.black.opacity(0.3) } } }
                            }
                            .frame(height: 68).frame(maxWidth: .infinity).clipped()
                            if let i { Text("\(i + 1)").font(.caption.weight(.bold)).padding(5).background(Cor.acento, in: Circle()).foregroundStyle(.black).padding(4) }
                            Text((a.video ? "▶ " : "") + a.nome).font(.caption2).lineLimit(1).padding(3).frame(maxWidth: .infinity, alignment: .leading)
                                .background(.black.opacity(0.55)).frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        .frame(height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(i != nil ? Cor.acento : Cor.linha, lineWidth: i != nil ? 2 : 1))
                    }.buttonStyle(.plain)
                }
            }
            if p.papeis != nil {
                Picker("Trocar", selection: Binding(get: { p.papeis?.minutos ?? 30 }, set: { p.papeis?.minutos = $0 })) {
                    ForEach([(0, "uma vez por dia"), (15, "a cada 15 min"), (30, "a cada 30 min"), (60, "a cada hora"), (180, "a cada 3 horas")], id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Ordem", selection: Binding(get: { p.papeis?.ordem ?? "sequential" }, set: { p.papeis?.ordem = $0 })) {
                    Text("em sequência").tag("sequential"); Text("aleatória").tag("shuffle")
                }
                Toggle("Substituir os que já estão na TV", isOn: Binding(get: { p.papeis?.substituir ?? true }, set: { p.papeis?.substituir = $0 })).tint(Cor.acento)
            }
            HStack {
                Spacer()
                if enviando { ProgressView() }
                PhotosPicker(selection: $fotos, matching: .any(of: [.images, .videos]), photoLibrary: .shared()) { Text("Enviar fotos ou vídeos…") }
                    .buttonStyle(.tv(pequeno: true)).disabled(enviando)
            }
        }
    }

    private func alternar(_ l: inout [String], _ x: String) { if let i = l.firstIndex(of: x) { l.remove(at: i) } else { l.append(x) } }
    private func alternarPapel(_ a: String) {
        var pp = p.papeis ?? Papeis(arquivos: [])
        alternar(&pp.arquivos, a)
        p.papeis = pp.arquivos.isEmpty ? nil : pp
    }
    private func enviarFotos(_ l: [PhotosPickerItem]) async {
        enviando = true; defer { enviando = false; fotos = [] }
        g.avisar("Preparando \(l.count) arquivo(s)…")
        do {
            let novos = try await g.enviarPapeis(l)
            var pp = p.papeis ?? Papeis(arquivos: [])
            pp.arquivos += novos
            p.papeis = pp.arquivos.isEmpty ? nil : pp
        } catch { g.avisar("Não deu para enviar: " + error.localizedDescription) }
    }
    private func enviarApk(_ url: URL) async {
        enviando = true; defer { enviando = false }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            g.avisar("Enviando \(url.lastPathComponent)…")
            let a = try await g.enviarArquivo(nome: url.lastPathComponent, dados: try Data(contentsOf: url))
            p.apks.append(a); await g.carregarArquivos()
        } catch { g.avisar(error.localizedDescription) }
    }
    private func salvar() async {
        guard !p.nome.trimmingCharacters(in: .whitespaces).isEmpty else { g.avisar("Dê um nome ao preset"); return }
        let ruins = p.desativar.filter { !TVDados.pacoteValido($0) }
        guard ruins.isEmpty else { g.avisar("Pacote inválido: " + ruins.joined(separator: ", ")); return }
        salvando = true; defer { salvando = false }
        do {
            let salvo: Preset = pid == "novo" ? try await g.chamar("POST", "/presets", p.corpo) : try await g.chamar("PATCH", "/presets/\(pid)", p.corpo)
            g.rascunho = nil
            g.avisar("Preset “\(salvo.nome)” salvo")
            await g.atualizar()
            if !g.caminho.isEmpty { g.caminho.removeLast() }
        } catch { g.avisar(error.localizedDescription) }
    }
}

/// Escolhe a TV (vindo da lista de presets) ou o preset (vindo da TV), e as partes a aplicar
struct JanelaAplicarPreset: View {
    @EnvironmentObject var g: GestaoTVs
    @Environment(\.dismiss) private var fechar
    let preset: Preset?
    let tv: TV?
    @State private var pid = ""
    @State private var tvId = ""
    @State private var pular: [String: Bool] = [:]
    @State private var apps: Set<String> = []
    @State private var indo = false

    var body: some View {
        NavigationStack {
            Form {
                if let e = g.e, let p = e.presets.first(where: { $0.id == pid }) ?? e.presets.first, let alvo = e.tvs.first(where: { $0.id == tvId }) ?? e.tvs.first {
                    conteudo(e, p, alvo)
                } else {
                    Text(g.e?.tvs.isEmpty ?? true ? "Cadastre uma TV primeiro" : "Crie um preset primeiro")
                }
            }
            .navigationTitle("Aplicar preset").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } } }
            .onAppear {
                pid = preset?.id ?? g.e?.presets.first?.id ?? ""
                tvId = tv?.id ?? g.e?.tvs.first?.id ?? ""
                reiniciar()
            }
        }
    }

    private func reiniciar() {
        let p = g.e?.presets.first { $0.id == pid }
        apps = Set(p?.apps ?? [])
        pular = (g.tv(tvId)?.carro ?? false) ? ["launcher": true] : [:]
    }

    @ViewBuilder
    private func conteudo(_ e: EstadoTVs, _ p: Preset, _ alvo: TV) -> some View {
        let carro = alvo.carro
        let tem = Set(alvo.inventario?.pacotes ?? [])
        let fotos = (p.papeis?.arquivos ?? []).filter { !$0.lowercased().hasSuffix(".mp4") }.count
        let partes: [(String, String)] = [
            ("apps", p.apps.isEmpty ? "" : "Instalar \(p.apps.count) app(s) pela Play Store"),
            ("apks", p.apks.isEmpty ? "" : "Instalar \(p.apks.count) APK(s)"),
            ("desativar", p.desativar.isEmpty ? "" : "Desativar \(p.desativar.count) pacote(s)"),
            ("launcher", p.launcher == nil ? "" : carro ? "Testar a tela inicial limpa (a de fábrica fica instalada; dá para voltar)" : "Tela inicial limpa e dock"),
            ("papeis", p.papeis == nil ? "" : carro ? "\(fotos) papel(éis) no fundo do sistema (a tela inicial de fábrica fica)" : "\(p.papeis!.arquivos.count) papel(éis) de parede"),
            ("dns", p.dns == nil ? "" : (p.dns!.isEmpty ? "Desligar o DNS privado" : "DNS privado " + p.dns!)),
        ].filter { !$0.1.isEmpty }
        Section {
            Picker("Preset", selection: $pid) { ForEach(e.presets) { Text($0.nome).tag($0.id) } }
            Picker("TV", selection: $tvId) { ForEach(e.tvs) { Text($0.nome).tag($0.id) } }
        }
        .onChange(of: pid) { _, _ in reiniciar() }
        .onChange(of: tvId) { _, _ in if g.tv(tvId)?.carro ?? false { pular["launcher"] = true } }
        Section {
            ForEach(partes, id: \.0) { (k, t) in
                Toggle(t, isOn: Binding(get: { !(pular[k] ?? false) }, set: { pular[k] = !$0 })).tint(Cor.acento)
            }
        } footer: {
            Text("Apps que não estiverem disponíveis nesta TV são pulados com aviso; o resto continua.")
        }
        if !p.apps.isEmpty && !(pular["apps"] ?? false) {
            Section("Apps (desmarque os que não quer nesta TV)") {
                Fluxo {
                    ForEach(p.apps, id: \.self) { x in
                        if tem.contains(x) { Selo(texto: TVDados.nome(x) + " ✓", tipo: .ok) }
                        else { Escolha(texto: TVDados.nome(x), marcado: apps.contains(x)) { if apps.contains(x) { apps.remove(x) } else { apps.insert(x) } } }
                    }
                }
            }
        }
        if carro {
            Section { Text("Box de carro: a tela inicial de fábrica é quem se ajusta ao painel, então ela não é trocada nem desativada." + (p.papeis != nil && fotos < p.papeis!.arquivos.count ? " Os papéis animados ficam de fora (o fundo do sistema só mostra imagens)." : "")).font(.footnote) }
        } else if p.papeis != nil && !(pular["papeis"] ?? false) && p.launcher == nil && !alvo.perfil.launcherInstalado {
            Section { Text("⚠ Papéis de parede precisam da tela inicial limpa, que esta TV ainda não tem.").font(.footnote) }
        }
        Section {
            Button { Task { await aplicar(p, alvo, tem) } } label: {
                HStack { Spacer(); if indo { ProgressView() } else { Text("Aplicar na \(alvo.nome)").fontWeight(.semibold) }; Spacer() }
            }.disabled(indo)
        }
    }

    private func aplicar(_ p: Preset, _ alvo: TV, _ tem: Set<String>) async {
        var op: [String: Any] = [:]
        for (k, v) in pular where v { op[k] = false }
        if !(pular["apps"] ?? false) { op["apps"] = Array(apps).filter { !tem.contains($0) } }
        if alvo.carro && !(pular["launcher"] ?? false) { op["launcher"] = "testar" }
        indo = true; defer { indo = false }
        do {
            let _: Tarefa = try await g.chamar("POST", "/tvs/\(alvo.id)/preset/\(p.id)", op)
            g.avisar("Pedido guardado. O servidor aplica agora se alcançar a TV; senão, aplica assim que ela voltar ao alcance.", segundos: 5)
            await g.atualizar()
            fechar()
            g.caminho.append(RotaTV.tv(alvo.id))
        } catch { g.avisar(error.localizedDescription) }
    }
}

// ---------- Claude ----------
struct TelaClaude: View {
    @EnvironmentObject var g: GestaoTVs
    @State private var texto = ""
    @State private var tvId = ""
    @State private var token: String?
    @State private var novoToken = false
    @FocusState private var foco: Bool
    static let exemplos = ["Deixe a TV da Sala mais rápida", "Crie um app de relógio para a TV", "O que dá para desativar ainda?"]
    static let status = ["novo": "aguardando o Claude", "em_andamento": "o Claude está trabalhando", "feito": "feito", "recusado": "não feito"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Escreva ou dite (microfone do teclado) o que quer na TV — um ajuste, uma dúvida ou até um app novo. O pedido vai para o servidor e o Claude, conectado ao Calivix, executa e responde aqui.")
                    .font(.subheadline).foregroundStyle(Cor.fraco)
                Caixa {
                    Picker("Para qual TV?", selection: $tvId) {
                        Text("Qualquer / nenhuma").tag("")
                        ForEach(g.e?.tvs ?? []) { Text($0.nome).tag($0.id) }
                    }.tint(.primary)
                    TextEditor(text: $texto).focused($foco).frame(minHeight: 100).scrollContentBackground(.hidden)
                        .padding(6).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                    Fluxo { ForEach(Self.exemplos, id: \.self) { s in Button(s) { texto = s }.buttonStyle(.tv(pequeno: true)) } }
                    HStack { Spacer(); Button { Task { await enviar() } } label: { Label("Enviar", systemImage: "paperplane") }.buttonStyle(.tv(.grad)) }
                }
                Titulo2(texto: "Pedidos")
                let peds = (g.e?.pedidos ?? []).reversed()
                if peds.isEmpty { Text("Nenhum pedido ainda.").font(.footnote).foregroundStyle(Cor.fraco) }
                ForEach(Array(peds)) { p in
                    Caixa(padding: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(p.texto).font(.subheadline.weight(.semibold))
                                Text([p.tvId.flatMap { g.tv($0)?.nome }, g.nomeAparelho(p.origem), TVDados.quando(p.criadoEm)].compactMap { $0 }.joined(separator: " · ")
                                     + " · " + (Self.status[p.status] ?? p.status)).font(.caption).foregroundStyle(Cor.fraco)
                                if let r = p.resposta { Text(r).font(.footnote).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 8)) }
                            }
                            Spacer()
                            Button { Task { if await g.fazer("DELETE", "/pedidos/\(p.id)") { await g.atualizar() } } } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).foregroundStyle(Cor.fraco).accessibilityLabel("Apagar")
                        }
                    }
                }
                Titulo2(texto: "Conectar o Claude")
                Caixa {
                    if let token {
                        let cmd = "claude mcp add --transport http calivix \(g.api.servidor)/mcp --header \"Authorization: Bearer \(token)\""
                        Text("No Claude Code (Mac), rode uma vez este comando. Depois, numa conversa, diga \"atenda os pedidos do Calivix\" — ou deixe um /loop verificando os pedidos novos.")
                            .font(.footnote).foregroundStyle(Cor.fraco)
                        Text(cmd).font(.caption.monospaced()).textSelection(.enabled).padding(8).background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                        HStack {
                            Button("Copiar") { UIPasteboard.general.string = cmd; g.avisar("Copiado") }.buttonStyle(.tv(pequeno: true))
                            Button("Gerar token novo") { novoToken = true }.buttonStyle(.tv(.perigo, pequeno: true))
                        }
                    } else { Text("Carregando…").font(.footnote).foregroundStyle(Cor.fraco) }
                }
            }
            .padding(16)
        }
        .background { CenaVidro(marca: true).ignoresSafeArea() }
        .navigationTitle("Pedir ao Claude")
        .task { await lerToken() }
        .alert("Gerar token novo?", isPresented: $novoToken) {
            Button("Cancelar", role: .cancel) {}
            Button("Gerar", role: .destructive) { Task { await g.fazer("POST", "/claude/novo-token"); await lerToken() } }
        } message: { Text("O comando antigo deixa de funcionar e o Claude precisa ser conectado de novo.") }
    }
    private func lerToken() async {
        struct R: Decodable { let token: String? }
        token = ((try? await g.chamar("GET", "/claude")) as R?)?.token
    }
    private func enviar() async {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { g.avisar("Escreva ou dite o pedido"); return }
        if await g.fazer("POST", "/pedidos", ["texto": t, "tvId": tvId.isEmpty ? NSNull() : tvId]) {
            texto = ""; foco = false; g.avisar("Pedido enviado ao Claude"); await g.atualizar()
        }
    }
}
