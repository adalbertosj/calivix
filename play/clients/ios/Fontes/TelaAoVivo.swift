// Aba Ao vivo (Na Mão no iPad, em NaMao.swift) › No Ar: as placas ligadas no Umbrel. A lista é só deste aparelho (começa vazia; "Adicionar placa"
// mostra as do Umbrel e só deixa adicionar as livres). Nomes e qualidade valem para todos os aparelhos.
// Mesma lógica de desenharNoAr() em play/server/public/app/aovivo.js.
import SwiftUI
import ControleRemoto

/// Aba Ao vivo: no iPad, Na Mão (placa ligada nele) e No Ar (placas do servidor); no iPhone, só No Ar
struct AbaAoVivo: View {
    @AppStorage("aovivo.sub") private var sub = "mao"
    var body: some View {
        if PlacasLocais.disponivel {
            VStack(spacing: 16) {
                Picker("Ao vivo", selection: $sub) {
                    Text("Na Mão").tag("mao")
                    Text("No Ar").tag("ar")
                }
                .pickerStyle(.segmented).frame(maxWidth: 360)
                if sub == "mao" { AbaNaMao() } else { AbaNoAr() }
            }
            .frame(maxWidth: .infinity)
        } else {
            AbaNoAr()
        }
    }
}

struct AbaNoAr: View {
    @EnvironmentObject var estado: Estado
    @AppStorage("noar.lista") private var listaGuardada = "[]"
    @State private var lista: ListaAr?
    @State private var erro: String?
    @State private var adicionar = false
    @State private var renomear: FonteAr?
    @State private var novoNome = ""
    @State private var qualidade: FonteAr?
    @State private var editarGrupo: EdicaoGrupoAr?

    private var escolhidas: [String] { (try? JSONDecoder().decode([String].self, from: Data(listaGuardada.utf8))) ?? [] }
    private func guardar(_ v: [String]) {
        var vistos = Set<String>()
        let u = v.filter { vistos.insert($0).inserted }
        listaGuardada = String(decoding: (try? JSONEncoder().encode(u)) ?? Data("[]".utf8), as: UTF8.self)
    }

