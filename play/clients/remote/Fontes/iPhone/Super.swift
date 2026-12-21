// Super controle no iPhone/iPad: botões de vários aparelhos num controle só, com etiquetas soltas.
// Usar: cada botão manda a tecla ao aparelho dele (ou, com vários comandos, o servidor executa a sequência).
// Montar: acrescentar, arrastar (botões se encaixam na grade de 4 colunas, sem cobrir outro botão; etiquetas
// ficam onde forem soltas) e tocar para editar. Fundo: um plano ou o desenho de um controle remoto (2.0.11).
//
// Trackpad (2.0.13): como o do Apple Remote — deslizar manda setas, tocar no meio manda OK e tocar no anel manda a
// seta daquele lado (segurando, repete). Serve a aparelhos Android e de infravermelho.
//
// Arrasto (2.0.11): o gesto mede no espaço da grade (não no do próprio item, que se move e fazia tremer) e já no
// primeiro toque num item a rolagem da tela para, para ela não roubar o gesto (as etiquetas não saíam do lugar).
import SwiftUI
import PhotosUI

/// 2.0.42: a figura de um botão (logo do canal…), guardada no servidor. A imagem de um id nunca muda: fica em
/// cache na memória enquanto o app está aberto.
struct FiguraView: View {
    let id: String
    /// 2.0.43: preenche o espaço (cortando as sobras), como a foto de um ícone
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
    /// Reduz a foto escolhida (no máximo 512 px, PNG para manter o fundo transparente dos logos) antes de enviar
    static func preparar(_ dados: Data) -> Data? {
        guard let i = UIImage(data: dados) else { return nil }
        let lado: CGFloat = 512, escala = min(1, lado / max(i.size.width, i.size.height))
        let tam = CGSize(width: max(1, (i.size.width * escala).rounded()), height: max(1, (i.size.height * escala).rounded()))
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: tam, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: tam)) }.pngData()
    }
}

