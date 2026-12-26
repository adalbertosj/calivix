// Aba TVs: o controle remoto (o do Calivix Remote, módulo ControleRemoto) e a gestão das TVs em telas nativas
// (no lugar da página /tvs/ da web): lista, adicionar e parear, descobrir na rede, cada TV com as suas abas,
// presets e pedidos ao Claude. Tudo fica no servidor, então o que muda aqui aparece nos outros aparelhos.
import SwiftUI
import ControleRemoto

struct AbaTVs: View {
    @EnvironmentObject var estado: Estado
    @EnvironmentObject var g: GestaoTVs
    @State private var controle = false
    @State private var adicionar: Descoberta?
    @State private var adicionarNova = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { controle = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "appletvremote.gen4.fill").font(.system(size: 30)).foregroundStyle(Cor.acento).frame(width: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Controle remoto").font(.title3.weight(.semibold))
                        Text("As suas TVs e aparelhos, o super controle, parear e ensinar teclas do infravermelho.")
                            .font(.subheadline).foregroundStyle(Cor.fraco).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Cor.fraco)
                }
                .padding(14).frame(maxWidth: .infinity)
                .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Cor.linha))
            }
            .buttonStyle(.plain)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { adicionarNova = true } label: { Label("Adicionar TV", systemImage: "plus") }.buttonStyle(.tv(.pri, pequeno: true))
                    Button { g.caminho.append(RotaTV.descobrir) } label: { Label("Descobrir", systemImage: "dot.radiowaves.left.and.right") }.buttonStyle(.tv(pequeno: true))
                    Button { g.caminho.append(RotaTV.presets) } label: { Label("Presets", systemImage: "square.stack.3d.up") }.buttonStyle(.tv(pequeno: true))
                    Button { g.caminho.append(RotaTV.claude) } label: {
                        let n = (g.e?.pedidos ?? []).filter { $0.status == "novo" || ($0.resposta != nil && !$0.lido) }.count
                        Label(n > 0 ? "Claude (\(n))" : "Claude", systemImage: "mic")
                    }.buttonStyle(.tv(pequeno: true))
                }
            }

            if let e = g.e {
                Text(e.tvs.isEmpty ? "Nenhuma TV ainda. Procure na rede ou adicione pelo endereço."
                     : "Toque numa TV para ajustar. As alterações ficam guardadas no servidor e aparecem nos seus outros aparelhos.")
                    .font(.subheadline).foregroundStyle(Cor.fraco)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                    ForEach(e.tvs) { tv in
                        Button { g.caminho.append(RotaTV.tv(tv.id)) } label: { CartaoTV(tv: tv) }.buttonStyle(.plain)
                    }
                }
                Sugestoes { adicionar = $0 }
            } else if let erro = g.erro {
                Vazio(texto: "Não deu para ler as TVs", detalhe: erro)
                Button("Tentar de novo") { Task { await g.atualizar() } }.buttonStyle(.tv()).frame(maxWidth: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            }
        }
        .padding(.top, 6)
        .onAppear { g.iniciar(); Task { await g.atualizar() } }
        #if DEBUG
        // testes sem mexer na tela: CALIVIX_ABRIR_CONTROLE=1 abre o controle remoto direto (só nas compilações Debug)
        .onAppear { if ProcessInfo.processInfo.environment["CALIVIX_ABRIR_CONTROLE"] != nil { controle = true } }
        #endif
        .sheet(isPresented: $adicionarNova) { JanelaAdicionarTV(pre: nil).environmentObject(g) }
        .sheet(item: $adicionar) { d in JanelaAdicionarTV(pre: d).environmentObject(g) }
        .fullScreenCover(isPresented: $controle) {
            NavigationStack {
                TelaControleRemoto(servidor: estado.api.servidor, token: estado.api.token)
                    .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Fechar") { controle = false } } }
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
        }
    }
}

/// O cartão de cada TV na lista
struct CartaoTV: View {
    @EnvironmentObject var g: GestaoTVs
    let tv: TV
    var body: some View {
        Caixa {
            TelaCaptura(url: g.capturaURL(tv))
            HStack {
                Text(tv.nome).font(.headline)
                Spacer()
                if tv.adbTls { Selo(texto: "Pelo servidor") }
            }
            Text([tv.local, tv.sondagem.map { s in "\(s.fabricante ?? "") \(s.modelo ?? "") · Android \(s.android ?? "?")" } ?? "ainda não lida"]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Cor.fraco)
            HStack(spacing: 6) {
                if tv.perfil.launcherInstalado { Selo(texto: "Launcher limpo", tipo: .ok) }
                if !tv.perfil.desativados.isEmpty { Selo(texto: "\(tv.perfil.desativados.count) desativados", tipo: .info) }
                let p = g.pendentes(tv)
                if p > 0 { Selo(texto: "\(p) pendente\(p > 1 ? "s" : "")", tipo: .av) }
            }
            Text("Vista \(TVDados.quando(tv.visto))" + (tv.vistoPor.map { " por " + g.nomeAparelho($0) } ?? "") + (tv.rede.map { " · rede " + $0 } ?? ""))
                .font(.caption2).foregroundStyle(Cor.fraco)
        }
    }
}