    var body: some View {
        VStack(spacing: 12) {
            if let l = lista {
                if !l.disponivel {
                    Vazio(texto: "A transmissão pelo servidor não está funcionando.", detalhe: l.motivo)
                } else if l.fontes.isEmpty {
                    Vazio(texto: "Nenhuma placa ou câmera no servidor.", detalhe: "Ligue a placa numa porta USB do servidor: ela aparece aqui sozinha, para todos os seus aparelhos.")
                    Button("Adicionar câmera…") { adicionar = true }.botaoSistema(principal: true)
                } else {
                    let minhas = escolhidas
                    let naLista = l.fontes.filter { minhas.contains($0.id) }
                    let fora = l.fontes.filter { !minhas.contains($0.id) }
                    if naLista.isEmpty {
                        Vazio(texto: "Nada na sua lista ainda.", detalhe: "Toque em Adicionar para escolher entre as placas ligadas no servidor, câmeras de outros aplicativos e câmeras de rede.").padding(.top, -30)
                    }
                    // 2.0.65: em grupos, na ordem deles; no fim, as que não estão em nenhum
                    let grupos = (l.grupos ?? []).filter { g in naLista.contains { $0.grupo == g.id } }
                    let soltas = naLista.filter { f in !grupos.contains { $0.id == f.grupo } }
                    // 2.0.66: cada grupo num painel, com uma das cores da marca
                    VStack(spacing: 34) {
                        ForEach(Array(grupos.enumerated()), id: \.element.id) { i, g in
                            let dele = naLista.filter { $0.grupo == g.id }
                            PainelGrupoAr(nome: g.nome, quantas: dele.count, posicao: i, editar: { editarGrupo = EdicaoGrupoAr(grupo: g, marcadas: dele.map(\.id)) }) { gradeAr(dele, l) }
                        }
                        if grupos.isEmpty { gradeAr(soltas, l) }
                        else if !soltas.isEmpty { PainelGrupoAr(nome: "Sem grupo", quantas: soltas.count, posicao: nil, editar: nil) { gradeAr(soltas, l) } }
                    }
                    .padding(.vertical, grupos.isEmpty ? 0 : 10)
                    Group {
                        Button { adicionar = true } label: {
                            Label(fora.isEmpty ? "Adicionar placa ou câmera" : "Adicionar placa ou câmera (\(fora.count))", systemImage: "plus").frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        #if targetEnvironment(macCatalyst)
                        .buttonStyle(.tv(naLista.isEmpty ? .pri : .comum, pequeno: true))
                        #else
                        .buttonStyle(.bordered).tint(naLista.isEmpty ? Cor.acento : .white)
                        #endif
                    }
                    if l.grupos != nil && naLista.count > 1 {
                        Button { editarGrupo = EdicaoGrupoAr(grupo: nil, marcadas: []) } label: { Label("Novo grupo…", systemImage: "rectangle.3.group") }
                            .font(.subheadline)
                    }
                    Text("A lista é só deste aparelho. Os nomes, os grupos e a qualidade valem para todos os seus aparelhos.")
                        .font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                }
            } else if let e = erro {
                Vazio(texto: "Não deu para falar com o servidor.", detalhe: e)
            } else {
                Vazio(texto: "Procurando placas e câmeras…")
            }
        }
        // a lista acompanha as placas (ligadas, desligadas, ocupadas) a cada 5 s
        .task {
            while !Task.isCancelled {
                if !estado.mostrarPlayer { await carregar() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .sheet(isPresented: $adicionar) {
            AdicionarAr(lista: lista, escolhidas: escolhidas, guardar: guardar, carregar: carregar) { adicionar = false }.environmentObject(estado)
        }
        .sheet(item: $editarGrupo) { e in
            JanelaGrupoAr(edicao: e, fontes: (lista?.fontes ?? []).filter { escolhidas.contains($0.id) }, grupos: lista?.grupos ?? [], carregar: carregar)
                .environmentObject(estado)
        }
        .sheet(item: $qualidade) { f in
            JanelaQualidade(fonte: f, qualidades: lista?.qualidades ?? []) { r in atualizar(r) }
                .environmentObject(estado)
        }
        .alert("Renomear", isPresented: Binding(get: { renomear != nil }, set: { if !$0 { renomear = nil } })) {
            TextField(renomear?.nomeOriginal ?? "Nome", text: $novoNome)
            Button("Cancelar", role: .cancel) {}
            Button(deOutroApp(renomear) ? "Usar o original" : "Usar o de fábrica") { if let f = renomear { salvarNome(f, "") } }
            Button("Salvar") { if let f = renomear { salvarNome(f, novoNome) } }
        } message: {
            if let f = renomear, deOutroApp(f) { Text("O nome vale para todos os seus aparelhos. Em \(f.origem ?? ""), ela continua como “\(f.nomeOriginal)”.") }
            else { Text("O nome vale para todos os seus aparelhos.") }
        }
    }

    private func deOutroApp(_ f: FonteAr?) -> Bool { f?.origem != nil && f?.origem != "Câmera de rede" }

    private func carregar() async {
        do { lista = try await estado.api.listaAr(); erro = nil }
        catch { if lista == nil { erro = error.localizedDescription } }
    }

    private func atualizar(_ f: FonteAr) {
        if let l = lista, let i = l.fontes.firstIndex(where: { $0.id == f.id }) {
            var fs = l.fontes; fs[i] = f
            lista = ListaAr(disponivel: l.disponivel, motivo: l.motivo, qualidades: l.qualidades, fontes: fs, conexoes: l.conexoes, rede: l.rede, grupos: l.grupos)
        }
        if estado.noAr?.fonte.id == f.id { estado.noAr?.mudou(f) }
    }

    private func salvarNome(_ f: FonteAr, _ nome: String) {
        Task {
            do { atualizar(try await estado.api.alterarAr(f.id, ["nome": nome.trimmingCharacters(in: .whitespaces)])) }
            catch { estado.mostrar(error) }
        }
    }

    private func mover(_ f: FonteAr, _ grupo: String) {
        Task {
            do { atualizar(try await estado.api.alterarAr(f.id, ["grupo": grupo])); await carregar() }
            catch { estado.mostrar(error) }
        }
    }

    private func gradeAr(_ fontes: [FonteAr], _ l: ListaAr) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14, alignment: .top)], spacing: 18) {
            ForEach(fontes) { f in cartao(f, l) }
        }
    }