/// 2.0.43: o quadrado de um botão de “Meus botões”, como o ícone de um app do iPhone: a figura preenche (ou fica
/// inteira sobre a cor); sem figura, a cor com um leve degradê e o símbolo ou as iniciais do nome.
struct IconeSuper: View {
    let b: ItemSuper
    var tam: CGFloat = 60
    var body: some View {
        let cor = b.cor ?? "", temFig = b.figura?.isEmpty == false, inteira = b.encaixe == "inteira"
        let fundo: Color = cor == "destaque" ? Cor.acento : SuperTabela.cor(cor) ?? (temFig ? (inteira ? Color(white: 0.94) : Color(red: 0.04, green: 0.06, blue: 0.12)) : Color(red: 0.23, green: 0.25, blue: 0.29))
        let escuro = cor == "destaque" || SuperTabela.claro(cor) || (cor.isEmpty && temFig && inteira)
        let forma = RoundedRectangle(cornerRadius: tam * 0.2237, style: .continuous)
        ZStack {
            fundo
            LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom)
            if let f = b.figura, temFig {
                if inteira { FiguraView(id: f).padding(tam * 0.08) }
                else { FiguraView(id: f, preencher: true).frame(width: tam, height: tam).clipped() }
            } else {
                let sig = SuperTabela.sigla(b.rotulo ?? "")
                let txt = (b.icone?.isEmpty == false ? b.icone! : nil) ?? (sig.isEmpty ? SuperTabela.nome(b.tecla) : sig)
                Text(txt).font(.system(size: txt.count > 3 ? tam * 0.22 : tam * 0.4, weight: .bold)).lineLimit(2).minimumScaleFactor(0.5)
                    .multilineTextAlignment(.center).padding(4)
                    .foregroundStyle(escuro ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
                    .shadow(color: .black.opacity(escuro ? 0 : 0.3), radius: 1, y: 1)
            }
        }
        .frame(width: tam, height: tam).clipShape(forma)
        .overlay(forma.stroke(.white.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
    }
}

struct SuperView: View {
    @EnvironmentObject var m: Modelo
    let sup: SuperControle
    /// 2.0.42: botões extras embaixo do controle de um aparelho (sem rolagem própria, com o modo Editar só deles)
    var anexo = false
    @State private var editandoAnexo = false
    private var montando: Bool { anexo ? (editandoAnexo || sup.itens.isEmpty) : m.montando } // botões extras ainda vazios: já abrem editando
    private func montar(_ v: Bool) { if anexo { editandoAnexo = v } else { m.montando = v } }
    /// aparelho sugerido para um botão novo: o do controle, nos botões extras
    private var aparelhoInicial: String? { sup.anexo.flatMap { m.aparelho($0)?.id } ?? m.aparelhos.first?.id }
    @State private var editando: ItemSuper?
    @State private var novoBotao = false
    @State private var etiqueta: ItemSuper?
    @State private var textoEtiqueta = ""
    @State private var renomeando = false
    @State private var nome = ""
    @State private var apagar = false
    @State private var arrasto: (id: String, d: CGSize)?
    @State private var segurando = false
    @State private var tirar: ItemSuper? // 2.0.14: o ✕ do modo Montar pergunta antes de apagar // um dedo num item do modo Montar: a rolagem para

    private var controle: Bool { sup.fundo == "controle" }

    var body: some View {
        VStack(spacing: 8) {
            barra
            if anexo { icones } else {
            if montando { Text(anexo ? "Botões a mais neste controle: uma tecla, um atalho com vários comandos (ex.: um canal) e, se quiser, uma figura. Arraste para mudar de lugar; toque para editar." : "Arraste para mudar de lugar; toque num botão ou numa etiqueta para editar; o ✕ no canto apaga.").font(.caption).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity, alignment: .leading) }
            if sup.itens.isEmpty {
                Text(anexo ? "Nenhum botão a mais ainda. Toque em “＋ Botão”." : montando ? "Toque em “＋ Botão” para escolher um aparelho e uma tecla, ou em “＋ Trackpad”." : "Super controle vazio: toque em Montar.")
                    .font(.footnote).foregroundStyle(Cor.fraco).frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView { corpo.padding(.bottom, 12) }
                .scrollDisabled(segurando)
            }
        }
        .padding(.horizontal, anexo ? 0 : 16)
        .sheet(item: $editando) { b in
            if b.trackpad { EditorTrackpad(sup: sup, item: b, novo: novoBotao).environmentObject(m).presentationDetents([.medium, .large]) }
            else { EditorBotao(sup: sup, item: b, novo: novoBotao).environmentObject(m).presentationDetents([.large]).folhaGrandeNoMac() }
        }
        .alert(etiqueta.map { e in sup.itens.contains { $0.id == e.id } ? "Etiqueta" : "Nova etiqueta" } ?? "", isPresented: Binding(get: { etiqueta != nil }, set: { if !$0 { etiqueta = nil } })) {
            TextField("Ex.: TV da Sala, Claro TV", text: $textoEtiqueta)
            Button("Salvar") { salvarEtiqueta() }
            if let e = etiqueta, sup.itens.contains(where: { $0.id == e.id }) { Button("Apagar", role: .destructive) { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != e.id }) } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Texto sobre um grupo de botões. Depois, arraste para o lugar que quiser.") }
        .confirmationDialog(tirar.map { textoTirar($0) } ?? "", isPresented: Binding(get: { tirar != nil }, set: { if !$0 { tirar = nil } }), titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { if let t = tirar { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != t.id }) }; tirar = nil }
        }
        .alert("Nome do super controle", isPresented: $renomeando) {
            TextField("Nome", text: $nome)
            Button("Salvar") { let n = nome.trimmingCharacters(in: .whitespaces); if !n.isEmpty { m.salvarSuper(sup, nome: n) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog(anexo ? "Apagar todos os botões a mais deste controle?" : "Apagar o super controle “\(sup.nome)”?", isPresented: $apagar, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                Task { do { try await Api.shared.apagarSuper(sup.id); if anexo { editandoAnexo = false } else { m.usarSuper(nil) }; await m.atualizar() } catch { m.aviso = error.localizedDescription } }
            }
        } message: { Text("Os aparelhos e as teclas ensinadas continuam como estão.") }
    }

    // ---------- Meus botões (2.0.43): ícones com o nome embaixo; a área cresce com os botões ----------
    private var emOrdem: [ItemSuper] { sup.itens.filter(\.botao).sorted { ($0.y, $0.x) < ($1.y, $1.x) } }
    private func novoIcone() { novoBotao = true; editando = ItemSuper(id: SuperTabela.novoId(), tipo: "botao", aparelho: aparelhoInicial, tecla: nil, rotulo: "", icone: "", x: 0, y: 0, w: 1, h: 1) }
    private var icones: some View {
        VStack(alignment: .leading, spacing: 8) {
            if montando { Text("Toque num ícone para editar (cor, figura, nome, comandos e posição); o ✕ apaga.").font(.caption).foregroundStyle(Cor.fraco) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 4)], spacing: 14) {
                ForEach(emOrdem) { b in icone(b) }
                if montando || emOrdem.isEmpty {
                    Button { novoIcone() } label: {
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 60 * 0.2237, style: .continuous).stroke(Cor.fraco.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .frame(width: 60, height: 60).overlay(Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(Cor.fraco))
                            Text("Novo").font(.system(size: 11.5)).foregroundStyle(Cor.fraco)
                        }
                    }.buttonStyle(.plain).disabled(m.aparelhos.isEmpty)
                }
            }.padding(.vertical, 6)
        }
    }
    @ViewBuilder private func icone(_ b: ItemSuper) -> some View {
        let falta = b.lista.contains { c in let a = m.aparelho(c.aparelho); return a == nil || (a?.infravermelho == true && !(a?.aprendidas ?? []).contains(c.tecla)) }
        let face = VStack(spacing: 5) {
            IconeSuper(b: b).opacity(falta ? 0.5 : 1)
                .overlay { if falta { RoundedRectangle(cornerRadius: 60 * 0.2237, style: .continuous).stroke(Cor.fraco, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).padding(-3) } }
                .overlay(alignment: .topTrailing) {
                    if b.varios { Text("\(b.lista.count)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(minWidth: 18, minHeight: 18).padding(.horizontal, 2)
                        .background(Cor.cartao2, in: Capsule()).overlay(Capsule().stroke(Cor.linha)).offset(x: 6, y: -6) }
                }
                .modifier(Tremer(ativo: montando))
            Text(b.rotulo ?? "").font(.system(size: 11.5)).foregroundStyle(Color(white: 0.9)).lineLimit(1).frame(maxWidth: 76, minHeight: 14)
        }.frame(width: 76)
        if montando {
            face.contentShape(Rectangle()).onTapGesture { novoBotao = false; editando = b }
                .overlay(alignment: .topLeading) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20).background(Color(red: 0.9, green: 0.28, blue: 0.3), in: Circle())
                        .frame(width: 34, height: 34).contentShape(Rectangle()).offset(x: -6, y: -14)
                        .onTapGesture { tirar = b }.accessibilityLabel("Apagar").accessibilityAddTraits(.isButton)
                }
        } else {
            BotaoTecla(repete: !b.varios && SuperTabela.repete.contains(b.tecla ?? ""), acao: { m.enviar(b, em: sup) }) { face }
                .accessibilityLabel((b.rotulo?.isEmpty == false ? b.rotulo! + ": " : "") + b.lista.map { "\(m.aparelho($0.aparelho)?.nome ?? "") \(SuperTabela.nome($0.tecla))" }.joined(separator: ", "))
        }
    }

    private var barra: some View {
        HStack(spacing: 8) {
            if montando && anexo {
                Text("Meus botões").font(.subheadline.bold())
                Spacer()
                Button("Apagar todos", role: .destructive) { apagar = true }.buttonStyle(.bordered)
                Button("Concluir") { montar(false) }.buttonStyle(.borderedProminent)
            } else if montando {
                Button("＋ Botão") { novoBotao = true; editando = ItemSuper(id: SuperTabela.novoId(), tipo: "botao", aparelho: aparelhoInicial, tecla: nil, x: 0, y: 0, w: 1, h: 1) }
                    .buttonStyle(.borderedProminent).disabled(m.aparelhos.isEmpty)
                Button("＋ Trackpad") { novoBotao = true; editando = ItemSuper(id: SuperTabela.novoId(), tipo: "trackpad", aparelho: aparelhoInicial, x: 0, y: 0, w: 3, h: 3) }
                    .buttonStyle(.bordered).disabled(m.aparelhos.isEmpty)
                Button("＋ Etiqueta") { textoEtiqueta = ""; etiqueta = ItemSuper(id: SuperTabela.novoId(), tipo: "etiqueta", x: 0, y: SuperTabela.fim(sup.itens)) }.buttonStyle(.bordered)
                Spacer()
                if anexo {
                    Button("Apagar todos", role: .destructive) { apagar = true }.buttonStyle(.bordered)
                } else { Menu {
                    Picker("Fundo", selection: Binding(get: { controle ? "controle" : "plano" }, set: { m.salvarSuper(sup, fundo: $0) })) {
                        Label("Plano", systemImage: "rectangle").tag("plano")
                        Label("Desenho de controle", systemImage: "appletvremote.gen4").tag("controle")
                    }
                    Button("Renomear", systemImage: "pencil") { nome = sup.nome; renomeando = true }
                    Button("Apagar", systemImage: "trash", role: .destructive) { apagar = true }
                } label: { Image(systemName: "ellipsis.circle").font(.title3) } }
                Button("Concluir") { montar(false) }.buttonStyle(.borderedProminent)
            } else {
                if anexo { Text("Meus botões").font(.subheadline.bold()) }
                Spacer()
                Button(anexo ? "Editar" : "Montar") { montar(true) }.buttonStyle(.bordered)
            }
        }.font(.footnote.bold()).tint(Cor.acento)
    }

    /// A grade sobre o fundo escolhido: um plano, ou o corpo de um controle remoto (com a janelinha do
    /// infravermelho em cima e o nome embaixo)
    @ViewBuilder private var corpo: some View {
        if controle {
            let forma = UnevenRoundedRectangle(topLeadingRadius: 44, bottomLeadingRadius: 56, bottomTrailingRadius: 56, topTrailingRadius: 44)
            grade
                .padding(.horizontal, 14).padding(.top, 40).padding(.bottom, 46)
                .background {
                    forma.fill(LinearGradient(colors: [Color(red: 0.14, green: 0.17, blue: 0.32), Color(red: 0.08, green: 0.1, blue: 0.2), Color(red: 0.05, green: 0.07, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(forma.stroke(Color(red: 0.18, green: 0.23, blue: 0.39)))
                        .shadow(color: .black.opacity(0.5), radius: 16, y: 10)
                }
                .overlay(alignment: .top) { Capsule().fill(Color.black).frame(width: 34, height: 8).overlay(Capsule().stroke(Color.red.opacity(0.3))).padding(.top, 14).allowsHitTesting(false) }
                .overlay(alignment: .bottom) { Text("CALIVIX").font(.system(size: 10, weight: .bold)).kerning(3.5).foregroundStyle(.white.opacity(0.18)).padding(.bottom, 16).allowsHitTesting(false) }
                .frame(maxWidth: 320).frame(maxWidth: .infinity)
                .padding(.top, 4)
        } else {
            grade.padding(6)
                .background(Color(red: 0.06, green: 0.08, blue: 0.19), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cor.linha.opacity(0.7)).allowsHitTesting(false))
        }
    }

    private var grade: some View {
        GeometryReader { g in
            let col = g.size.width / SuperTabela.colunas, L = SuperTabela.linha
            ZStack(alignment: .topLeading) {
                if montando {
                    Path { p in
                        for i in 1..<4 { p.move(to: CGPoint(x: CGFloat(i) * col, y: 0)); p.addLine(to: CGPoint(x: CGFloat(i) * col, y: g.size.height)) }
                        var y: CGFloat = 0; while y < g.size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y)); y += L / 2 }
                    }.stroke(Cor.linha.opacity(0.5), lineWidth: 0.5)
                }
                // onde o botão arrastado vai se encaixar (vermelho: já tem outro botão lá)
                if let a = arrasto, let b = sup.itens.first(where: { $0.id == a.id && $0.temArea }) {
                    let n = encaixe(b, a.d, col: col), ruim = SuperTabela.sobrepoe(sup.itens, n)
                    RoundedRectangle(cornerRadius: 14).fill((ruim ? Color.red : Cor.acento).opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ruim ? Color.red : Cor.acento, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                        .frame(width: CGFloat(n.w ?? 1) * col - 6, height: CGFloat(n.h ?? 1) * L - 6)
                        .offset(x: CGFloat(n.x) * col + 3, y: CGFloat(n.y) * L + 3)
                        .allowsHitTesting(false)
                }
                ForEach(sup.itens.filter(\.trackpad)) { t in
                    let d = arrasto?.id == t.id ? arrasto!.d : .zero
                    trackpad(t, col: col).frame(width: CGFloat(t.w ?? 3) * col - 6, height: CGFloat(t.h ?? 3) * L - 6)
                        .scaleEffect(arrasto?.id == t.id ? 1.03 : 1)
                        .shadow(color: .black.opacity(arrasto?.id == t.id ? 0.5 : 0), radius: 8, y: 4)
                        .offset(x: CGFloat(t.x) * col + 3 + d.width, y: CGFloat(t.y) * L + 3 + d.height)
                        .zIndex(arrasto?.id == t.id ? 5 : 0)
                }
                ForEach(sup.itens.filter(\.botao)) { b in
                    let d = arrasto?.id == b.id ? arrasto!.d : .zero
                    botao(b, col: col).frame(width: CGFloat(b.w ?? 1) * col - 6, height: CGFloat(b.h ?? 1) * L - 6)
                        .scaleEffect(arrasto?.id == b.id ? 1.06 : 1)
                        .shadow(color: .black.opacity(arrasto?.id == b.id ? 0.5 : 0), radius: 8, y: 4)
                        .offset(x: CGFloat(b.x) * col + 3 + d.width, y: CGFloat(b.y) * L + 3 + d.height)
                        .zIndex(arrasto?.id == b.id ? 5 : 0)
                }
                ForEach(sup.itens.filter { $0.tipo == "etiqueta" }) { e in
                    let d = arrasto?.id == e.id ? arrasto!.d : .zero
                    rotulo(e)
                        .modifier(Montagem(ativo: montando, segurando: $segurando, aoArrastar: { arrasto = (e.id, $0) }, aoSoltar: { soltar(e, $0, col: col) }, aoTocar: { textoEtiqueta = e.texto ?? ""; etiqueta = e }))
                        .overlay(alignment: .topTrailing) { if montando && arrasto == nil { xis(e) } }
                        .offset(x: CGFloat(e.x) * col + d.width, y: CGFloat(e.y) * L - 2 + d.height)
                        .zIndex(arrasto?.id == e.id ? 6 : 3)
                }
            }
            .coordinateSpace(name: "grade")
        }
        .frame(height: CGFloat(max(controle ? 7 : anexo ? 1 : 3, SuperTabela.fim(sup.itens)) + (montando ? 1.5 : 0.3)) * SuperTabela.linha)
    }

    @ViewBuilder private func botao(_ b: ItemSuper, col: CGFloat) -> some View {
        let falta = b.lista.contains { c in let a = m.aparelho(c.aparelho); return a == nil || (a?.infravermelho == true && !(a?.aprendidas ?? []).contains(c.tecla)) }
        let destaque = b.cor == "destaque", cor = SuperTabela.cor(b.cor ?? "")
        let texto = (b.icone?.isEmpty == false ? b.icone : nil) ?? (b.rotulo?.isEmpty == false ? b.rotulo : nil) ?? SuperTabela.nome(b.tecla)
        let mini = (b.w ?? 1) < 1 || (b.h ?? 1) < 1
        let face = Group {
            if let f = b.figura, !f.isEmpty {
                VStack(spacing: 1) {
                    FiguraView(id: f).padding(.horizontal, 3).padding(.top, 3).padding(.bottom, (b.rotulo?.isEmpty == false && !mini) ? 0 : 3)
                    if let r = b.rotulo, !r.isEmpty, !mini { Text(r).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.bottom, 2) }
                }
            } else { Text(texto) }
        }.font(.system(size: mini ? (b.icone?.isEmpty == false ? 13 : 11) : (b.icone?.isEmpty == false ? 19 : 14), weight: .semibold)).lineLimit(2).minimumScaleFactor(0.5)
            .foregroundStyle(destaque ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, mini ? 1 : 0)
            .background(destaque ? Cor.acento : (cor?.opacity(0.3) ?? Cor.cartao2), in: RoundedRectangle(cornerRadius: mini ? 9 : 14))
            .overlay(RoundedRectangle(cornerRadius: mini ? 9 : 14).stroke(destaque ? Cor.acento : (cor ?? Cor.linha), style: StrokeStyle(lineWidth: 1, dash: falta ? [4, 3] : [])))
            .overlay(alignment: .topTrailing) { if b.varios { Text("\(b.lista.count)").font(.system(size: 9, weight: .bold)).foregroundStyle(Cor.fraco).padding(.top, 3).padding(.trailing, 6) } }
            .opacity(falta ? 0.5 : 1)
        if montando {
            face.overlay(RoundedRectangle(cornerRadius: 14).stroke(Cor.fraco.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).padding(-3))
                .modifier(Montagem(ativo: true, segurando: $segurando, aoArrastar: { arrasto = (b.id, $0) }, aoSoltar: { soltarBotao(b, $0, col: col) }, aoTocar: { novoBotao = false; editando = b }))
                .overlay(alignment: .topTrailing) { if arrasto == nil { xis(b) } }
        } else {
            BotaoTecla(repete: !b.varios && SuperTabela.repete.contains(b.tecla ?? ""), acao: { m.enviar(b, em: sup) }) { face }
                .accessibilityLabel(b.lista.map { "\(m.aparelho($0.aparelho)?.nome ?? "") \(SuperTabela.nome($0.tecla))" }.joined(separator: ", "))
        }
    }
    @ViewBuilder private func trackpad(_ t: ItemSuper, col: CGFloat) -> some View {
        let a = m.aparelho(t.aparelho)
        let faltam = a?.infravermelho == true ? SuperTabela.setasTrackpad.filter { !(a?.aprendidas ?? []).contains($0) } : []
        if montando {
            TrackpadView(nome: a?.nome ?? "?", falta: a == nil || !faltam.isEmpty, ativo: false) { _ in }
                .overlay(RoundedRectangle(cornerRadius: 26).stroke(Cor.fraco.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).padding(-3))
                .modifier(Montagem(ativo: true, segurando: $segurando, aoArrastar: { arrasto = (t.id, $0) }, aoSoltar: { soltarBotao(t, $0, col: col) }, aoTocar: { novoBotao = false; editando = t }))
                .overlay(alignment: .topTrailing) { if arrasto == nil { xis(t) } }
        } else {
            TrackpadView(nome: a?.nome ?? "?", falta: a == nil || !faltam.isEmpty, ativo: true, aoSegurar: { segurando = $0 }) { tecla in
                m.enviar(ItemSuper(id: t.id, tipo: "botao", aparelho: t.aparelho, tecla: tecla, x: 0, y: 0), em: sup)
            }
            .accessibilityLabel("Trackpad de \(a?.nome ?? "aparelho")")
        }
    }
    /// o ✕ vermelho no canto de cada item do modo Montar (por fora, para não cobrir os botões pequenos)
    private func xis(_ i: ItemSuper) -> some View {
        let p: CGFloat = (i.w ?? 1) < 1 || (i.h ?? 1) < 1 ? 16 : 20
        return Image(systemName: "xmark").font(.system(size: p * 0.45, weight: .bold)).foregroundStyle(.white)
            .frame(width: p, height: p).background(Color(red: 0.9, green: 0.28, blue: 0.3), in: Circle())
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
            .frame(width: 32, height: 32).contentShape(Rectangle()) // área de toque maior que o desenho
            .offset(x: 14, y: -14)
            .onTapGesture { tirar = i }
            .accessibilityLabel("Apagar").accessibilityAddTraits(.isButton)
    }
    private func textoTirar(_ i: ItemSuper) -> String {
        if i.tipo == "etiqueta" { return "Apagar a etiqueta “\(i.texto ?? "")”?" }
        if i.trackpad { return "Apagar o trackpad?" }
        let n = (i.icone?.isEmpty == false ? i.icone : nil) ?? (i.rotulo?.isEmpty == false ? i.rotulo : nil) ?? SuperTabela.nome(i.tecla)
        return "Apagar o botão “\(n)”?"
    }
    private func rotulo(_ e: ItemSuper) -> some View {
        Text((e.texto ?? "").uppercased()).font(.system(size: 12, weight: .bold)).kerning(0.5).foregroundStyle(Cor.acento)
            .padding(.horizontal, montando ? 9 : 6).padding(.vertical, montando ? 6 : 1).fixedSize()
            .overlay { if montando { RoundedRectangle(cornerRadius: 6).stroke(Cor.fraco.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) } }
            .background { if arrasto?.id == e.id { RoundedRectangle(cornerRadius: 6).fill(Cor.cartao2) } }
            .contentShape(Rectangle())
    }

    // a coluna e a meia linha mais perto de onde o botão está; sem passar das bordas
    private func encaixe(_ b: ItemSuper, _ d: CGSize, col: CGFloat) -> ItemSuper {
        var n = b
        n.x = max(0, min(SuperTabela.colunas - (b.w ?? 1), ((b.x + Double(d.width / col)) * 2).rounded() / 2))
        n.y = max(0, min(SuperTabela.fim(sup.itens) + 2, ((b.y + Double(d.height / SuperTabela.linha)) * 2).rounded() / 2))
        return n
    }
    private func soltarBotao(_ b: ItemSuper, _ d: CGSize, col: CGFloat) {
        let n = encaixe(b, d, col: col)
        arrasto = nil
        if SuperTabela.sobrepoe(sup.itens, n) { m.aviso = "Esse lugar já tem outro botão."; return }
        if n.x == b.x && n.y == b.y { return }
        m.salvarSuper(sup, itens: sup.itens.map { $0.id == b.id ? n : $0 })
    }
    private func soltar(_ e: ItemSuper, _ d: CGSize, col: CGFloat) {
        arrasto = nil
        var n = e
        n.x = max(0, min(SuperTabela.colunas - 0.5, ((e.x + Double(d.width / col)) * 20).rounded() / 20))
        n.y = max(0, min(SuperTabela.fim(sup.itens) + 2, ((e.y + Double(d.height / SuperTabela.linha)) * 20).rounded() / 20))
        if n.x == e.x && n.y == e.y { return }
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

/// Acrescentar ou editar um trackpad: o aparelho e o tamanho na grade.
struct EditorTrackpad: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let sup: SuperControle
    @State var item: ItemSuper
    let novo: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Aparelho", selection: Binding(get: { item.aparelho ?? "" }, set: { item.aparelho = $0 })) {
                        ForEach(m.aparelhos) { a in Text(a.nome + (a.infravermelho ? " (infravermelho)" : "")).tag(a.id) }
                    }
                } footer: {
                    let a = m.aparelho(item.aparelho)
                    let faltam = a?.infravermelho == true ? SuperTabela.setasTrackpad.filter { !(a?.aprendidas ?? []).contains($0) } : []
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Como o do Apple Remote: deslize para mover a seleção (uma seta a cada pedacinho), toque no meio para OK e na borda para a seta daquele lado (segurando, repete).")
                        if let a, !faltam.isEmpty { Text("Falta ensinar a \(a.nome): \(faltam.map { SuperTabela.nome($0) }.joined(separator: ", ")). Ensine no controle dele antes de usar.") }
                    }
                }
                Section("Tamanho") {
                    Stepper("Largura: \(Int(item.w ?? 3))", value: Binding(get: { item.w ?? 3 }, set: { item.w = $0 }), in: 2...4, step: 1)
                    Stepper("Altura: \(Int(item.h ?? 3))", value: Binding(get: { item.h ?? 3 }, set: { item.h = $0 }), in: 2...6, step: 1)
                }
                if !novo {
                    Section { Button("Apagar trackpad", role: .destructive) { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != item.id }); fechar() } }
                }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            .navigationTitle(novo ? "Novo trackpad" : "Trackpad").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button(novo ? "Acrescentar" : "Salvar") { salvar() }.disabled(item.aparelho == nil) }
            }
        }
    }
    private func salvar() {
        var n = item
        let outros = sup.itens.filter { $0.id != n.id }
        if n.x + (n.w ?? 3) > SuperTabela.colunas { n.x = SuperTabela.colunas - (n.w ?? 3) }
        if novo || SuperTabela.sobrepoe(outros, n) { let l = SuperTabela.lugarLivre(outros, w: n.w ?? 3, h: n.h ?? 3); n.x = l.0; n.y = l.1 }
        m.salvarSuper(sup, itens: novo ? sup.itens + [n] : sup.itens.map { $0.id == n.id ? n : $0 })
        fechar()
    }
}

