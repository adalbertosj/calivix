// 2.0.47: a escolha do controle como a tela de início do iPhone: cada aparelho (e cada super controle) é um ícone,
// com cor, símbolo e figura escolhidos à mão (os mesmos de "Meus botões", com o ajuste da figura). O ícone se
// escolhe ao adicionar o aparelho e se troca depois (tocar e segurar › Personalizar ícone).
import SwiftUI
import PhotosUI

extension Aparelho.Visual {
    /// o ícone desenhado pelo mesmo quadrado de "Meus botões"
    func item(nome: String, id: String = "") -> ItemSuper {
        ItemSuper(id: id, tipo: "botao", aparelho: nil, tecla: nil, rotulo: nome, icone: simbolo, cor: cor, texto: nil,
                  x: 0, y: 0, w: nil, h: nil, comandos: nil, modo: nil, figura: figura, encaixe: encaixe, figuraOrig: figuraOrig, ajuste: ajuste)
    }
}

/// O ícone de um aparelho com o nome embaixo, como um app na tela de início
struct IconeAparelho: View {
    let nome: String
    let visual: Aparelho.Visual?
    var tam: CGFloat = 60
    var body: some View {
        VStack(spacing: 5) {
            IconeSuper(b: (visual ?? Aparelho.Visual()).item(nome: nome), tam: tam)
            Text(nome).font(.system(size: 12)).foregroundStyle(Color(white: 0.92)).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: tam + 18)
        }
    }
}

/// A grade de ícones dos aparelhos e super controles; tocar escolhe o controle
struct GradeControles: View {
    @EnvironmentObject var m: Modelo
    let escolher: () -> Void
    @Binding var personalizando: Aparelho?
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 10)], spacing: 16) {
            ForEach(m.aparelhos.filter(\.pronto)) { a in
                Button { m.usar(a); escolher() } label: {
                    IconeAparelho(nome: a.nome, visual: a.visual)
                        .overlay(alignment: .topTrailing) {
                            if m.superAtual == nil && m.atual?.id == a.id { Circle().fill(Cor.acento).frame(width: 12, height: 12).overlay(Circle().stroke(.black.opacity(0.4))).offset(x: 4, y: -4) }
                        }
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Personalizar ícone", systemImage: "paintbrush") { personalizando = a } }
                .accessibilityLabel("Controlar \(a.nome)")
            }
            ForEach(m.supers) { s in
                Button { m.usarSuper(s); escolher() } label: {
                    IconeAparelho(nome: s.nome, visual: Aparelho.Visual(cor: "destaque", simbolo: "★"))
                }.buttonStyle(.plain).accessibilityLabel("Super controle \(s.nome)")
            }
        }
        .padding(.vertical, 8)
    }
}

