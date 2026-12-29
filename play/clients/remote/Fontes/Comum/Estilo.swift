// Cores e botões usados no iPhone e no relógio.
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum Cor {
    static let fundo = Color(red: 0.043, green: 0.063, blue: 0.133)      // #0b1022
    static let cartao = Color(red: 0.078, green: 0.102, blue: 0.200)     // #141a33
    static let cartao2 = Color(red: 0.106, green: 0.133, blue: 0.259)    // #1b2242
    static let linha = Color(red: 0.149, green: 0.188, blue: 0.310)      // #26304f
    static let fraco = Color(red: 0.580, green: 0.639, blue: 0.722)      // #94a3b8
    static let acento = Color(red: 0.961, green: 0.620, blue: 0.043)     // #f59e0b
    static let vermelho = Color(red: 0.898, green: 0.282, blue: 0.302)   // #e5484d
    static let grad = LinearGradient(colors: [Color(red: 0.957, green: 0.247, blue: 0.369), acento, Color(red: 0.133, green: 0.827, blue: 0.933)], startPoint: .bottomLeading, endPoint: .topTrailing)
}

// ---------- visual em vidro (o mesmo dos controles da web, vidro.css, e do Feixe) ----------
/// Os três visuais. A escolha fica em cada aparelho; o relógio segue a do iPhone.
enum Visual: String, CaseIterable, Identifiable {
    case cristal, aura, contorno
    static let chave = "visualControle"
    var id: String { rawValue }
    var nome: String { self == .cristal ? "Cristal" : self == .aura ? "Aura" : "Contorno" }
    static var atual: Visual { Visual(rawValue: UserDefaults.standard.string(forKey: chave) ?? "") ?? .cristal }
    /// Distância entre as teclas e canto delas: no Aura as peças ficam juntas
    var vao: CGFloat { self == .aura ? 3 : 8 }
    var canto: CGFloat { self == .aura ? 10 : 16 }

    private static let vivo = Color(red: 0.957, green: 0.247, blue: 0.369), frio = Color(red: 0.133, green: 0.827, blue: 0.933), midia = Color(red: 0.655, green: 0.545, blue: 0.980)
    private static let quente: Set<String> = ["VOL_UP", "VOL_DOWN", "MUTE"], canais: Set<String> = ["CH_UP", "CH_DOWN", "LAST"]
    private static let conteudo: Set<String> = ["PLAY", "PAUSE", "STOP", "PLAY_PAUSE", "REWIND", "FORWARD", "GUIDE", "INFO", "LIST"]
    /// A cor da luz da tecla: no Aura, uma por função; nos outros, a do Calivix
    func luz(_ t: String?) -> Color {
        if t == "POWER" { return Self.vivo }
        guard self == .aura else { return Cor.acento }
        guard let t else { return Color(red: 0.89, green: 0.93, blue: 1) }
        return Self.quente.contains(t) ? Cor.acento : Self.canais.contains(t) ? Self.frio : Self.conteudo.contains(t) ? Self.midia : Color(red: 0.89, green: 0.93, blue: 1)
    }
}

/// O que o botão conta ao desenho dele: se está aceso e onde o dedo encostou
struct LuzTecla: Equatable { var acesa = false; var ponto: CGPoint? }
private struct ChaveLuz: EnvironmentKey { static let defaultValue = LuzTecla() }
extension EnvironmentValues { var luzTecla: LuzTecla { get { self[ChaveLuz.self] } set { self[ChaveLuz.self] = newValue } } }