/// Montar: um gesto só para tocar e arrastar. Começa no primeiro toque (para a rolagem na hora); andou menos de
/// 6 pontos = toque (edita); mais = arrasto, medido no espaço da grade.
private struct Montagem: ViewModifier {
    let ativo: Bool
    @Binding var segurando: Bool
    let aoArrastar: (CGSize) -> Void
    let aoSoltar: (CGSize) -> Void
    let aoTocar: () -> Void
    @State private var andou = false
    func body(content: Content) -> some View {
        if ativo {
            content.contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("grade"))
                        .onChanged { g in
                            if !segurando { segurando = true }
                            if !andou && hypot(g.translation.width, g.translation.height) >= 6 { andou = true }
                            if andou { aoArrastar(g.translation) }
                        }
                        .onEnded { g in
                            if andou { aoSoltar(g.translation) } else { aoTocar() }
                            andou = false; segurando = false
                        }
                )
        } else { content }
    }
}

/// Acrescentar ou editar um botão: um comando (aparelho e tecla) ou vários (em sequência, com espera antes de
/// cada um, ou ao mesmo tempo), e a aparência (símbolo ou nome, cor e tamanho).
struct EditorBotao: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let sup: SuperControle
    @State var item: ItemSuper
    let novo: Bool
    @State private var simbolo = true
    @State private var varios = false
    @State private var cmds: [ComandoSuper] = []
    @State private var modo = "sequencia"
    @State private var foto: PhotosPickerItem?
    @State private var enviandoFigura = false
    @State private var ajustando: AjusteAberto? // 2.0.44: a tela de ajuste da figura no ícone
    @State private var novaTecla: Int? // -1: a tecla do botão de um comando; 0…: a do comando i
    @State private var nomeNovaTecla = ""
    @State private var pos = 0 // Meus botões: a posição do ícone (0 = o primeiro)
    /// 2.0.43: botão de “Meus botões” (ícone com o nome embaixo)
    private var ico: Bool { sup.anexo != nil }
    private var emOrdem: [ItemSuper] { sup.itens.filter(\.botao).sorted { ($0.y, $0.x) < ($1.y, $1.x) } }

    init(sup: SuperControle, item: ItemSuper, novo: Bool) {
        self.sup = sup; self._item = State(initialValue: item); self.novo = novo
        let ordem = sup.itens.filter(\.botao).sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        self._pos = State(initialValue: ordem.firstIndex { $0.id == item.id } ?? ordem.count)
        self._simbolo = State(initialValue: novo || item.icone?.isEmpty == false)
        self._varios = State(initialValue: item.varios)
        self._cmds = State(initialValue: item.varios ? item.comandos! : [])
        self._modo = State(initialValue: item.modo ?? "sequencia")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Comandos", selection: Binding(get: { varios }, set: { mudarVarios($0) })) { Text("Um comando").tag(false); Text("Vários comandos").tag(true) }
                        .pickerStyle(.segmented)
                } footer: { if varios { Text(modo == "junto" ? "Todos ao mesmo tempo (ex.: ligar a TV e o receptor juntos)." : "Um depois do outro, na ordem da lista. “Esperar antes” dá tempo ao aparelho (ex.: ligar a TV e esperar 3 s antes de trocar a entrada).") } }
                if varios { secaoVarios } else { secaoUm }
                if ico { secaoIcone } else { secaoAparencia }
                if !novo {
                    Section { Button("Apagar botão", role: .destructive) { m.salvarSuper(sup, itens: sup.itens.filter { $0.id != item.id }); fechar() } }
                }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            // a prévia do ícone fica à vista enquanto rola o formulário
            .safeAreaInset(edge: .top, spacing: 0) { if ico { previa } }
            .onAppear { m.editando += 1 }
            .onDisappear { m.editando = max(0, m.editando - 1) }
            .alert("Tecla nova", isPresented: Binding(get: { novaTecla != nil }, set: { if !$0 { novaTecla = nil } })) {
                TextField("Ex.: Netflix, Gravações", text: $nomeNovaTecla)
                Button("Criar") { criarTecla() }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Uma tecla que o controle original tem e esta tela não. Depois, ensine-a no controle do aparelho (Ensinar).") }
            .onChange(of: foto) { _, f in if let f { carregarFigura(f) } }
            #if !targetEnvironment(macCatalyst)
            .sheet(item: $ajustando) { a in
                AjusteFiguraView(orig: a.orig, inicial: a.ajuste, cor: corDoIcone) { r in usarAjuste(a.orig, r) }
            }
            #endif
            .navigationTitle(novo ? "Novo botão" : "Botão").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button(novo ? "Acrescentar" : "Salvar") { salvar() }.disabled(!pronto) }
            }
        }
        #if targetEnvironment(macCatalyst)
        // Mac: uma terceira folha (controle → editor → ajuste) o Catalyst fecha sozinho logo depois de abrir;
        // aqui o ajuste cobre o editor e fecha voltando a ele
        .overlay {
            if let a = ajustando {
                AjusteFiguraView(orig: a.orig, inicial: a.ajuste, cor: corDoIcone, aoFechar: { ajustando = nil }) { r in usarAjuste(a.orig, r) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Cor.fundo.ignoresSafeArea())
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: ajustando?.id)
        #endif
    }

    private var pronto: Bool { varios ? cmds.count >= 2 && cmds.allSatisfy { !$0.tecla.isEmpty && !$0.aparelho.isEmpty } : item.tecla != nil && item.aparelho != nil }

    // ---------- um comando ----------
    @ViewBuilder private var secaoUm: some View {
        Section("Aparelho") {
            Picker("Aparelho", selection: Binding(get: { item.aparelho ?? "" }, set: { item.aparelho = $0; item.tecla = nil })) {
                ForEach(m.aparelhos) { a in Text(a.nome + (a.infravermelho ? " (infravermelho)" : "")).tag(a.id) }
            }
        }
        Section {
            let ap = m.aparelho(item.aparelho)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                ForEach(teclas(ap), id: \.self) { t in
                    let falta = ap?.infravermelho == true && !(ap?.aprendidas ?? []).contains(t)
                    Button { item.tecla = t; sugerir(t) } label: {
                        Text(SuperTabela.nome(t)).font(.footnote).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(item.tecla == t ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(item.tecla == t ? Cor.acento : Cor.linha, style: StrokeStyle(lineWidth: 1, dash: falta ? [3, 3] : [])))
                            .foregroundStyle(item.tecla == t ? Cor.acento : .white)
                    }.buttonStyle(.plain)
                }
                if ap?.infravermelho == true {
                    Button { nomeNovaTecla = ""; novaTecla = -1 } label: {
                        Label("Tecla nova", systemImage: "plus").font(.footnote).frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Cor.linha, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }.buttonStyle(.plain).foregroundStyle(Cor.fraco)
                }
            }
        } header: { Text("Tecla") } footer: { if m.aparelho(item.aparelho)?.infravermelho == true { Text("As tracejadas ainda não foram ensinadas a esse aparelho: ensine no controle dele antes de usar.") } }
    }

    // ---------- vários comandos ----------
    @ViewBuilder private var secaoVarios: some View {
        Section {
            Picker("Como", selection: $modo) { Text("Em sequência").tag("sequencia"); Text("Ao mesmo tempo").tag("junto") }.pickerStyle(.segmented)
        }
        Section {
            ForEach(cmds.indices, id: \.self) { i in passo(i) }
                .onDelete { idx in if cmds.count - idx.count >= 2 { cmds.remove(atOffsets: idx) } }
            if cmds.count < 12 {
                Button { cmds.append(ComandoSuper(aparelho: cmds.last?.aparelho ?? m.aparelhos.first?.id ?? "", tecla: "", espera: 500)) } label: { Label("Comando", systemImage: "plus") }
            }
        } header: { Text("Comandos") } footer: { Text("Use as setas para mudar a ordem; deslize para a esquerda para tirar um comando.") }
    }
    private func passo(_ i: Int) -> some View {
        let ap = m.aparelho(cmds[i].aparelho)
        return HStack(alignment: .top, spacing: 10) {
            Text("\(i + 1)").font(.caption.bold()).foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                .frame(width: 22, height: 22).background(Cor.acento, in: Circle()).padding(.top, 4)
            VStack(alignment: .leading, spacing: 6) {
                Picker("Aparelho", selection: Binding(get: { cmds[i].aparelho }, set: { cmds[i].aparelho = $0; cmds[i].tecla = "" })) {
                    ForEach(m.aparelhos) { a in Text(a.nome + (a.infravermelho ? " (IR)" : "")).tag(a.id) }
                }.pickerStyle(.menu).labelsHidden()
                Picker("Tecla", selection: Binding(get: { cmds[i].tecla }, set: { if $0 == "+nova" { nomeNovaTecla = ""; novaTecla = i; return }; cmds[i].tecla = $0; if i == 0 { sugerir($0) } })) {
                    Text("Escolha a tecla…").tag("")
                    ForEach(teclas(ap), id: \.self) { t in
                        let falta = ap?.infravermelho == true && !(ap?.aprendidas ?? []).contains(t)
                        Text(SuperTabela.nome(t) + (falta ? " (não ensinada)" : "")).tag(t)
                    }
                    if !cmds[i].tecla.isEmpty && !teclas(ap).contains(cmds[i].tecla) { Text(SuperTabela.nome(cmds[i].tecla) + " (não ensinada)").tag(cmds[i].tecla) }
                    if ap?.infravermelho == true { Text("＋ Tecla nova…").tag("+nova") }
                }.pickerStyle(.menu).labelsHidden()
                if modo != "junto" && i > 0 {
                    Stepper {
                        Text("Esperar antes: ").foregroundStyle(Cor.fraco) + Text(String(format: "%.1f s", cmds[i].espera / 1000).replacingOccurrences(of: ".", with: ",")).bold()
                    } onIncrement: { cmds[i].espera = SuperTabela.passoEspera(cmds[i].espera, 1) }
                      onDecrement: { cmds[i].espera = SuperTabela.passoEspera(cmds[i].espera, -1) }
                        .font(.footnote)
                }
            }
            VStack(spacing: 6) {
                Button { mover(i, i - 1) } label: { Image(systemName: "arrow.up") }.disabled(i == 0)
                Button { mover(i, i + 1) } label: { Image(systemName: "arrow.down") }.disabled(i == cmds.count - 1)
            }.buttonStyle(.bordered).font(.caption).padding(.top, 2)
        }
    }
    private func mover(_ i: Int, _ k: Int) {
        guard cmds.indices.contains(k) else { return }
        withAnimation { cmds.swapAt(i, k) }
        if i == 0 || k == 0 { sugerir(cmds[0].tecla) }
    }
    private func mudarVarios(_ v: Bool) {
        guard v != varios else { return }
        if v {
            cmds = [ComandoSuper(aparelho: item.aparelho ?? m.aparelhos.first?.id ?? "", tecla: item.tecla ?? "", espera: 0)]
            cmds.append(ComandoSuper(aparelho: cmds[0].aparelho, tecla: "", espera: 500))
        } else if let c = cmds.first { item.aparelho = c.aparelho; item.tecla = c.tecla.isEmpty ? nil : c.tecla }
        varios = v
    }

    // ---------- aparência ----------
    @ViewBuilder private var secaoAparencia: some View {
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
                TextField("Nome no botão (ex.: Ligar tudo)", text: Binding(get: { item.rotulo ?? "" }, set: { item.rotulo = String($0.prefix(24)) }))
            }
            HStack(spacing: 10) {
                Text("Figura").foregroundStyle(Cor.fraco)
                if let f = item.figura, !f.isEmpty {
                    FiguraView(id: f).frame(width: 44, height: 44).background(Cor.cartao2, in: RoundedRectangle(cornerRadius: 8))
                }
                Spacer()
                if enviandoFigura { ProgressView() }
                PhotosPicker(selection: $foto, matching: .images) { Text(item.figura?.isEmpty == false ? "Trocar" : "Escolher imagem") }.buttonStyle(.bordered)
                if item.figura?.isEmpty == false { Button("Tirar") { item.figura = nil }.buttonStyle(.bordered) }
            }
            if item.figura?.isEmpty != false { Text("Opcional: uma imagem por cima do botão para reconhecê-lo (ex.: o logo do canal). Com “Nome”, o nome aparece embaixo da figura.").font(.caption).foregroundStyle(Cor.fraco) }
            cores
            Stepper("Largura: \(SuperTabela.fracao(item.w ?? 1))", value: Binding(get: { item.w ?? 1 }, set: { item.w = $0 }), in: 0.5...4, step: 0.5)
            Stepper("Altura: \(SuperTabela.fracao(item.h ?? 1))", value: Binding(get: { item.h ?? 1 }, set: { item.h = $0 }), in: 0.5...2, step: 0.5)
        }
    }

    // ---------- cores (2.0.43: a paleta maior e qualquer outra pelo seletor do sistema) ----------
    @ViewBuilder private var cores: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cor").foregroundStyle(Cor.fraco)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 32), spacing: 8)], spacing: 8) {
                ForEach(SuperTabela.cores, id: \.0) { c in
                    let sel = (item.cor ?? "") == c.0
                    Button { item.cor = c.0 } label: {
                        Circle().fill(c.0 == "destaque" ? Cor.acento : SuperTabela.cor(c.0) ?? Cor.cartao2).frame(width: 30, height: 30)
                            .overlay { if c.0.isEmpty { Text("A").font(.caption.bold()).foregroundStyle(.white) } else if c.0 == "destaque" { Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02)) } }
                            .overlay(Circle().stroke(sel ? Color.white : Cor.linha, lineWidth: sel ? 2.5 : 1))
                            .padding(2)
                    }.buttonStyle(.plain).accessibilityLabel(c.1).accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            ColorPicker("Outra cor", selection: Binding(get: { SuperTabela.cor(item.cor ?? "") ?? Color(red: 0.24, green: 0.39, blue: 0.87) }, set: { if let h = SuperTabela.hex($0) { item.cor = h } }), supportsOpacity: false)
        }
    }

    // ---------- Meus botões: o ícone ----------
    private var previa: some View {
        VStack(spacing: 6) {
            IconeSuper(b: itemFinal, tam: 76)
            Text(item.rotulo?.isEmpty == false ? item.rotulo! : " ").font(.system(size: 13)).foregroundStyle(Color(white: 0.9)).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 8)
        .background(Cor.fundo.opacity(0.97))
        .overlay(alignment: .bottom) { Rectangle().fill(Cor.linha.opacity(0.6)).frame(height: 0.5) }
    }
    /// o botão como vai ficar (para a prévia: os comandos de agora)
    private var itemFinal: ItemSuper {
        var n = item
        if varios, let c = cmds.first { n.aparelho = c.aparelho; n.tecla = c.tecla.isEmpty ? nil : c.tecla }
        return n
    }
    @ViewBuilder private var secaoIcone: some View {
        Section {
            TextField("Nome embaixo do ícone (ex.: Globo, Netflix)", text: Binding(get: { item.rotulo ?? "" }, set: { item.rotulo = String($0.prefix(24)) }))
            VStack(alignment: .leading, spacing: 8) {
                Text("Símbolo no ícone (sem figura)").foregroundStyle(Cor.fraco)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                    ForEach([("", "Iniciais do nome")] + SuperTabela.simbolos, id: \.0) { s in
                        let sel = (item.icone ?? "") == s.0
                        Button { item.icone = s.0 } label: {
                            Text(s.0.isEmpty ? "Aa" : s.0).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 36)
                                .background(sel ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel ? Cor.acento : Cor.linha))
                        }.buttonStyle(.plain).accessibilityLabel(s.1)
                    }
                }
            }
            HStack(spacing: 10) {
                Text("Figura").foregroundStyle(Cor.fraco)
                Spacer()
                if enviandoFigura { ProgressView() }
                PhotosPicker(selection: $foto, matching: .images) { Text(item.figura?.isEmpty == false ? "Trocar" : "Escolher imagem") }.buttonStyle(.bordered)
                if item.figura?.isEmpty == false { Button("Tirar") { item.figura = nil; item.encaixe = nil; item.figuraOrig = nil; item.ajuste = nil }.buttonStyle(.bordered) }
            }
            if let f = item.figura, !f.isEmpty {
                Button { abrirAjuste() } label: { Label("Ajustar a figura no ícone", systemImage: "crop") }
            }
            cores
            Stepper("Posição: \(pos + 1)º", value: $pos, in: 0...max(0, emOrdem.count - (novo ? 0 : 1)))
        } header: { Text("Ícone") } footer: {
            Text("A figura (ex.: o logo do canal) preenche o ícone; em “Ajustar”, arraste e aproxime para encaixá-la como quiser, com a cor do ícone em volta. Ela vale em todos os aparelhos: iPhone, iPad, relógio, box e computador.")
        }
    }

    private func teclas(_ ap: Aparelho?) -> [String] {
        if ap?.infravermelho == true { // as de sempre e as que o usuário criou e ensinou (2.0.42)
            var l = SuperTabela.teclasIr(ap?.layout)
            for t in ap?.aprendidas ?? [] where !l.contains(t) { l.append(t) }
            if ap?.id == item.aparelho, let t = item.tecla, !l.contains(t) { l.append(t) }
            return SuperTabela.ordenar(l)
        }
        return SuperTabela.ordenar((m.situacao?.teclas ?? []).filter { SuperTabela.nomes[$0] != nil })
    }
    /// "Netflix" → NETFLIX (o formato das teclas: letras maiúsculas, números e _)
    static func teclaDoNome(_ n: String) -> String {
        let s = n.folding(options: .diacriticInsensitive, locale: Locale(identifier: "pt_BR")).uppercased()
        var t = String(s.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "_" })
        while t.contains("__") { t = t.replacingOccurrences(of: "__", with: "_") }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if t.isEmpty { return "" }
        if !(t.first!.isLetter) { t = "T_" + t }
        return String(t.prefix(20))
    }
    private func criarTecla() {
        let t = Self.teclaDoNome(nomeNovaTecla)
        guard !t.isEmpty, let i = novaTecla else { novaTecla = nil; return }
        if i < 0 {
            item.tecla = t
            if simbolo && !ico { simbolo = false }
            if item.rotulo?.isEmpty != false { item.rotulo = String(nomeNovaTecla.trimmingCharacters(in: .whitespaces).prefix(24)) }
        } else if cmds.indices.contains(i) { cmds[i].tecla = t }
        novaTecla = nil
    }
    private func carregarFigura(_ f: PhotosPickerItem) {
        enviandoFigura = true
        Task {
            defer { enviandoFigura = false; foto = nil }
            do {
                guard let d = try await f.loadTransferable(type: Data.self), let png = FiguraView.preparar(d) else { m.aviso = "Não deu para abrir essa imagem."; return }
                let id = try await Api.shared.enviarFigura(png, tipo: "image/png")
                if ico { if item.figura?.isEmpty != false { item.figura = id; item.figuraOrig = nil; item.ajuste = nil }; ajustando = AjusteAberto(orig: id, ajuste: nil) }
                else { item.figura = id }
            } catch { m.aviso = error.localizedDescription }
        }
    }
    /// 2.0.44: reabre o ajuste sobre a figura original, no ponto em que ficou
    private func abrirAjuste() {
        guard let f = item.figura else { return }
        if let o = item.figuraOrig, !o.isEmpty { ajustando = AjusteAberto(orig: o, ajuste: item.ajuste) }
        else { ajustando = AjusteAberto(orig: f, ajuste: item.encaixe == "inteira" ? AjusteFigura(z: 0, x: 0, y: 0) : nil) }
    }
    private var corDoIcone: Color {
        let c = item.cor ?? ""
        return c == "destaque" ? Cor.acento : SuperTabela.cor(c) ?? Color(red: 0.23, green: 0.25, blue: 0.29)
    }
    private func usarAjuste(_ orig: String, _ r: (Data, AjusteFigura)) {
        enviandoFigura = true
        Task {
            defer { enviandoFigura = false }
            do {
                item.figura = try await Api.shared.enviarFigura(r.0, tipo: "image/png")
                item.figuraOrig = orig; item.ajuste = r.1; item.encaixe = nil
            } catch { m.aviso = error.localizedDescription }
        }
    }
    // símbolo e cor sugeridos pela tecla (dá para trocar)
    private func sugerir(_ t: String) {
        guard !t.isEmpty else { return }
        if ico { if let c = SuperTabela.corDaTecla[t], item.cor?.isEmpty != false { item.cor = c }; return }
        if let s = SuperTabela.simboloDaTecla[t], item.icone?.isEmpty != false || SuperTabela.simbolos.contains(where: { $0.0 == item.icone }) { item.icone = s }
        if SuperTabela.simboloDaTecla[t] == nil && simbolo && item.icone?.isEmpty != false { simbolo = false }
        if let c = SuperTabela.corDaTecla[t], item.cor?.isEmpty != false { item.cor = c }
    }
    private func salvar() {
        var n = item
        if varios {
            let lista = cmds.enumerated().map { i, c in ComandoSuper(aparelho: c.aparelho, tecla: c.tecla, espera: i == 0 ? 0 : c.espera) }
            n.comandos = lista; n.modo = modo
            n.aparelho = lista[0].aparelho; n.tecla = lista[0].tecla
        } else { n.comandos = nil; n.modo = nil }
        if ico { // ícones na ordem escolhida, 4 por linha na grade (a mesma ordem nos outros apps)
            n.rotulo = (n.rotulo ?? "").trimmingCharacters(in: .whitespaces); n.icone = n.icone ?? ""; n.w = 1; n.h = 1
            if n.figura?.isEmpty != false { n.figura = nil; n.encaixe = nil; n.figuraOrig = nil; n.ajuste = nil }
            var lista = emOrdem.filter { $0.id != n.id }
            lista.insert(n, at: max(0, min(lista.count, pos)))
            for i in lista.indices { lista[i].x = Double(i % Int(SuperTabela.colunas)); lista[i].y = Double(i / Int(SuperTabela.colunas)) }
            m.salvarSuper(sup, itens: lista + sup.itens.filter { !$0.botao })
            fechar(); return
        }
        if simbolo && n.icone?.isEmpty != false { simbolo = false }
        if simbolo { n.rotulo = "" } else { n.icone = ""; n.rotulo = (n.rotulo ?? "").trimmingCharacters(in: .whitespaces) }
        let outros = sup.itens.filter { $0.id != n.id }
        if n.x + (n.w ?? 1) > SuperTabela.colunas { n.x = SuperTabela.colunas - (n.w ?? 1) }
        if novo || SuperTabela.sobrepoe(outros, n) { let l = SuperTabela.lugarLivre(outros, w: n.w ?? 1, h: n.h ?? 1); n.x = l.0; n.y = l.1 }
        m.salvarSuper(sup, itens: novo ? sup.itens + [n] : sup.itens.map { $0.id == n.id ? n : $0 })
        fechar()
    }
}

