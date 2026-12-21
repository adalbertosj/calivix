// Tela do player: o vídeo, a legenda e os controles (somem sozinhos depois de 3 s tocando; um toque mostra de novo).
import SwiftUI
import AVKit

struct TelaPlayer: View {
    @EnvironmentObject var estado: Estado
    @ObservedObject var rep: Reprodutor
    @AppStorage("tamLegenda") private var tamLegenda = "m"
    @State private var visiveis = true
    @State private var esconder: Task<Void, Never>?
    @State private var arrastando: Double?
    @Environment(\.horizontalSizeClass) private var largura

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CamadaVideo(rep: rep).ignoresSafeArea()
            Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                .onTapGesture { visiveis ? ocultar() : acordar() }
                .aoMexerOMouse { acordar() }
                .gesture(MagnifyGesture().onEnded { g in withAnimation { rep.preencher = g.magnification > 1 } })
            legenda
            if let m = rep.mensagem {
                VStack(spacing: 12) { ProgressView().controlSize(.large).tint(.white); Text(m).font(.subheadline) }
                    .padding(18).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            } else if rep.esperando && !visiveis {
                ProgressView().controlSize(.large).tint(.white)
            }
            if visiveis { controles.transition(.opacity) }
            if let a = rep.aviso {
                VStack { Text(a).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Cor.cartao2, in: Capsule()).padding(.top, 70); Spacer() }
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: visiveis)
        .animation(.easeOut(duration: 0.2), value: rep.aviso)
        .statusBarHidden(!visiveis)
        .persistentSystemOverlays(.hidden)
        .onAppear { acordar() }
        .onChange(of: rep.tocando) { _, t in if t { acordar() } else { esconder?.cancel(); visiveis = true } }
    }

    // ---------- legenda ----------
    private var tamanho: CGFloat {
        let base: CGFloat = ["p": 15, "m": 19, "g": 25][tamLegenda] ?? 19
        return largura == .regular ? base * 1.35 : base
    }
    @ViewBuilder private var legenda: some View {
        if !rep.textoLegenda.isEmpty {
            VStack {
                Spacer()
                Text(rep.textoLegenda).font(.system(size: tamanho, weight: .semibold)).multilineTextAlignment(.center)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, 24).padding(.bottom, visiveis ? 96 : 24)
            }
            .allowsHitTesting(false)
        }
    }

    // ---------- controles ----------
    // Organização (igual no No Ar): em cima, voltar e o título à esquerda, miniatura e AirPlay à direita; no meio, os
    // três botões de tocar, centralizados; embaixo, a linha do tempo e, abaixo dela, legenda e qualidade à esquerda e
    // o encaixe da imagem à direita. Todos os botões redondos têm o mesmo tamanho e as pílulas a mesma altura.
    private var controles: some View {
        ZStack {
            VStack(spacing: 0) {
                barraTopo
                Spacer(minLength: 0)
                barraBaixo
            }
            HStack(spacing: 0) {
                Spacer()
                Button { rep.andar(-10); acordar() } label: { Image(systemName: "gobackward.10").font(.system(size: 28, weight: .medium)).frame(width: 64, height: 64) }
                Spacer().frame(maxWidth: 48)
                Button { rep.alternar(); acordar() } label: {
                    Image(systemName: rep.tocando ? "pause.fill" : "play.fill").font(.system(size: 32))
                        .frame(width: 76, height: 76).background(.black.opacity(0.45), in: Circle())
                }
                Spacer().frame(maxWidth: 48)
                Button { rep.andar(10); acordar() } label: { Image(systemName: "goforward.10").font(.system(size: 28, weight: .medium)).frame(width: 64, height: 64) }
                Spacer()
            }
            .opacity(rep.mensagem == nil ? 1 : 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background { Degrades() }
    }

    private var barraTopo: some View {
        HStack(spacing: 12) {
            Button { estado.fecharPlayer() } label: { BotaoImagem(icone: "chevron.left") }
            Text(rep.video.titulo).font(.headline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                if rep.pip != nil { Button { rep.alternarPip() } label: { BotaoImagem(icone: "pip.enter") } }
                RotaAirPlay().frame(width: 30, height: 30).frame(width: TAM_BOTAO, height: TAM_BOTAO).background(.black.opacity(0.45), in: Circle())
            }
        }
    }

    private var barraBaixo: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(Texto.tempo(arrastando ?? rep.tempo)).font(.caption.monospacedDigit()).frame(minWidth: 44, alignment: .leading)
                Slider(value: Binding(get: { arrastando ?? rep.tempo }, set: { arrastando = $0 }), in: 0...max(1, rep.duracao)) { editando in
                    if editando { esconder?.cancel() } else if let a = arrastando { rep.pular(para: a); arrastando = nil; acordar() }
                }
                Text(Texto.tempo(rep.duracao)).font(.caption.monospacedDigit()).frame(minWidth: 44, alignment: .trailing)
            }
            HStack(spacing: 10) {
                if !rep.video.legendas.isEmpty {
                    Menu {
                        Picker("Legenda", selection: Binding(get: { rep.legenda }, set: { rep.escolherLegenda($0); acordar() })) {
                            Text("Sem legenda").tag(-1)
                            ForEach(rep.video.legendas.indices, id: \.self) { i in Text(rep.nomeLegenda(i)).tag(i) }
                        }
                    } label: { Pilula(icone: rep.legenda >= 0 ? "captions.bubble.fill" : "captions.bubble", texto: rep.legenda >= 0 ? "Legenda" : "Sem legenda") }
                }
                Menu {
                    Picker("Qualidade", selection: Binding(get: { rep.modo == "auto" ? "auto" : rep.fonte }, set: { rep.escolherQualidade($0); acordar() })) {
                        ForEach(["auto"] + rep.escada, id: \.self) { q in Text(QUAL_NOMES[q] ?? q).tag(q) }
                    }
                } label: { Pilula(icone: "slider.horizontal.3", texto: rep.nomeQualidade) }
                Spacer(minLength: 0)
                Button { withAnimation { rep.preencher.toggle() }; acordar() } label: {
                    BotaoImagem(icone: rep.preencher ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
            }
        }
    }

    private func acordar() {
        visiveis = true
        esconder?.cancel()
        esconder = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled && rep.tocando && arrastando == nil { visiveis = false }
        }
    }
    private func ocultar() { esconder?.cancel(); if rep.tocando { visiveis = false } }
}