/// O fundo das telas de controle: luzes suaves para o vidro ter o que mostrar
struct CenaVidro: View {
    /// Nas telas do Calivix, as cores do logotipo (rosa, âmbar e ciano) entram no alto do fundo
    var marca = false
    @AppStorage(Visual.chave) private var visual: Visual = .cristal
    var body: some View {
        GeometryReader { g in
            let t = max(g.size.width, g.size.height), azul = Color(red: 0.141, green: 0.188, blue: 0.478), mar = Color(red: 0.059, green: 0.353, blue: 0.439)
            switch visual {
            case .cristal:
                ZStack { Color(red: 0.039, green: 0.055, blue: 0.122)
                    RadialGradient(colors: [azul, .clear], center: UnitPoint(x: 0.05, y: 0.06), startRadius: 0, endRadius: t * 0.5)
                    RadialGradient(colors: [mar, .clear], center: UnitPoint(x: 1, y: 0.84), startRadius: 0, endRadius: t * 0.5) }
            case .aura:
                ZStack { LinearGradient(colors: [Cor.cartao2, Color(red: 0.039, green: 0.055, blue: 0.122)], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [mar.opacity(0.8), .clear], center: UnitPoint(x: 0.5, y: 1.04), startRadius: 0, endRadius: t * 0.55) }
            case .contorno:
                ZStack { Color(red: 0.020, green: 0.027, blue: 0.059)
                    RadialGradient(colors: [azul.opacity(0.75), .clear], center: UnitPoint(x: 0.5, y: -0.04), startRadius: 0, endRadius: t * 0.32) }
            }
            if marca {
                let f = visual == .contorno ? 0.6 : 1.0
                RadialGradient(colors: [Color(red: 0.957, green: 0.247, blue: 0.369).opacity(0.2 * f), .clear], center: .topLeading, startRadius: 0, endRadius: t * 0.42)
                RadialGradient(colors: [Cor.acento.opacity(0.12 * f), .clear], center: UnitPoint(x: 0.52, y: -0.05), startRadius: 0, endRadius: t * 0.3)
                RadialGradient(colors: [Color(red: 0.133, green: 0.827, blue: 0.933).opacity(0.15 * f), .clear], center: UnitPoint(x: 1, y: 0.05), startRadius: 0, endRadius: t * 0.42)
            }
        }.accessibilityHidden(true)
    }
}
/// Cartão ou faixa de vidro, parado (não acende)
struct Placa<F: InsettableShape>: ViewModifier {
    let forma: F
    @AppStorage(Visual.chave) private var visual: Visual = .cristal
    func body(content: Content) -> some View {
        content
            .background { forma.fill(Color.white.opacity(visual == .contorno ? 0.025 : 0.065)) }
            .overlay { forma.strokeBorder(visual == .contorno ? AnyShapeStyle(.white.opacity(0.2)) : AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom)), lineWidth: 1).allowsHitTesting(false) }
    }
}
/// Aviso que flutua sobre a tela ou o vídeo
struct PlacaFlutuante: ViewModifier {
    func body(content: Content) -> some View {
        content.background { Capsule().fill(.ultraThinMaterial).environment(\.colorScheme, .dark) }.overlay { Capsule().strokeBorder(.white.opacity(0.22)).allowsHitTesting(false) }
    }
}

/// A face de um botão de vidro. `tecla` dá a cor da luz; `tinta` colore o vidro (Ligar, teclas coloridas, destaque).
struct VidroTecla<F: InsettableShape>: ViewModifier {
    let forma: F
    var tecla: String?
    var tinta: Color?
    var borda: Color?          // contorno próprio (tecla sendo ensinada)
    var tracejada = false      // tecla ainda não ensinada
    var sobreImagem = false    // por cima do vídeo: desfoca a imagem atrás
    var semFundo = false       // só a luz (setas do direcional)
    @AppStorage(Visual.chave) private var visual: Visual = .cristal
    @Environment(\.luzTecla) private var luz
    @Environment(\.accessibilityReduceMotion) private var semMovimento