/// 2.0.43: os ícones balançam no modo Editar, como na tela de início do iPhone
struct Tremer: ViewModifier {
    let ativo: Bool
    @State private var lado = false
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(ativo ? (lado ? 1.6 : -1.6) : 0))
            .onAppear { comecar() }
            .onChange(of: ativo) { _, _ in comecar() }
    }
    private func comecar() {
        guard ativo else { lado = false; return }
        withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true).delay(Double.random(in: 0...0.1))) { lado = true }
    }
}


// ---------- 2.0.44: ajuste da figura no ícone ----------
struct AjusteAberto: Identifiable { let orig: String; let ajuste: AjusteFigura?; var id: String { orig } }

/// Encaixar a figura no ícone como a foto de perfil: arrastar para posicionar e aproximar ou afastar (com dois dedos ou
/// a barra) até caber inteira; a sobra aparece escurecida fora do molde e, dentro dele, a cor do ícone fica por trás.
/// “Usar” devolve o quadrado pronto (PNG 512×512, transparente onde não há figura) e o ajuste.
struct AjusteFiguraView: View {
    let orig: String
    let inicial: AjusteFigura?
    let cor: Color
    /// Mac: o ajuste aparece por cima do editor (não numa folha); fechar é voltar a ele
    var aoFechar: (() -> Void)? = nil
    let pronto: ((Data, AjusteFigura)) -> Void
    @Environment(\.dismiss) private var dispensar
    private func fechar() { if let f = aoFechar { f() } else { dispensar() } }
    @State private var img: UIImage?
    @State private var z = 1.0
    @State private var x = 0.0
    @State private var y = 0.0
    @State private var inicio: (z: Double, x: Double, y: Double)?
    private let zMax = 5.0
    private var zMin: Double { guard let i = img else { return 0.2 }; return Double(min(i.size.width, i.size.height) / max(i.size.width, i.size.height)) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Arraste para posicionar; aproxime ou afaste com dois dedos ou com a barra.").font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                GeometryReader { g in
                    let A = min(g.size.width, g.size.height), L = A * 0.8
                    ZStack {
                        Color(white: 0.06)
                        RoundedRectangle(cornerRadius: L * 0.2237, style: .continuous).fill(cor).frame(width: L, height: L)
                        if let i = img {
                            let esc = L / min(i.size.width, i.size.height) * z
                            Image(uiImage: i).resizable().frame(width: i.size.width * esc, height: i.size.height * esc)
                                .position(x: A / 2 + x * L, y: A / 2 + y * L)
                        } else { ProgressView() }
                        // fora do molde, escurecido; o contorno do ícone por cima
                        Rectangle().fill(.black.opacity(0.6))
                            .mask(Rectangle().overlay(RoundedRectangle(cornerRadius: L * 0.2237, style: .continuous).frame(width: L, height: L).blendMode(.destinationOut)).compositingGroup())
                            .allowsHitTesting(false)
                        RoundedRectangle(cornerRadius: L * 0.2237, style: .continuous).stroke(.white.opacity(0.6), lineWidth: 1.5).frame(width: L, height: L).allowsHitTesting(false)
                    }
                    .frame(width: A, height: A).clipShape(RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                    .gesture(SimultaneousGesture(
                        DragGesture().onChanged { v in
                            let i = inicio ?? (z, x, y); if inicio == nil { inicio = i }
                            x = i.x + v.translation.width / L; y = i.y + v.translation.height / L; limitar()
                        }.onEnded { _ in inicio = nil },
                        MagnifyGesture().onChanged { v in
                            let i = inicio ?? (z, x, y); if inicio == nil { inicio = i }
                            z = i.z * v.magnification; limitar()
                        }.onEnded { _ in inicio = nil }))
                    .frame(maxWidth: .infinity)
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 420)
                HStack {
                    Image(systemName: "minus.magnifyingglass").foregroundStyle(Cor.fraco)
                    Slider(value: Binding(get: { log(z / zMin) / log(zMax / zMin) }, set: { z = zMin * pow(zMax / zMin, $0); limitar() }), in: 0...1)
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(Cor.fraco)
                }.frame(maxWidth: 420)
                HStack {
                    Button("Centralizar") { x = 0; y = 0 }.buttonStyle(.bordered)
                    Button("Inteira") { x = 0; y = 0; z = zMin }.buttonStyle(.bordered)
                }
                Spacer()
            }
            .padding()
            .background(Cor.fundo)
            .navigationTitle("Ajustar a figura").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Usar") { usar() }.disabled(img == nil) }
            }
            .task {
                if let d = try? await Api.shared.figura(orig), let i = UIImage(data: d) {
                    img = i
                    if let a = inicial { z = a.z; x = a.x; y = a.y } else { z = 1; x = 0; y = 0 }
                    limitar()
                }
            }
        }
    }
    private func limitar() {
        z = min(zMax, max(zMin, z))
        guard let i = img else { return }
        let m = 0.5 + 0.5 * z * Double(max(i.size.width, i.size.height) / min(i.size.width, i.size.height))
        x = max(-m, min(m, x)); y = max(-m, min(m, y))
    }
    private func usar() {
        guard let i = img else { return }
        let L: CGFloat = 512, esc = L / min(i.size.width, i.size.height) * z
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let png = UIGraphicsImageRenderer(size: CGSize(width: L, height: L), format: f).pngData { _ in
            let w = i.size.width * esc, h = i.size.height * esc
            i.draw(in: CGRect(x: L / 2 + x * L - w / 2, y: L / 2 + y * L - h / 2, width: w, height: h))
        }
        pronto((png, AjusteFigura(z: (z * 10000).rounded() / 10000, x: (x * 10000).rounded() / 10000, y: (y * 10000).rounded() / 10000)))
        fechar()
    }
}

extension View {
    /// Mac: as folhas do editor de botões abrem com tamanho de página (dentro do controle, que já é uma folha, o
    /// Catalyst as abria baixinhas, com o formulário espremido). No iPhone e no iPad não muda nada.
    @ViewBuilder func folhaGrandeNoMac() -> some View {
        #if targetEnvironment(macCatalyst)
        if #available(macCatalyst 18.0, *) { presentationSizing(.page) } else { frame(minWidth: 520, minHeight: 640) }
        #else
        self
        #endif
    }
}
