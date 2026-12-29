// Peças de interface da gestão das TVs (cartões, selos, botões), no estilo da página /tvs/ da web.
import SwiftUI

struct Caixa<C: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder let conteudo: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) { conteudo }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .placa(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

enum TipoSelo { case neutro, ok, av, ruim, info }
struct Selo: View {
    let texto: String
    var tipo: TipoSelo = .neutro
    var body: some View {
        let cor: Color = switch tipo {
        case .ok: .green
        case .av: Cor.acento
        case .ruim: Cor.vermelho
        case .info: .cyan
        case .neutro: Cor.fraco
        }
        Text(texto).font(.caption.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(cor).background(cor.opacity(0.15), in: Capsule())
    }
}

/// Botão em cápsula: .pri (laranja), .grad (degradê), .perigo (vermelho) ou comum
struct EstiloBotaoTV: ButtonStyle {
    enum Tipo { case comum, pri, grad, perigo }
    var tipo: Tipo = .comum
    var pequeno = false
    @Environment(\.isEnabled) private var ligado
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(pequeno ? .subheadline.weight(.medium) : .body.weight(.semibold))
            .padding(.horizontal, pequeno ? 12 : 16).padding(.vertical, pequeno ? 7 : 10)
            .foregroundStyle(tipo == .pri || tipo == .grad ? Color(red: 0.1, green: 0.07, blue: 0.02) : .white)
            .background {
                switch tipo {
                case .pri: Capsule().fill(Cor.acento.opacity(0.9))
                case .grad: Capsule().fill(Cor.grad)
                case .perigo, .comum: Color.clear
                }
            }
            .vidro(Capsule(), tinta: tipo == .perigo ? Cor.vermelho.opacity(0.6) : nil)
            .contentShape(Capsule())
            .environment(\.luzTecla, LuzTecla(acesa: c.isPressed))
            .opacity(ligado ? 1 : 0.45)
    }
}
extension ButtonStyle where Self == EstiloBotaoTV {
    static func tv(_ t: EstiloBotaoTV.Tipo = .comum, pequeno: Bool = false) -> EstiloBotaoTV { EstiloBotaoTV(tipo: t, pequeno: pequeno) }
}

/// Botões comuns das telas: o mesmo vidro dos botões das TVs, no iPhone, no iPad e no Mac.
extension View {
    func botaoSistema(principal: Bool) -> some View {
        buttonStyle(.tv(principal ? .pri : .comum, pequeno: true))
    }
}

/// Escolha que liga e desliga (apps de um preset, apps da loja)
struct Escolha: View {
    let texto: String
    let marcado: Bool
    let acao: () -> Void
    var body: some View {
        Button(action: acao) {
            Text((marcado ? "✓ " : "+ ") + texto).font(.subheadline)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(marcado ? Cor.acento : .white)
                .vidro(Capsule(), borda: marcado ? Cor.acento : nil)
        }.buttonStyle(EstiloVidro())
    }
}

/// Linhas que quebram (os chips de apps)
struct Fluxo: Layout {
    var espaco: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, alt: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x > 0 && x + t.width > w { x = 0; y += alt + espaco; alt = 0 }
            x += t.width + espaco; alt = max(alt, t.height); maxX = max(maxX, x)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + alt)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, alt: CGFloat = 0
        for s in subviews {
            let t = s.sizeThatFits(.unspecified)
            if x > b.minX && x + t.width > b.maxX { x = b.minX; y += alt + espaco; alt = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(t))
            x += t.width + espaco; alt = max(alt, t.height)
        }
    }
}

/// A captura de tela da TV (ou o desenho de uma TV, se ainda não há)
struct TelaCaptura: View {
    let url: URL?
    var body: some View {
        // o quadro 16:9 manda no tamanho; a captura só preenche (a da box do carro, bem mais larga, é cortada nas pontas)
        Color.black.opacity(0.35)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let url {
                    AsyncImage(url: url) { f in
                        if let i = f.image { i.resizable().scaledToFill() } else { ProgressView() }
                    }
                } else {
                    Image(systemName: "tv").font(.system(size: 34)).foregroundStyle(Cor.fraco)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct Titulo2: View {
    let texto: String
    var body: some View { Text(texto).font(.title3.weight(.semibold)).padding(.top, 10) }
}

/// Faixa com o aviso do momento (erros e confirmações), no pé da tela
struct AvisoTVs: ViewModifier {
    @ObservedObject var g: GestaoTVs
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let a = g.aviso {
                Text(a).font(.subheadline).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 20).padding(.bottom, 16)
                    .onTapGesture { g.aviso = nil }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: g.aviso)
    }
}
extension View { func avisosTVs(_ g: GestaoTVs) -> some View { modifier(AvisoTVs(g: g)) } }