/// Escolher o ícone de um aparelho: símbolo (ou as iniciais do nome), figura com ajuste e cor
struct EditarIconeAparelhoView: View {
    @EnvironmentObject var m: Modelo
    @Environment(\.dismiss) private var fechar
    let nome: String
    let inicial: Aparelho.Visual?
    let pronto: (Aparelho.Visual?) -> Void
    @State private var v = Aparelho.Visual()
    @State private var foto: PhotosPickerItem?
    @State private var enviando = false
    @State private var ajustando: AjusteAberto?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack { Spacer(); IconeAparelho(nome: nome.isEmpty ? "Aparelho" : nome, visual: v, tam: 76); Spacer() }.padding(.vertical, 6)
                }
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                        ForEach([("", "Iniciais do nome"), ("📺", "TV"), ("📡", "Receptor"), ("🔊", "Som"), ("🎮", "Videogame")] + SuperTabela.simbolos, id: \.0) { s in
                            let sel = (v.simbolo ?? "") == s.0
                            Button { v.simbolo = s.0 } label: {
                                Text(s.0.isEmpty ? "Aa" : s.0).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 36)
                                    .background(sel ? Cor.acento.opacity(0.2) : Cor.cartao2, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(sel ? Cor.acento : Cor.linha))
                            }.buttonStyle(.plain).accessibilityLabel(s.1)
                        }
                    }
                } header: { Text("Símbolo (sem figura)") }
                Section {
                    HStack(spacing: 10) {
                        Text("Figura").foregroundStyle(Cor.fraco)
                        Spacer()
                        if enviando { ProgressView() }
                        PhotosPicker(selection: $foto, matching: .images) { Text(v.figura?.isEmpty == false ? "Trocar" : "Escolher imagem") }.buttonStyle(.bordered)
                        if v.figura?.isEmpty == false { Button("Tirar") { v.figura = nil; v.encaixe = nil; v.figuraOrig = nil; v.ajuste = nil }.buttonStyle(.bordered) }
                    }
                    if let f = v.figura, !f.isEmpty {
                        Button { abrirAjuste() } label: { Label("Ajustar a figura no ícone", systemImage: "crop") }
                    }
                } footer: { Text("Uma foto do aparelho ou o logo da marca. Ela preenche o ícone; ajuste para posicionar e aproximar.") }
                Section("Cor") { cores }
            }
            .scrollContentBackground(.hidden).background(Cor.fundo)
            .navigationTitle("Ícone").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { fechar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Usar") { pronto(v.json.isEmpty ? nil : v); fechar() }.disabled(enviando) }
            }
            .onChange(of: foto) { _, f in if let f { carregar(f) } }
            #if !targetEnvironment(macCatalyst)
            .sheet(item: $ajustando) { a in AjusteFiguraView(orig: a.orig, inicial: a.ajuste, cor: corDoIcone) { r in usarAjuste(a.orig, r) } }
            #endif
            .onAppear { v = inicial ?? Aparelho.Visual() }
        }
        #if targetEnvironment(macCatalyst)
        // Mac: o Catalyst fecha sozinho uma terceira folha (aparelhos → ícone → ajuste): o ajuste cobre o editor
        .overlay {
            if let a = ajustando {
                AjusteFiguraView(orig: a.orig, inicial: a.ajuste, cor: corDoIcone, aoFechar: { ajustando = nil }) { r in usarAjuste(a.orig, r) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Cor.fundo.ignoresSafeArea())
                    .transition(.opacity)
            }
        }
        .folhaGrandeNoMac()
        #endif
    }
    private var cores: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 32), spacing: 8)], spacing: 8) {
                ForEach(SuperTabela.cores, id: \.0) { c in
                    let sel = (v.cor ?? "") == c.0
                    Button { v.cor = c.0 } label: {
                        Circle().fill(c.0 == "destaque" ? Cor.acento : SuperTabela.cor(c.0) ?? Cor.cartao2).frame(width: 30, height: 30)
                            .overlay { if c.0.isEmpty { Text("A").font(.caption.bold()).foregroundStyle(.white) } }
                            .overlay(Circle().stroke(sel ? Color.white : Cor.linha, lineWidth: sel ? 2.5 : 1)).padding(2)
                    }.buttonStyle(.plain).accessibilityLabel(c.1).accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            ColorPicker("Outra cor", selection: Binding(get: { SuperTabela.cor(v.cor ?? "") ?? Color(red: 0.24, green: 0.39, blue: 0.87) }, set: { if let h = SuperTabela.hex($0) { v.cor = h } }), supportsOpacity: false)
        }
    }
    private var corDoIcone: Color {
        let c = v.cor ?? ""
        return c == "destaque" ? Cor.acento : SuperTabela.cor(c) ?? Color(red: 0.23, green: 0.25, blue: 0.29)
    }
    private func carregar(_ f: PhotosPickerItem) {
        enviando = true
        Task {
            defer { enviando = false; foto = nil }
            do {
                guard let d = try await f.loadTransferable(type: Data.self), let png = FiguraView.preparar(d) else { m.aviso = "Não deu para abrir essa imagem."; return }
                let id = try await Api.shared.enviarFigura(png, tipo: "image/png")
                if v.figura?.isEmpty != false { v.figura = id; v.figuraOrig = nil; v.ajuste = nil }
                ajustando = AjusteAberto(orig: id, ajuste: nil)
            } catch { m.aviso = error.localizedDescription }
        }
    }
    private func abrirAjuste() {
        guard let f = v.figura else { return }
        if let o = v.figuraOrig, !o.isEmpty { ajustando = AjusteAberto(orig: o, ajuste: v.ajuste) }
        else { ajustando = AjusteAberto(orig: f, ajuste: v.encaixe == "inteira" ? AjusteFigura(z: 0, x: 0, y: 0) : nil) }
    }
    private func usarAjuste(_ orig: String, _ r: (Data, AjusteFigura)) {
        enviando = true
        Task {
            defer { enviando = false }
            do { v.figura = try await Api.shared.enviarFigura(r.0, tipo: "image/png"); v.figuraOrig = orig; v.ajuste = r.1; v.encaixe = nil }
            catch { m.aviso = error.localizedDescription }
        }
    }
}