/// "Encontradas na rede": o que a busca de algum aparelho achou e ainda não foi cadastrado
struct Sugestoes: View {
    @EnvironmentObject var g: GestaoTVs
    let adicionar: (Descoberta) -> Void
    var body: some View {
        let l = g.novasDescobertas
        if !l.isEmpty {
            Titulo2(texto: "Encontradas na rede")
            VStack(spacing: 0) {
                ForEach(l) { i in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(i.nome.isEmpty ? i.ip : i.nome).font(.subheadline.weight(.semibold))
                            let rede = i.rede.flatMap { $0.range(of: "^[\\d.]+$", options: .regularExpression) == nil ? "rede " + $0 : nil }
                            Text([i.modelo, i.ip, rede, "visto por \(g.nomeAparelho(i.aparelho)) \(TVDados.quando(i.em))"]
                                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Cor.fraco)
                        }
                        Spacer()
                        if i.compativel { Button("Adicionar") { adicionar(i) }.buttonStyle(.tv(.pri, pequeno: true)) }
                        else { Selo(texto: "Sem ADB (não Android)") }
                    }
                    .padding(12)
                    Divider().overlay(Cor.linha)
                }
            }
            .background(Cor.cartao, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// Adicionar TV: pelo endereço (o servidor lê a TV) ou pela Depuração por Wi-Fi com código de pareamento
struct JanelaAdicionarTV: View {
    @EnvironmentObject var g: GestaoTVs
    @Environment(\.dismiss) private var fechar
    let pre: Descoberta?
    @State private var nome = ""
    @State private var local = ""
    @State private var ip = ""
    @State private var tipo = "tv"
    @State private var wifi = false
    @State private var tailnet = ""
    @State private var portaPar = ""
    @State private var codigo = ""
    @State private var msg: String?
    @State private var indo = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome (ex.: TV da Sala)", text: $nome)
                    TextField("Local (Casa, Sala, Quarto, Casa da praia…)", text: $local)
                    TextField("Endereço IP da TV (ex.: 192.168.0.43)", text: $ip).keyboardType(.decimalPad).textInputAutocapitalization(.never)
                    Picker("Tipo", selection: $tipo) {
                        Text("TV ou TV box").tag("tv")
                        Text("Box de carro (CarPlay / Android Auto)").tag("carro")
                    }
                } footer: {
                    Text("A porta padrão é 5555. Se a TV box usar outra, escreva junto: 192.168.0.4:5188. O servidor do Calivix lê a TV se alcançá-la (rede de casa ou Tailnet).")
                }
                Section {
                    Toggle("A TV só tem Depuração por Wi-Fi (com código)", isOn: $wifi)
                    if wifi {
                        TextField("Endereço na Tailnet (100.x), se tiver Tailscale", text: $tailnet).keyboardType(.decimalPad)
                        TextField("Porta de pareamento (ex.: 38117)", text: $portaPar).keyboardType(.numberPad)
                        TextField("Código de 6 dígitos", text: $codigo).keyboardType(.numberPad)
                    }
                } footer: {
                    if wifi { Text("Na TV: Opções do desenvolvedor › Depuração por Wi-Fi › Parear o dispositivo com um código de pareamento. Use a porta e o código dessa janela e deixe-a aberta.") }
                }
                Section {
                    DisclosureGroup("Antes: ligue a depuração na TV") {
                        Text("Configurações › Sistema › Sobre › aperte OK em Build 7 vezes. Volte › Opções do desenvolvedor › ligue Depuração USB (e Depuração ADB pela rede, se houver). Na primeira conexão, a TV pergunta \"Permitir depuração USB?\": marque Sempre permitir.")
                            .font(.footnote).foregroundStyle(Cor.fraco)
                    }
                }
                if let msg { Section { Text(msg).foregroundStyle(Cor.vermelho) } }
            }
            .navigationTitle("Adicionar TV").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) {
                    if indo { ProgressView() } else { Button("Adicionar") { Task { await adicionar() } } }
                }
            }
            .onAppear { if let pre { nome = pre.nome; ip = pre.ip } }
        }
    }

    private func adicionar() async {
        msg = nil
        if wifi {
            let ipSo = ip.split(separator: ":").first.map(String.init) ?? ""
            guard !ipSo.isEmpty || !tailnet.isEmpty else { msg = "Informe o IP da TV"; return }
            guard !portaPar.isEmpty, codigo.range(of: "^\\d{6}$", options: .regularExpression) != nil else { msg = "Informe a porta de pareamento e o código de 6 dígitos"; return }
            indo = true; defer { indo = false }
            struct R: Decodable { let tv: TV; let portaConexao: JSONValor? }
            do {
                let r: R = try await g.chamar("POST", "/tvs/parear", ["nome": nome.isEmpty ? "TV box" : nome, "local": local, "ip": ipSo,
                                                                      "tailnetIp": tailnet, "tipo": tipo, "portaPareamento": portaPar, "codigo": codigo], espera: 120)
                g.avisar(r.portaConexao?.numero != nil ? "Pareado. Lendo a TV…" : "Pareado. A leitura fica pendente até a TV voltar ao alcance.")
                await g.atualizar(); fechar(); g.caminho.append(RotaTV.tv(r.tv.id))
            } catch { msg = error.localizedDescription }
            return
        }
        guard let end = TVDados.lerEndereco(ip) else { msg = "Informe o IP da TV (ex.: 192.168.0.43 ou 192.168.0.4:5188)"; return }
        indo = true; defer { indo = false }
        do {
            var corpo: [String: Any] = ["nome": nome.isEmpty ? "TV" : nome, "local": local, "ip": end.ip, "porta": end.porta, "tipo": tipo]
            if let c = pre?.castId, !c.isEmpty { corpo["castId"] = c }
            let tv: TV = try await g.chamar("POST", "/tvs", corpo)
            await g.atualizar(); fechar()
            g.caminho.append(RotaTV.tv(tv.id))
            await g.pedir(tv, "Leitura inicial", [["tipo": "sondar"], ["tipo": "inventario"], ["tipo": "captura"]], silencioso: true)
        } catch { msg = error.localizedDescription }
    }
}