/// Tamanho único dos botões sobre a imagem (players da biblioteca e do No Ar)
let TAM_BOTAO: CGFloat = 42

/// Botão redondo só com ícone
struct BotaoImagem: View {
    let icone: String
    var body: some View {
        Image(systemName: icone).font(.system(size: 17, weight: .semibold))
            .frame(width: TAM_BOTAO, height: TAM_BOTAO).background(.black.opacity(0.45), in: Circle())
    }
}

/// Botão em pílula (ícone e texto), da mesma altura dos redondos
struct Pilula: View {
    let icone: String?
    let texto: String?
    var body: some View {
        HStack(spacing: 6) {
            if let icone { Image(systemName: icone).font(.system(size: 15, weight: .semibold)) }
            if let texto { Text(texto).font(.subheadline.weight(.semibold)).lineLimit(1) }
        }
        .padding(.horizontal, texto == nil ? 0 : 14).frame(minWidth: TAM_BOTAO, minHeight: TAM_BOTAO)
        .background(.black.opacity(0.45), in: Capsule())
    }
}

/// Escurecido em cima e embaixo, para os botões aparecerem sobre qualquer imagem
struct Degrades: View {
    var body: some View {
        VStack {
            LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130)
            Spacer()
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).frame(height: 170)
        }
        .ignoresSafeArea().allowsHitTesting(false)
    }
}

/// A camada do vídeo, guardada no Reprodutor (continua viva na miniatura).
struct CamadaVideo: UIViewRepresentable {
    @ObservedObject var rep: Reprodutor
    func makeUIView(context: Context) -> TelaVideo { rep.tela }
    func updateUIView(_ v: TelaVideo, context: Context) {
        v.camada.videoGravity = rep.preencher ? .resizeAspectFill : .resizeAspect
    }
    static func dismantleUIView(_ v: TelaVideo, coordinator: ()) { v.removeFromSuperview() }
}

struct RotaAirPlay: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Cor.acento)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
