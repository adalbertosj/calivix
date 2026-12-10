// Super controle (2.0.10) no iPhone/iPad: botões de vários aparelhos num controle só, com etiquetas soltas.
// Usar: cada botão manda a tecla ao aparelho dele. Montar: acrescentar, arrastar (botões se encaixam na grade
// de 4 colunas, sem cobrir outro botão; etiquetas ficam onde forem soltas) e tocar para editar.
import SwiftUI

struct SuperView: View {
    @EnvironmentObject var m: Modelo
    let sup: SuperControle
    @State private var editando: ItemSuper?
    @State private var novoBotao = false
    @State private var etiqueta: ItemSuper?
    @State private var textoEtiqueta = ""
    @State private var renomeando = false
    @State private var nome = ""
    @State private var apagar = false
    @State private var arrasto: (id: String, d: CGSize)?

    var body: some View {
        VStack(spacing: 8) {
            barra
            if m.montando { Text("Arraste para mudar de lugar; toque num botão ou numa etiqueta para editar.").font(.caption).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity, alignment: .leading) }
            if sup.itens.isEmpty {
                Text(m.montando ? "Toque em “＋ Botão” para escolher um aparelho e uma tecla." : "Super controle vazio: toque em Montar.")
                    .font(.footnote).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView { grade }
        }
        .padding(.horizontal, 16)
        .sheet(item: $editando) { b in EditorBotao(sup: sup, item: b, novo: novoBotao).environmentObject(m).presentationDetents([.large]) }
        .alert(etiqueta.map { e in sup.itens.contains { $0.id == e.id } ? "Etiqueta" : "Nova etiqueta" } ?? "", isPresented: Binding(get: { etiqueta != nil }, set: { if !$0 { etiqueta = nil } })) {
            TextField("Ex.: TV da Sala, Claro TV", text: $textoEtiqueta)
            Button("Salvar") { salvarEtiqueta() }
            if let e = etiqueta, sup.itens.contains(where: { $0.id == e.id }) { Button("Apagar", role: .destructive) { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != e.id }) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Texto sobre um grupo de botões. Depois, arraste para o lugar que quiser.") }
        .alert("Nome do super controle", isPresented: $renomeando) {
            TextField("Nome", text: $nome)
            Button("Salvar") { let n = nome.trimmingCharacters(in: .whitespaces); if !n.isEmpty { m.salvarSuper(sup, nome: n) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("Apagar o super controle “\(sup.nome)”?", isPresented: $apagar, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                Task { do { try await Api.shared.apagarSuper(sup.id); m.usarSuper(nil); await m.atualizar() } catch { m.aviso = error.localizedDescription } }
            }
        } message: { Text("Os aparelhos e as teclas ensinadas continuam como estão.") }
    }

    private var barra: some View {
        HStack(spacing: 8) {
            if m.montando {
                Button("＋ Botão") { novoBotao = true; editando = ItemSuper(id: SuperTabela.novoId(), tipo: "botao", aparelho: m.aparelhos.first?.id, tecla: nil, x: 0, y: 0, w: 1, h: 1) }
                    .buttonStyle(.borderedProminent).disabled(m.aparelhos.isEmpty)
                Button("＋ Etiqueta") { textoEtiqueta = ""; etiqueta = ItemSuper(id: SuperTabela.novoId(), tipo: "etiqueta", x: 0, y: SuperTabela.fim(sup.itens)) }.buttonStyle(.bordered)
                Spacer()
                Menu { Button("Renomear", systemImage: "pencil") { nome = sup.nome; renomeando = true }; Button("Apagar", systemImage: "trash", role: .destructive) { apagar = true } }
                    label: { Image(systemName: "ellipsis.circle").font(.title3) }
                Button("Concluir") { m.montando = false }.buttonStyle(.borderedProminent)
            } else {
                Spacer()
                Button("Montar") { m.montando = true }.buttonStyle(.bordered)
            }
        }.font(.footnote.bold()).tint(Cor.acento)
    }

    private var grade: some View {
        GeometryReader { g in
            let col = g.size.width / SuperTabela.colunas, L = SuperTabela.linha
            ZStack(alignment: .topLeading) {
                if m.montando {
                    Path { p in
                        for i in 1..<4 { p.move(to: CGPoint(x: CGFloat(i) * col, y: 0)); p.addLine(to: CGPoint(x: CGFloat(i) * col, y: g.size.height)) }
                        var y: CGFloat = 0; while y < g.size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y)); y += L / 2 }
                    }.stroke(Cor.linha.opacity(0.5), lineWidth: 0.5)
                }
                ForEach(sup.itens.filter(\.botao)) { b in
                    botao(b, col: col).frame(width: CGFloat(b.w ?? 1) * col - 6, height: CGFloat(b.h ?? 1) * L - 6)
                        .offset(x: CGFloat(b.x) * col + 3 + (arrasto?.id == b.id ? arrasto!.d.width : 0), y: CGFloat(b.y) * L + 3 + (arrasto?.id == b.id ? arrasto!.d.height : 0))
                        .zIndex(arrasto?.id == b.id ? 2 : 0)
                }
                ForEach(sup.itens.filter { !$0.botao }) { e in
                    rotulo(e)
                        .offset(x: CGFloat(e.x) * col + (arrasto?.id == e.id ? arrasto!.d.width : 0), y: CGFloat(e.y) * L - 2 + (arrasto?.id == e.id ? arrasto!.d.height : 0))
                        .zIndex(3)
                        .modifier(Montagem(ativo: m.montando, aoArrastar: { arrasto = (e.id, $0) }, aoSoltar: { soltar(e, $0, col: col) }, aoTocar: { textoEtiqueta = e.texto ?? ""; etiqueta = e }))
                }
            }
        }
        .frame(height: CGFloat(max(3, SuperTabela.fim(sup.itens)) + (m.montando ? 1.5 : 0.3)) * SuperTabela.linha)
    }