/// Descobrir: procura TVs e TV boxes na rede em que este aparelho está agora
struct TelaDescobrir: View {
    @EnvironmentObject var g: GestaoTVs
    @State private var progresso: Double?
    @State private var adicionar: Descoberta?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Procura TVs e TV boxes na rede em que este aparelho está agora. O que for encontrado fica guardado no servidor e aparece também nos outros aparelhos.")
                    .font(.subheadline).foregroundStyle(Cor.fraco)
                Button { Task { await procurar() } } label: { Label("Procurar nesta rede", systemImage: "dot.radiowaves.left.and.right") }
                    .buttonStyle(.tv(.grad)).disabled(progresso != nil)
                if let p = progresso { ProgressView(value: p).tint(Cor.acento) }
                Sugestoes { adicionar = $0 }
                if g.novasDescobertas.isEmpty { Text("Nenhuma sugestão guardada.").font(.footnote).foregroundStyle(Cor.fraco) }
            }
            .padding(16)
        }
        .background(Cor.fundo)
        .navigationTitle("Descobrir TVs")
        .sheet(item: $adicionar) { d in JanelaAdicionarTV(pre: d).environmentObject(g) }
    }
    private func procurar() async {
        progresso = 0; defer { progresso = nil }
        do {
            let r = try await Varredura.descobrir { progresso = $0 }
            await g.fazer("POST", "/descobertas", ["itens": r.itens, "rede": r.rede])
            // TV cadastrada que mudou de endereço: o identificador Cast denuncia
            for i in r.itens {
                guard let c = i["castId"] as? String, !c.isEmpty, let ip = i["ip"] as? String,
                      let tv = g.e?.tvs.first(where: { $0.castId == c && $0.ip != ip }) else { continue }
                if await g.fazer("PATCH", "/tvs/\(tv.id)", ["ip": ip]) { g.avisar("\(tv.nome) mudou de endereço: agora \(ip)") }
            }
            await g.atualizar()
            g.avisar(r.itens.isEmpty ? "Nenhuma TV encontrada nesta rede" : "\(r.itens.count) aparelho(s) encontrado(s)")
        } catch { g.avisar(error.localizedDescription) }
    }
}

/// Para onde cada rota da gestão leva
struct DestinoTV: View {
    let rota: RotaTV
    var body: some View {
        switch rota {
        case .tv(let id): TelaTV(id: id)
        case .presets: TelaPresets()
        case .preset(let id): EditorPreset(pid: id)
        case .descobrir: TelaDescobrir()
        case .claude: TelaClaude()
        }
    }
}