    /// Cartão como o dos vídeos: a miniatura com o que está passando na placa agora, o nome e o menu "…"
    private func cartao(_ f: FonteAr, _ l: ListaAr) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            QuadroPlaca(id: f.id, ocupada: f.ocupada)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        Text(f.ocupada ? "EM USO" : "AO VIVO").font(.caption2.weight(.bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(f.ocupada ? Color.gray : Color.red, in: RoundedRectangle(cornerRadius: 5))
                        if f.assistindo > 0 {
                            Label("\(f.assistindo)", systemImage: "eye.fill").font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .foregroundStyle(.white).padding(8)
                }
                .overlay {
                    if !f.ocupada {
                        Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                            .frame(width: 52, height: 52).vidro(Circle(), sobreImagem: true)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    Menu {
                        Button { novoNome = f.nome; renomear = f } label: { Label("Renomear", systemImage: "pencil") }
                        if !f.ocupada { Button { qualidade = f } label: { Label("Qualidade", systemImage: "slider.horizontal.3") } }
                        if let grupos = l.grupos {
                            Menu {
                                ForEach(grupos) { g in
                                    Button { mover(f, g.id) } label: { if f.grupo == g.id { Label(g.nome, systemImage: "checkmark") } else { Text(g.nome) } }
                                }
                                if f.grupo != nil { Button("Sem grupo") { mover(f, "") } }
                                Button { editarGrupo = EdicaoGrupoAr(grupo: nil, marcadas: [f.id]) } label: { Label("Novo grupo…", systemImage: "plus") }
                            } label: { Label("Grupo", systemImage: "rectangle.3.group") }
                        }
                        Button(role: .destructive) { guardar(escolhidas.filter { $0 != f.id }) } label: { Label("Tirar da lista", systemImage: "minus.circle") }
                    } label: {
                        Image(systemName: "ellipsis").font(.body.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 30).background(.black.opacity(0.55), in: Capsule()).padding(6)
                    }
                }
            Text(f.nome).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(f.ocupada ? emUsoAr : f.descricao(l.qualidades))
                .font(.caption).foregroundStyle(Cor.fraco).lineLimit(2)
        }
        .contentShape(Rectangle())
        .onTapGesture { if !f.ocupada { estado.abrirNoAr(f, qualidades: l.qualidades) } }
        .opacity(f.ocupada ? 0.6 : 1)
    }
}

private let emUsoAr = "Em uso por outro aplicativo do servidor. Se ele compartilhar câmeras, peça acesso em Adicionar."

extension ListaAr {
    init(disponivel: Bool, motivo: String?, qualidades: [QualidadeAr], fontes: [FonteAr], conexoes: [ConexaoAr]?, rede: [CameraRedeAr], grupos: [GrupoAr]?) {
        self.conexoes = conexoes; self.rede = rede; self.grupos = grupos
        self.disponivel = disponivel; self.motivo = motivo; self.qualidades = qualidades; self.fontes = fontes
    }
}

/// Adicionar: placas e câmeras fora da lista deste aparelho, aplicativos do servidor que compartilham câmeras,
/// outro servidor e câmeras de rede
struct AdicionarAr: View {
    let lista: ListaAr?
    let escolhidas: [String]
    let guardar: ([String]) -> Void
    let carregar: () async -> Void
    let fechar: () -> Void
    @EnvironmentObject var estado: Estado
    @State private var aplicativos: [AplicativoAr]?
    @State private var indo = false

    var body: some View {
        NavigationStack {
            List {
                let fora = (lista?.fontes ?? []).filter { !escolhidas.contains($0.id) }
                Section {
                    if fora.isEmpty {
                        Text((lista?.fontes ?? []).isEmpty ? "Nenhuma placa ou câmera ligada no servidor." : "Todas as placas e câmeras já estão na sua lista.").foregroundStyle(Cor.fraco)
                    }
                    ForEach(fora) { f in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.nome).font(.headline)
                                Text(f.ocupada ? emUsoAr : f.descricao(lista?.qualidades ?? [])).font(.caption).foregroundStyle(Cor.fraco)
                            }
                            Spacer()
                            if !f.ocupada { Button("Adicionar") { guardar(escolhidas + [f.id]) }.botaoSistema(principal: true) }
                        }
                        .opacity(f.ocupada ? 0.6 : 1)
                    }
                }
                if let conexoes = lista?.conexoes {
                    let novos = (aplicativos ?? []).filter { a in !conexoes.contains { $0.id == a.id } }
                    if !conexoes.isEmpty || !novos.isEmpty || aplicativos == nil {
                        Section("Câmeras de outros aplicativos") {
                            ForEach(conexoes) { c in conexao(c) }
                            ForEach(novos) { a in
                                LinhaAplicativoAr(app: a.app, servidor: a.servidor, detalhe: "Compartilha câmeras. Quem administra \(a.app) precisa aprovar.") {
                                    Button("Pedir acesso") { fazer { _ = try await estado.api.pedirAcessoAr(a.id) } }.botaoSistema(principal: true).disabled(indo)
                                }
                            }
                            if aplicativos == nil { Text("Procurando câmeras compartilhadas neste servidor…").font(.footnote).foregroundStyle(Cor.fraco) }
                        }
                    }
                    if let rede = lista?.rede, !rede.isEmpty {
                        Section("Câmeras de rede") {
                            ForEach(rede) { r in
                                LinhaAplicativoAr(app: r.nome, servidor: "", detalhe: r.endereco) {
                                    Button("Remover", role: .destructive) { fazer { _ = try await estado.api.removerRedeAr(r.id) } }.buttonStyle(.borderless).disabled(indo)
                                }
                            }
                        }
                    }
                    Section {
                        NavigationLink { OutroServidorAr(aoMudar: carregar).environmentObject(estado) } label: { Label("Outro servidor", systemImage: "server.rack") }
                        NavigationLink {
                            NovaCameraRedeAr { id in guardar(escolhidas + [id]); await carregar() }.environmentObject(estado)
                        } label: { Label("Câmera de rede", systemImage: "web.camera") }
                    }
                }
            }
            .navigationTitle("Adicionar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Pronto", action: fechar) } }
            .task { aplicativos = (try? await estado.api.procurarAr()) ?? [] }
            // acompanha as placas que ficam livres e os pedidos aprovados enquanto está aberta
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); await carregar() } }
        }
        .presentationDetents([.medium, .large])
    }

    private func conexao(_ c: ConexaoAr) -> some View {
        let detalhe = c.estado == "pendente" ? "Aprove o pedido em \(c.app). Confira o código \(c.codigo ?? "")."
            : !c.erro.isEmpty ? c.erro : c.cameras == 1 ? "1 câmera no No Ar" : "\(c.cameras) câmeras no No Ar"
        return LinhaAplicativoAr(app: c.app, servidor: c.servidor, detalhe: detalhe) {
            HStack {
                if !["ligada", "pendente"].contains(c.estado) {
                    Button("Pedir de novo") { fazer { _ = try await estado.api.pedirAcessoAr(c.id) } }.botaoSistema(principal: true)
                }
                Button(c.estado == "ligada" ? "Desconectar" : c.estado == "pendente" ? "Cancelar" : "Remover", role: .destructive) { fazer { _ = try await estado.api.desconectarAr(c.id) } }.buttonStyle(.borderless)
            }
            .disabled(indo)
        }
    }

    private func fazer(_ acao: @escaping () async throws -> Void) {
        indo = true
        Task {
            do { try await acao(); await carregar() } catch { estado.mostrar(error) }
            indo = false
        }
    }
}