    @ViewBuilder private func botao(_ b: ItemSuper, col: CGFloat) -> some View {
        let a = m.aparelho(b.aparelho)
        let falta = a == nil || (a?.infravermelho == true && !(a?.aprendidas ?? []).contains(b.tecla ?? ""))
        let destaque = b.cor == "destaque", cor = SuperTabela.cor(b.cor ?? "")
        let texto = (b.icone?.isEmpty == false ? b.icone : nil) ?? (b.rotulo?.isEmpty == false ? b.rotulo : nil) ?? SuperTabela.nome(b.tecla)
        let face = Text(texto).font(.system(size: b.icone?.isEmpty == false ? 19 : 14, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.6)
            .foregroundStyle(destaque ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(destaque ? Cor.acento : (cor?.opacity(0.3) ?? Cor.cartao2), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(destaque ? Cor.acento : (cor ?? Cor.linha), style: StrokeStyle(lineWidth: 1, dash: falta ? [4, 3] : [])))
            .opacity(falta ? 0.5 : 1)
        if m.montando {
            face.overlay(RoundedRectangle(cornerRadius: 14).stroke(Cor.fraco.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).padding(-3))
                .modifier(Montagem(ativo: true, aoArrastar: { arrasto = (b.id, $0) }, aoSoltar: { soltarBotao(b, $0, col: col) }, aoTocar: { novoBotao = false; editando = b }))
        } else {
            BotaoTecla(repete: SuperTabela.repete.contains(b.tecla ?? ""), acao: { m.enviar(b) }) { face }
                .accessibilityLabel("\(a?.nome ?? "") \(SuperTabela.nome(b.tecla))")
        }
    }
    private func rotulo(_ e: ItemSuper) -> some View {
        Text((e.texto ?? "").uppercased()).font(.system(size: 12, weight: .bold)).kerning(0.5).foregroundStyle(Cor.acento)
            .padding(.horizontal, 6).padding(.vertical, 1).fixedSize()
            .overlay { if m.montando { RoundedRectangle(cornerRadius: 4).stroke(Cor.fraco.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
    }

    // a coluna e a meia linha mais perto de onde o botão foi solto; sem cobrir outro botão
    private func soltarBotao(_ b: ItemSuper, _ d: CGSize, col: CGFloat) {
        arrasto = nil
        var n = b
        n.x = max(0, min(SuperTabela.colunas - (b.w ?? 1), (b.x + Double(d.width / col)).rounded()))
        n.y = max(0, ((b.y + Double(d.height / SuperTabela.linha)) * 2).rounded() / 2)
        if SuperTabela.sobrepoe(sup.itens, n) { m.aviso = "Esse lugar já tem outro botão."; return }
        m.salvarSuper(sup, itens: sup.itens.map { $0.id == b.id ? n : $0 })
    }
    private func soltar(_ e: ItemSuper, _ d: CGSize, col: CGFloat) {
        arrasto = nil
        var n = e
        n.x = max(0, min(SuperTabela.colunas - 0.5, ((e.x + Double(d.width / col)) * 20).rounded() / 20))
        n.y = max(0, ((e.y + Double(d.height / SuperTabela.linha)) * 20).rounded() / 20)
        m.salvarSuper(sup, itens: sup.itens.map { $0.id == e.id ? n : $0 })
    }
    private func salvarEtiqueta() {
        guard var e = etiqueta else { return }
        let t = textoEtiqueta.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        e.texto = t
        let existe = sup.itens.contains { $0.id == e.id }
        m.salvarSuper(sup, itens: existe ? sup.itens.map { $0.id == e.id ? e : $0 } : sup.itens + [e])
    }
}

/// Arrastar (com uma pequena folga, para o toque continuar sendo toque) e tocar, só no modo Montar.
private struct Montagem: ViewModifier {
    let ativo: Bool
    let aoArrastar: (CGSize) -> Void
    let aoSoltar: (CGSize) -> Void
    let aoTocar: () -> Void
    func body(content: Content) -> some View {
        if ativo {
            content.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 6).onChanged { aoArrastar($0.translation) }.onEnded { aoSoltar($0.translation) })
                .simultaneousGesture(TapGesture().onEnded { aoTocar() })
        } else { content }
    }
}

/// Acrescentar ou editar um botão: aparelho, tecla, símbolo ou nome, cor e tamanho.
struct EditorBotao: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let sup: SuperControle
    @State var item: ItemSuper
    let novo: Bool
    @State private var simbolo = true

    init(sup: SuperControle, item: ItemSuper, novo: Bool) {
        self.sup = sup; self._item = State(initialValue: item); self.novo = novo
        self._simbolo = State(initialValue: novo || item.icone?.isEmpty == false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Aparelho") {
                    Picker("Aparelho", selection: Binding(get: { item.aparelho ?? "" }, set: { item.aparelho = $0; item.tecla = nil })) {
                        ForEach(m.aparelhos) { a in Text(a.nome + (a.infravermelho ? " (infravermelho)" : "")).tag(a.id) }
                    }
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                        ForEach(teclas, id: \.self) { t in
                            let falta = aparelho?.infravermelho == true && !(aparelho?.aprendidas ?? []).contains(t)
                            Button { escolherTecla(t) } label: {
                                Text(SuperTabela.nome(t)).font(.footnote).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 7)
                                    .background(item.tecla == t ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(item.tecla == t ? Cor.acento : Cor.linha, style: StrokeStyle(lineWidth: 1, dash: falta ? [3, 3] : [])))
                                    .foregroundStyle(item.tecla == t ? Cor.acento : .white)
                            }.buttonStyle(.plain)
                        }
                    }
                } header: { Text("Tecla") } footer: { if aparelho?.infravermelho == true { Text("As tracejadas ainda não foram ensinadas a esse aparelho: ensine no controle dele antes de usar.") } }
                Section("Aparência") {
                    Picker("Mostrar", selection: $simbolo) { Text("Símbolo").tag(true); Text("Nome").tag(false) }.pickerStyle(.segmented)
                    if simbolo {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                            ForEach(SuperTabela.simbolos, id: \.0) { s in
                                Button { item.icone = s.0 } label: {
                                    Text(s.0).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 36)
                                        .background(item.icone == s.0 ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(item.icone == s.0 ? Cor.acento : Cor.linha))
                                }.buttonStyle(.plain).accessibilityLabel(s.1)
                            }
                        }
                    } else {
                        TextField("Nome no botão (ex.: Volume da TV)", text: Binding(get: { item.rotulo ?? "" }, set: { item.rotulo = String($0.prefix(24)) }))
                    }
                    HStack(spacing: 10) {
                        Text("Cor").foregroundStyle(Cor.fraco)
                        ForEach(SuperTabela.cores, id: \.0) { c in
                            Button { item.cor = c.0 } label: {
                                Circle().fill(c.0 == "destaque" ? Cor.acento : SuperTabela.cor(c.0) ?? Cor.cartao2).frame(width: 28, height: 28)
                                    .overlay(Circle().stroke((item.cor ?? "") == c.0 ? Color.white : Cor.linha, lineWidth: (item.cor ?? "") == c.0 ? 2 : 1))
                            }.buttonStyle(.plain).accessibilityLabel(c.1)
                        }
                    }
                    Stepper("Largura: \(Int(item.w ?? 1))", value: Binding(get: { item.w ?? 1 }, set: { item.w = $0 }), in: 1...4, step: 1)
                    Stepper("Altura: \(Int(item.h ?? 1))", value: Binding(get: { item.h ?? 1 }, set: { item.h = $0 }), in: 1...2, step: 1)
                }
                if !novo {
                    Section { Button("Apagar botão", role: .destructive) { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != item.id }); fechar() } }
                }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            .navigationTitle(novo ? "Novo botão" : "Botão").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button(novo ? "Acrescentar" : "Salvar") { salvar() }.disabled(item.tecla == nil || item.aparelho == nil) }
            }
        }
    }

    private var aparelho: Aparelho? { m.aparelho(item.aparelho) }
    private var teclas: [String] {
        if aparelho?.infravermelho == true { return SuperTabela.teclasIr }
        return (m.situacao?.teclas ?? []).filter { SuperTabela.nomes[$0] != nil }
    }
    private func escolherTecla(_ t: String) {
        item.tecla = t
        // símbolo e cor sugeridos pela tecla (dá para trocar)
        if let s = SuperTabela.simboloDaTecla[t], item.icone?.isEmpty != false || SuperTabela.simbolos.contains(where: { $0.0 == item.icone }) { item.icone = s }
        if SuperTabela.simboloDaTecla[t] == nil && simbolo && item.icone?.isEmpty != false { simbolo = false }
        if let c = SuperTabela.corDaTecla[t], item.cor?.isEmpty != false { item.cor = c }
    }
    private func salvar() {
        var n = item
        if simbolo && n.icone?.isEmpty != false { simbolo = false }
        if simbolo { n.rotulo = "" } else { n.icone = ""; n.rotulo = (n.rotulo ?? "").trimmingCharacters(in: .whitespaces) }
        let outros = sup.itens.filter { $0.id != n.id }
        if n.x + (n.w ?? 1) > SuperTabela.colunas { n.x = SuperTabela.colunas - (n.w ?? 1) }
        if novo || SuperTabela.sobrepoe(outros, n) { let l = SuperTabela.lugarLivre(outros, w: n.w ?? 1, h: n.h ?? 1); n.x = l.0; n.y = l.1 }
        m.salvarSuper(sup, itens: novo ? sup.itens + [n] : sup.itens.map { $0.id == n.id ? n : $0 })
        fechar()
    }
}