    func body(content: Content) -> some View {
        let cor = tinta ?? visual.luz(tecla), acesa = luz.acesa
        content
            .foregroundStyle(acesa && visual == .aura && tinta == nil ? Color(red: 0.043, green: 0.063, blue: 0.133) : visual == .aura && tinta == nil && tecla != nil ? cor.clara : .white)
            .background { luzDentro(cor).opacity(acesa ? 1 : 0) }
            .background { if !semFundo { vidro } }
            .background { forma.fill(cor).padding(-2).blur(radius: visual == .aura ? 18 : 12).opacity(acesa ? (visual == .contorno ? 0.35 : 0.6) : 0) }
            .overlay { if !semFundo { aresta }; if visual == .contorno, acesa, !semMovimento { fio(cor) } }
            .animation(acesa ? .easeOut(duration: 0.04) : .easeOut(duration: 0.7), value: acesa)
            .scaleEffect(!acesa || semMovimento || semFundo ? 1 : visual == .cristal ? 1.06 : visual == .aura ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: acesa)
    }
    @ViewBuilder private var vidro: some View {
        ZStack {
            if sobreImagem { forma.fill(.ultraThinMaterial).environment(\.colorScheme, .dark).opacity(visual == .contorno ? 0.35 : 0.75) }
            if let tinta { forma.fill(tinta.opacity(visual == .contorno ? 0.1 : 0.55)) }
            switch visual {
            case .cristal: forma.fill(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .white.opacity(0.07), location: 0.45), .init(color: .white.opacity(0.12), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
            case .aura: forma.fill(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.055)], startPoint: .top, endPoint: .bottom))
            case .contorno: forma.fill(Color.white.opacity(0.03))
            }
        }
    }
    @ViewBuilder private var aresta: some View {
        if tracejada || borda != nil {
            forma.strokeBorder(borda ?? .white.opacity(0.4), style: StrokeStyle(lineWidth: borda != nil ? 2 : 1, dash: tracejada ? [5, 4] : []))
        } else {
            switch visual {
            case .cristal: forma.strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.1), .white.opacity(0.26)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            case .aura: forma.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            case .contorno: forma.strokeBorder(tinta?.opacity(0.9) ?? .white.opacity(0.18), lineWidth: tinta == nil ? 1 : 1.5)
            }
        }
    }
    private func luzDentro(_ cor: Color) -> some View {
        GeometryReader { g in
            let maior = max(g.size.width, g.size.height, 1)
            let p = luz.ponto.map { UnitPoint(x: min(1, max(0, $0.x / max(1, g.size.width))), y: min(1, max(0, $0.y / max(1, g.size.height)))) } ?? .center
            switch visual {
            case .cristal: forma.fill(RadialGradient(stops: [.init(color: .white.opacity(0.9), location: 0), .init(color: cor.opacity(0.95), location: 0.34), .init(color: cor.opacity(0.5), location: 0.7), .init(color: cor.opacity(0.15), location: 1)], center: p, startRadius: 0, endRadius: maior * 0.9))
            case .aura: forma.fill(RadialGradient(colors: [cor, cor.opacity(0.8), cor.opacity(0.4)], center: .bottom, startRadius: 0, endRadius: maior))
            case .contorno: forma.fill(cor.opacity(0.14))
            }
        }
    }
    /// Contorno: um fio de luz corre pela borda enquanto a tecla está apertada
    private func fio(_ cor: Color) -> some View {
        TimelineView(.animation) { t in
            let volta = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.7) / 0.7 * 360
            forma.strokeBorder(AngularGradient(colors: [cor, Color(red: 0.133, green: 0.827, blue: 0.933), Color(red: 0.957, green: 0.247, blue: 0.369), .clear, cor], center: .center, angle: .degrees(volta)), lineWidth: 2.5)
        }
    }
}
extension Color {
    /// A mesma cor bem clara, para o símbolo da tecla no Aura
    var clara: Color {
        #if canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(red: r + (1 - r) * 0.55, green: g + (1 - g) * 0.55, blue: b + (1 - b) * 0.55)
        #else
        return self
        #endif
    }
}
extension View {
    func placa<F: InsettableShape>(_ forma: F) -> some View { modifier(Placa(forma: forma)) }
    func placaFlutuante() -> some View { modifier(PlacaFlutuante()) }
    func vidro<F: InsettableShape>(_ forma: F, tecla: String? = nil, tinta: Color? = nil, borda: Color? = nil, tracejada: Bool = false, sobreImagem: Bool = false, semFundo: Bool = false) -> some View {
        modifier(VidroTecla(forma: forma, tecla: tecla, tinta: tinta, borda: borda, tracejada: tracejada, sobreImagem: sobreImagem, semFundo: semFundo))
    }
}
/// Botão comum (ação ao soltar) com a luz do vidro
struct EstiloVidro: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(Rectangle()).environment(\.luzTecla, LuzTecla(acesa: c.isPressed))
    }
}
/// A escolha do visual (menus e ajustes)
struct EscolhaVisual: View {
    @AppStorage(Visual.chave) private var visual: Visual = .cristal
    var body: some View {
        Picker("Visual dos botões", selection: $visual) { ForEach(Visual.allCases) { Text($0.nome).tag($0) } }
    }
}

// ---------- botão que repete enquanto o dedo fica nele ----------
struct BotaoTecla<Rotulo: View>: View {
    let repete: Bool
    let acao: () -> Void
    @ViewBuilder let rotulo: () -> Rotulo
    @State private var apertado = false
    @State private var timer: Timer?
    @State private var luz = LuzTecla()
    @State private var desde = Date.distantPast
    var body: some View {
        rotulo()
            .environment(\.luzTecla, luz)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard !apertado else { return }
                    apertado = true; desde = Date(); luz = LuzTecla(acesa: true, ponto: v.startLocation); acao()
                    if repete {
                        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { _ in acao() }
                        }
                    }
                }
                .onEnded { _ in apertado = false; timer?.invalidate(); timer = nil; apagar() })
            .onDisappear { timer?.invalidate() }
    }
    /// Um toque rápido também acende: a luz fica pelo menos 0,2 s
    private func apagar() {
        let toque = desde
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 0.2 - Date().timeIntervalSince(toque))) { if desde == toque, !apertado { luz.acesa = false } }
    }
}

struct Redondo: View {
    let icone: String; var tecla: String? = nil; var tinta: Color? = nil; var tam: CGFloat = 56
    var body: some View {
        Image(systemName: icone).font(.system(size: tam * 0.36, weight: .semibold))
            .frame(width: tam, height: tam).vidro(Circle(), tecla: tecla, tinta: tinta)
    }
}