private struct LinhaAplicativoAr<B: View>: View {
    let app: String
    let servidor: String
    let detalhe: String
    @ViewBuilder let botoes: () -> B
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(servidor.isEmpty ? app : "\(app) · \(servidor)").font(.headline)
                Text(detalhe).font(.caption).foregroundStyle(Cor.fraco)
            }
            Spacer()
            botoes()
        }
    }
}

/// Câmeras compartilhadas por aplicativos de outro servidor: basta o endereço; o acesso é aprovado por lá
struct OutroServidorAr: View {
    let aoMudar: () async -> Void
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var voltar
    @State private var endereco = ""
    @State private var achados: [AplicativoAr]?
    @State private var indo = false

    var body: some View {
        List {
            Section {
                TextField("192.168.0.10", text: $endereco).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(procurar)
                Button(indo ? "Procurando…" : "Procurar", action: procurar).disabled(indo || endereco.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Endereço do servidor") } footer: { Text("O Calivix procura os aplicativos que compartilham câmeras nesse servidor.") }
            if let l = achados {
                Section {
                    if l.isEmpty { Text("Nenhum aplicativo desse servidor está compartilhando câmeras. Veja se o compartilhamento está ligado nele.").foregroundStyle(Cor.fraco) }
                    ForEach(l) { a in
                        LinhaAplicativoAr(app: a.app, servidor: a.servidor, detalhe: a.estado == "ligada" ? "Já conectado." : "Quem administra \(a.app) precisa aprovar.") {
                            if a.estado != "ligada" { Button("Pedir acesso") { pedir(a) }.botaoSistema(principal: true).disabled(indo) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Outro servidor")
    }
    private func procurar() {
        guard !indo else { return }
        indo = true; achados = nil
        Task { do { achados = try await estado.api.procurarAr(endereco) } catch { estado.mostrar(error) }; indo = false }
    }
    private func pedir(_ a: AplicativoAr) {
        indo = true
        Task { do { _ = try await estado.api.pedirAcessoAr(a.id); await aoMudar(); voltar() } catch { estado.mostrar(error) }; indo = false }
    }
}

/// Câmera de rede de qualquer marca: ONVIF pelo endereço dela, ou o endereço RTSP completo
struct NovaCameraRedeAr: View {
    let aoAdicionar: (String) async -> Void
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var voltar
    @State private var endereco = ""
    @State private var usuario = ""
    @State private var senha = ""
    @State private var nome = ""
    @State private var indo = false

    var body: some View {
        List {
            Section {
                TextField("192.168.0.20 ou rtsp://…", text: $endereco).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Usuário", text: $usuario).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Senha", text: $senha)
                TextField("Nome, ex.: Entrada", text: $nome)
            } footer: { Text("Para câmeras com ONVIF, basta o endereço dela. Nas outras, use o endereço RTSP completo, que está no manual.") }
            Button(indo ? "Testando a câmera…" : "Adicionar") {
                indo = true
                Task {
                    do {
                        let r = try await estado.api.adicionarRedeAr(["endereco": endereco, "usuario": usuario, "senha": senha, "nome": nome])
                        if let id = r.nova { await aoAdicionar(id) }
                        voltar()
                    } catch { estado.mostrar(error) }
                    indo = false
                }
            }
            .disabled(indo || endereco.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .navigationTitle("Câmera de rede")
    }
}

/// rosa, âmbar e ciano da marca (marca/identidade.py), na ordem da tela: grupos vizinhos nunca têm a mesma cor
private let coresGrupoAr = [Color(red: 0.957, green: 0.247, blue: 0.369), Color(red: 0.961, green: 0.620, blue: 0.043), Color(red: 0.133, green: 0.827, blue: 0.933)]

/// Um grupo da aba No Ar: painel próprio, com a cor dele no brilho do canto e na borda, e o nome em letra redonda e
/// degradê, como o nome do Calivix
struct PainelGrupoAr<C: View>: View {
    let nome: String
    let quantas: Int
    /// A posição do grupo na tela; nil = as transmissões sem grupo, num painel neutro
    let posicao: Int?
    let editar: (() -> Void)?
    @ViewBuilder let conteudo: () -> C

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let tom = posicao.map { coresGrupoAr[$0 % 3] } ?? Color(red: 0.39, green: 0.45, blue: 0.55)
        let tom2 = posicao.map { coresGrupoAr[($0 + 1) % 3] } ?? Color(red: 0.80, green: 0.84, blue: 0.88)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(nome).font(.system(posicao == nil ? .title2 : .title, design: .rounded).weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(LinearGradient(colors: [tom, tom2], startPoint: .leading, endPoint: .trailing))
                        .accessibilityAddTraits(.isHeader)
                    Text(quantas == 1 ? "1 transmissão" : "\(quantas) transmissões").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 8)
                if let editar {
                    Button(action: editar) {
                        Text("Editar").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(.white.opacity(0.1), in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Editar o grupo \(nome)")
                }
            }
            conteudo()
        }
        .padding(16)
        .background {
            forma.fill(Color(red: 0.059, green: 0.082, blue: 0.188).opacity(0.7))
                .overlay { forma.fill(LinearGradient(colors: [tom.opacity(posicao == nil ? 0.10 : 0.24), .clear], startPoint: .topLeading, endPoint: .center)) }
        }
        .overlay { forma.strokeBorder(LinearGradient(colors: [tom.opacity(0.65), tom.opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
    }
}

/// O grupo aberto para editar; grupo nil = novo
struct EdicaoGrupoAr: Identifiable { let id = UUID(); let grupo: GrupoAr?; let marcadas: [String] }

/// Criar ou editar um grupo da aba No Ar: nome, transmissões e posição (guardado no servidor, igual em todos os aparelhos)
struct JanelaGrupoAr: View {
    let edicao: EdicaoGrupoAr
    let fontes: [FonteAr]
    let grupos: [GrupoAr]
    let carregar: () async -> Void
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var fechar
    @State private var nome: String
    @State private var marcadas: Set<String>
    @State private var indo = false

    init(edicao: EdicaoGrupoAr, fontes: [FonteAr], grupos: [GrupoAr], carregar: @escaping () async -> Void) {
        self.edicao = edicao; self.fontes = fontes; self.grupos = grupos; self.carregar = carregar
        _nome = State(initialValue: edicao.grupo?.nome ?? "")
        _marcadas = State(initialValue: Set(edicao.marcadas))
    }

    /// Os grupos que aparecem neste aparelho, na ordem da tela
    private var visiveis: [String] { grupos.filter { g in fontes.contains { $0.grupo == g.id } }.map(\.id) }

    var body: some View {
        NavigationStack {
            List {
                Section("Nome") { TextField("Casa", text: $nome) }
                Section("Transmissões") {
                    ForEach(fontes) { f in
                        Button { if marcadas.remove(f.id) == nil { marcadas.insert(f.id) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.nome).foregroundStyle(.white)
                                    if f.grupo != edicao.grupo?.id, let g = grupos.first(where: { $0.id == f.grupo }) {
                                        Text("Hoje em \(g.nome)").font(.caption).foregroundStyle(Cor.fraco)
                                    }
                                }
                                Spacer()
                                Image(systemName: marcadas.contains(f.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(marcadas.contains(f.id) ? Cor.acento : Cor.fraco)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(marcadas.contains(f.id) ? .isSelected : [])
                    }
                }
                if let g = edicao.grupo {
                    let onde = visiveis.firstIndex(of: g.id) ?? 0
                    if visiveis.count > 1 {
                        Section("Posição na tela") {
                            Button("Subir") { mover(g, -1) }.disabled(indo || onde == 0)
                            Button("Descer") { mover(g, 1) }.disabled(indo || onde == visiveis.count - 1)
                        }
                    }
                    Section {
                        Button("Desfazer grupo", role: .destructive) { fazer { _ = try await estado.api.desfazerGrupoAr(g.id) } }.disabled(indo)
                    } footer: { Text("As transmissões continuam na lista, sem grupo.") }
                }
            }
            .navigationTitle(edicao.grupo == nil ? "Novo grupo" : "Editar grupo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { salvar() }
                        .disabled(indo || nome.trimmingCharacters(in: .whitespaces).isEmpty || (edicao.grupo == nil && marcadas.isEmpty))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func salvar() {
        let corpo: [String: Any] = ["nome": nome, "por": Array(marcadas), "tirar": fontes.map(\.id).filter { !marcadas.contains($0) }]
        fazer {
            if let g = edicao.grupo { _ = try await estado.api.alterarGrupoAr(g.id, corpo) } else { _ = try await estado.api.criarGrupoAr(corpo) }
        }
    }

    /// Troca com o grupo vizinho desta tela; os que não aparecem aqui ficam onde estão
    private func mover(_ g: GrupoAr, _ passo: Int) {
        var todos = grupos.map(\.id)
        guard let i = visiveis.firstIndex(of: g.id), visiveis.indices.contains(i + passo),
              let a = todos.firstIndex(of: g.id), let b = todos.firstIndex(of: visiveis[i + passo]) else { return }
        todos.swapAt(a, b)
        fazer { _ = try await estado.api.alterarGrupoAr(g.id, ["ordem": todos]) }
    }

    private func fazer(_ acao: @escaping () async throws -> Void) {
        indo = true
        Task {
            do { try await acao(); await carregar(); fechar() } catch { estado.mostrar(error) }
            indo = false
        }
    }
}

/// Qualidade de uma placa: imagem, quadros por segundo e som (vale para todos os aparelhos)
struct JanelaQualidade: View {
    let fonte: FonteAr
    let qualidades: [QualidadeAr]
    let aoSalvar: (FonteAr) -> Void
    @EnvironmentObject var estado: Estado
    @Environment(\.dismiss) private var fechar
    @State private var aj: AjustesAr

    init(fonte: FonteAr, qualidades: [QualidadeAr], aoSalvar: @escaping (FonteAr) -> Void) {
        self.fonte = fonte; self.qualidades = qualidades; self.aoSalvar = aoSalvar
        _aj = State(initialValue: fonte.ajustes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Imagem") {
                    Picker("Imagem", selection: $aj.qualidade) { ForEach(qualidades, id: \.id) { Text(fonte.origem != nil && $0.id == "maxima" ? "Original (sem perda)" : $0.nome).tag($0.id) } }
                        .pickerStyle(.inline).labelsHidden()
                }
                Section("Quadros por segundo") {
                    Picker("Quadros", selection: $aj.fps) { ForEach([30] + (fonte.maxF >= 50 ? [60] : []), id: \.self) { Text("\($0)").tag($0) } }
                        .pickerStyle(.segmented)
                }
                Section("Som") {
                    if fonte.temSom { Toggle("Som ligado", isOn: $aj.som) } else { Text("Esta placa não tem som.").foregroundStyle(Cor.fraco) }
                }
                Section { } footer: {
                    Text("Vale para todos os seus aparelhos. Quem estiver assistindo reconecta sozinho. Longe de casa (internet do celular), a Leve ou a Média travam menos.")
                }
            }
            .navigationTitle("Qualidade · \(fonte.nome)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        fechar()
                        Task {
                            do { aoSalvar(try await estado.api.alterarAr(fonte.id, ["qualidade": aj.qualidade, "fps": aj.fps, "som": aj.som])) }
                            catch { estado.mostrar(error) }
                        }
                    }
                }
            }
        }
    }
}

/// Tela do No Ar: a imagem, o estado da conexão e os botões (somem sozinhos depois de 3 s; um toque mostra de novo)
struct TelaNoAr: View {
    @EnvironmentObject var estado: Estado
    @ObservedObject var t: Transmissao
    @State private var visiveis = true
    @State private var esconder: Task<Void, Never>?
    @ObservedObject private var flutuante = Flutuante.shared
    @State private var qualidade = false
    @State private var controle = false
    /// O controle divide a tela com a imagem, sem cobri-la; expandido, ele ocupa a tela toda
    @State private var expandido = false
    @AppStorage("larguraControle") private var largura = LarguraControle.padrao
    private var embutido: Bool { controle && !flutuante.ativo }
    @StateObject private var botoes: BotoesNaTela

    init(t: Transmissao) {
        self.t = t
        _botoes = StateObject(wrappedValue: BotoesNaTela(placa: t.fonte.id))
    }

    var body: some View {
        GeometryReader { g in
            let d = Divisao(g, imagem: t.tamanho, dividido: embutido, preencher: t.preencher, largura: largura)
            ZStack {
                Color.black.ignoresSafeArea()
                CamadaImagem(t: t).noLugar(d.imagem)
                Color.clear.contentShape(Rectangle())
                    .aoTocarNoVideo(visiveis: visiveis, ocultar: ocultar, acordar: acordar)
                    .gesture(MagnifyGesture().onEnded { g in withAnimation { t.preencher = g.magnification > 1 } })
                    .noLugar(embutido ? d.botoes : d.imagem)
                // o mouse (Mac, e iPad com mouse ou trackpad) vale direto na tela da TV, com o controle aberto ou fechado
                if !expandido && !flutuante.ativo {
                    CamadaMouse(imagem: t.tamanho, preencher: !embutido && t.preencher, aoMexer: acordar,
                                aoDedo: { visiveis ? ocultar() : acordar() }, aoPinca: { v in withAnimation { t.preencher = v } })
                        .noLugar(d.mouse)
                }
                ZStack {
                    if let m = t.mensagem {
                        VStack(spacing: 12) { ProgressView().controlSize(.large).tint(.white); Text(m).font(.subheadline).multilineTextAlignment(.center) }
                            .padding(18).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14)).padding(embutido ? 8 : 30)
                    }
                    if visiveis && !flutuante.ativo { controles.transition(.opacity) }
                    if let a = t.aviso {
                        VStack { Text(a).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 10)
                            .placaFlutuante().padding(.top, 70); Spacer() }
                    }
                }
                .noLugar(d.botoes)
                if embutido {
                    let r = expandido ? d.tudo : d.controle
                    TelaControleRemoto(servidor: estado.api.servidor, token: estado.api.token, seguirNoAr: true, placa: t.fonte.id,
                                       painel: PainelControle(expandido: expandido, alto: r.height > r.width * 1.6, expandir: { expandido.toggle() }, fechar: { controle = false }))
                        // painel baixo: o controle usa a disposição deitada, que cabe sem rolar
                        .environment(\.verticalSizeClass, r.height < 430 ? .compact : .regular)
                        .noLugar(r)
                        .transition(.move(edge: d.deitado ? .trailing : .bottom))
                    if !expandido && d.deitado { PuxadorControle(largura: $largura, total: g.size.width).noLugar(d.puxador) }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: controle)
            .animation(.easeInOut(duration: 0.25), value: expandido)
        }
        .ignoresSafeArea(.keyboard)
        .janelaFlutuante(flutuante)
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: visiveis)
        .statusBarHidden(!visiveis && !embutido)
        .persistentSystemOverlays(.hidden)
        .onAppear { acordar() }
        .onChange(of: t.mensagem) { _, m in if m == nil { acordar() } else { esconder?.cancel(); visiveis = true } }
        .sheet(isPresented: $qualidade) {
            JanelaQualidade(fonte: t.fonte, qualidades: t.qualidades) { r in t.mudou(r) }
                .environmentObject(estado)
        }
        // teclado do iPad e do Mac: vai para o aparelho desta placa mesmo com o controle fechado
        .tecladoNoAparelho(painelAberto: embutido, servidor: estado.api.servidor, token: estado.api.token, seguirNoAr: true, placa: t.fonte.id)
    }

    private var detalhe: String {
        guard t.tamanho.width > 0 else { return "No Ar" }
        let fps = t.fonte.modo?.fps.map { " · \(Int($0.rounded())) fps" } ?? ""
        return "No Ar · \(Int(t.tamanho.width))×\(Int(t.tamanho.height))\(fps)"
    }

    // mesma organização do player da biblioteca: voltar e o nome à esquerda, miniatura à direita; embaixo, som e
    // qualidade à esquerda e o encaixe da imagem à direita
    private var controles: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { estado.fecharPlayer() } label: { BotaoImagem(icone: "chevron.left") }
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.fonte.nome).font(.headline).lineLimit(1)
                    Text(detalhe).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                BotaoMiniatura(temPip: t.pip != nil) { t.alternarPip() }
            }
            // botões na tela: as teclas principais do aparelho ligado nesta placa (somem junto com as barras)
            if !controle && t.mensagem == nil {
                CamadaBotoes(b: botoes) { acordar() }.padding(.vertical, 8)
            } else {
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if t.temSom {
                    Button { t.mudo.toggle(); acordar() } label: { Pilula(icone: t.mudo ? "speaker.slash.fill" : "speaker.wave.2.fill", texto: t.mudo ? "Sem som" : "Som") }
                }
                Button { qualidade = true } label: { Pilula(icone: "slider.horizontal.3", texto: "Qualidade") }
                // com o controle ao lado da imagem, quem fecha é o ✕ dele (e os outros botões cabem sem cortar)
                if !embutido { Button { expandido = false; controle = true; acordar() } label: { Pilula(icone: "appletvremote.gen4.fill", texto: "Controle") } }
                Spacer(minLength: 0)
                BotaoTelaCheia { acordar() }
                Button { withAnimation { t.preencher.toggle() }; acordar() } label: {
                    BotaoImagem(icone: IconePreencher.nome(t.preencher))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background { Degrades() }
    }

    private func acordar() {
        visiveis = true
        esconder?.cancel()
        Task { await botoes.buscar() }
        esconder = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && t.mensagem == nil && !qualidade { visiveis = false }
        }
    }
    private func ocultar() { esconder?.cancel(); if t.mensagem == nil { visiveis = false } }
}

/// Onde ficam a imagem e o controle na tela do No Ar. As medidas partem da área segura (0,0 é o canto dela).
///   Sem o controle: a imagem ocupa a tela toda.
///   Em pé: a imagem inteira em cima, na largura da tela, e o controle no resto, embaixo.
///   Deitado: o controle à direita e a imagem, reduzida na proporção, à esquerda.
struct Divisao {
    let imagem: CGRect, botoes: CGRect, controle: CGRect, tudo: CGRect
    /// onde o mouse vale (a imagem e as faixas pretas dela)
    let mouse: CGRect
    let deitado: Bool
    /// a borda do controle que se puxa para mudar a largura dele (Mac)
    var puxador: CGRect { CGRect(x: controle.minX - 7, y: 0, width: 14, height: controle.height) }
    init(_ g: GeometryProxy, imagem tam: CGSize, dividido: Bool, preencher: Bool, largura pedida: Double = LarguraControle.padrao) {
        let s = g.size, m = g.safeAreaInsets
        let area = CGRect(origin: .zero, size: s)
        tudo = area
        deitado = s.width > s.height
        let proporcao = tam.width > 0 && tam.height > 0 ? tam.width / tam.height : 16 / 9
        // Mac em tela cheia: a janela começa abaixo da câmera, e a área segura abaixo da barra do topo. A imagem sobe a
        // metade disso e fica no meio da tela de verdade, com faixas pretas iguais em cima e embaixo, até onde couber
        // (a imagem nunca é cortada). topo: o espaço da janela acima de r.
        func subir(_ r: CGRect, _ topo: CGFloat) -> CGFloat {
            #if targetEnvironment(macCatalyst)
            let sobra = (r.height - min(r.height, r.width / proporcao)) / 2 + topo
            guard let camera = JanelaMac.faixaDaCamera(largura: s.width + m.leading + m.trailing) else { return 0 }
            let embaixo = g.size.height + m.bottom - r.maxY + sobra - topo
            return max(0, min((camera + sobra - embaixo) / 2, sobra))
            #else
            return 0
            #endif
        }
        guard dividido else {
            let r = CGRect(x: -m.leading, y: -m.top, width: s.width + m.leading + m.trailing, height: s.height + m.top + m.bottom)
            imagem = preencher ? r : r.offsetBy(dx: 0, dy: -subir(r, 0))
            mouse = imagem
            botoes = area; controle = area
            return
        }
        if deitado {
            let largura = LarguraControle.ajustavel ? LarguraControle.limitar(pedida, total: s.width) : min(max(320, s.width * 0.42), 400)
            let livre = max(1, s.width - largura - 8)
            let w = min(livre, s.height * proporcao), h = w / proporcao
            let r = CGRect(x: 0, y: (s.height - h) / 2, width: w, height: h)
            imagem = r.offsetBy(dx: 0, dy: -subir(r, r.minY + m.top))
            controle = CGRect(x: s.width - largura, y: 0, width: largura, height: s.height)
        } else {
            let h = min(s.width / proporcao, s.height * 0.45)
            imagem = CGRect(x: 0, y: 0, width: s.width, height: h)
            controle = CGRect(x: 0, y: h, width: s.width, height: s.height - h)
        }
        // Mac e iPad: os botões do vídeo ficam nas faixas pretas (se houver espaço), sem cobrir a imagem da TV
        let coluna = CGRect(x: 0, y: 0, width: imagem.width, height: s.height)
        botoes = deitado && UIDevice.current.userInterfaceIdiom != .phone && imagem.minY >= CamadaMouse.faixaDosBotoes ? coluna : imagem
        mouse = imagem
    }
}
/// A largura do controle ao lado da imagem: no Mac o usuário escolhe, puxando a borda, e ela fica guardada.
enum LarguraControle {
    static let padrao = 400.0
    #if targetEnvironment(macCatalyst)
    static let ajustavel = true
    #else
    static let ajustavel = false
    #endif
    static func limitar(_ l: Double, total: CGFloat) -> CGFloat { min(max(330, CGFloat(l)), max(330, total * 0.65)) }
}
struct PuxadorControle: View {
    @Binding var largura: Double
    let total: CGFloat
    @State private var inicio: CGFloat?
    var body: some View {
        if LarguraControle.ajustavel {
            Color.clear.contentShape(Rectangle())
                .overlay { Capsule().fill(.white.opacity(inicio == nil ? 0.35 : 0.8)).frame(width: 4, height: 48) }
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        let i = inicio ?? LarguraControle.limitar(largura, total: total)
                        inicio = i
                        largura = Double(LarguraControle.limitar(Double(i - v.translation.width), total: total))
                    }
                    .onEnded { _ in inicio = nil })
                .help("Puxe para mudar a largura do controle").accessibilityLabel("Largura do controle")
        }
    }
}
extension View {
    func noLugar(_ r: CGRect) -> some View { frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY) }
}

/// A camada da imagem ao vivo, guardada na Transmissao (continua viva na miniatura)
struct CamadaImagem: UIViewRepresentable {
    @ObservedObject var t: Transmissao
    func makeUIView(context: Context) -> TelaImagem { t.tela }
    func updateUIView(_ v: TelaImagem, context: Context) { v.camada.videoGravity = t.preencher ? .resizeAspectFill : .resizeAspect }
    static func dismantleUIView(_ v: TelaImagem, coordinator: ()) { v.removeFromSuperview() }
}

/// A miniatura de uma placa: um quadro da imagem dela (GET /api/aovivo/<id>/quadro.jpg), renovado a cada minuto.
/// Mantém a imagem anterior enquanto a nova chega; sem imagem ainda (ou servidor antigo), mostra o desenho de uma tela.
struct QuadroPlaca: View {
    @EnvironmentObject var estado: Estado
    let id: String
    let ocupada: Bool
    @State private var imagem: UIImage?
    var body: some View {
        Color.black.opacity(0.35)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let imagem { Image(uiImage: imagem).resizable().scaledToFill() }
                else { Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 30)).foregroundStyle(Cor.fraco) }
            }
            .clipped()
            .task(id: id) {
                while !Task.isCancelled {
                    if let r = estado.api.pedido("/api/aovivo/\(id)/quadro.jpg"),
                       let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
                       let i = UIImage(data: d) { imagem = i }
                    try? await Task.sleep(for: .seconds(60))
                }
            }
    }
}
