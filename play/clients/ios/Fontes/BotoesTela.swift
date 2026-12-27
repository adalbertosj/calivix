// Botões na tela do No Ar (como play/server/public/app/botoestela.js): ao tocar na imagem, junto com a barra de cima,
// aparecem botões semitransparentes com as teclas principais do aparelho ligado nesta placa.
//   Android (TV, TV box): setas, OK, Voltar, Início e Menu.
//   Infravermelho (receptor): setas, OK, Canal + e −, Guia, Sair e "123" (mostra e esconde os números).
// O aparelho é o mesmo da web: o controle padrão da placa, o detectado nela, o último usado ou o primeiro pareado.
import SwiftUI

struct AparelhoControle: Decodable, Equatable {
    let id: String
    let nome: String
    let metodo: String
    let pareadoEm: String?
    let oculto: Bool?
    var pronto: Bool { metodo == "adb" || pareadoEm != nil }
    var infravermelho: Bool { metodo == "ir" }
}
struct SituacaoControle: Decodable {
    struct NoAr: Decodable { let placa: String; let nome: String?; let aparelho: String?; let padrao: String? }
    struct Padrao: Decodable { let aparelho: String? }
    let ligado: Bool?
    let aparelhos: [AparelhoControle]?
    let noAr: [NoAr]?
    let padroes: [String: Padrao]?
}

@MainActor
final class BotoesNaTela: ObservableObject {
    let placa: String
    @Published var aparelho: AparelhoControle?
    @Published var numeros = false
    @Published var aviso: String?
    private var buscadoEm = Date.distantPast
    private var fila: Task<Void, Never>?
    private let toque = UIImpactFeedbackGenerator(style: .light)

    init(placa: String) { self.placa = placa; Task { await buscar() } }

    /// Procura de novo o aparelho (no máximo a cada 30 s, como a web)
    func buscar(forcar: Bool = false) async {
        guard forcar || Date().timeIntervalSince(buscadoEm) > 30 else { return }
        guard let s: SituacaoControle = try? await Api.shared.chamar("GET", "/api/controle", espera: 10), s.ligado != false else { return }
        buscadoEm = Date()
        let l = (s.aparelhos ?? []).filter { $0.oculto != true }
        let ok: (String?) -> String? = { id in l.contains { $0.id == id } ? id : nil }
        // placa do servidor sem aparelho conhecido: ele descobre pela imagem (as teclas não podem ir para outro aparelho)
        if let p = s.noAr?.first(where: { $0.placa == placa }), p.aparelho == nil, p.padrao == nil {
            if aparelho != nil { aparelho = nil }
            struct Achado: Decodable { let aparelho: String? }
            let r: Achado? = try? await Api.shared.chamar("POST", "/api/controle/detectar/\(placa)", [:], espera: 40)
            if let id = r?.aparelho { aparelho = l.first { $0.id == id && $0.pronto } }
            else { // a imagem não resolveu: o aparelho com o mesmo nome da placa
                let iguais = l.filter { $0.pronto && $0.nome.caseInsensitiveCompare(p.nome ?? "") == .orderedSame }
                if iguais.count == 1 { aparelho = iguais[0] }
            }
            return
        }
        let ultimo = UserDefaults.standard.string(forKey: "aparelho") // o último escolhido no controle remoto
        let id = ok(s.padroes?[placa]?.aparelho) ?? ok(s.noAr?.first { $0.placa == placa }?.aparelho) ?? ok(ultimo)
            ?? (l.first { $0.pronto } ?? l.first)?.id
        let a = l.first { $0.id == id && $0.pronto }
        if a != aparelho { aparelho = a; numeros = false }
    }

    /// As teclas vão em fila, na ordem em que foram apertadas
    func tecla(_ t: String) {
        guard let a = aparelho else { return }
        toque.impactOccurred()
        let antes = fila
        fila = Task {
            await antes?.value
            do { let _: Api.Ok = try await Api.shared.chamar("POST", "/api/controle/\(a.id)/tecla", ["tecla": t], espera: 10); aviso = nil }
            catch { aviso = error.localizedDescription }
        }
    }
}

struct CamadaBotoes: View {
    @ObservedObject var b: BotoesNaTela
    /// avisado a cada toque (mantém os botões na tela)
    let aoMexer: () -> Void
    @Environment(\.horizontalSizeClass) private var largura
    @Environment(\.verticalSizeClass) private var altura
    private var tam: CGFloat { largura == .regular && altura == .regular ? 58 : 46 }

    var body: some View {
        if let a = b.aparelho {
            VStack(spacing: 10) {
                Text(a.nome).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 10).padding(.vertical, 3).background(.black.opacity(0.4), in: Capsule())
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 0) {
                    VStack(spacing: a.infravermelho ? 10 : 14) {
                        if a.infravermelho {
                            tecla("CH_UP", texto: "CH+"); tecla("CH_DOWN", texto: "CH−")
                        } else {
                            tecla("BACK", icone: "arrow.uturn.backward"); tecla("HOME", icone: "house"); tecla("MENU", icone: "line.3.horizontal")
                        }
                    }
                    Spacer(minLength: 8)
                    if a.infravermelho && b.numeros {
                        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                            ForEach(0..<3) { l in GridRow { ForEach(1...3, id: \.self) { c in tecla("NUM_\(l * 3 + c)", texto: "\(l * 3 + c)", menor: true) } } }
                            GridRow { Color.clear.frame(width: 1, height: 1); tecla("NUM_0", texto: "0", menor: true); Color.clear.frame(width: 1, height: 1) }
                        }
                        Spacer(minLength: 8)
                    }
                    cruz
                }
                Spacer(minLength: 0)
                if a.infravermelho {
                    HStack(spacing: 12) {
                        largo("GUIDE", "Guia"); largo("EXIT", "Sair")
                        Button { b.numeros.toggle(); aoMexer() } label: { rotuloLargo("123", aceso: b.numeros) }
                    }
                }
            }
            .padding(.horizontal, 6)
            .transition(.opacity)
        } else {
            Spacer(minLength: 0) // sem controle pronto para esta placa: só as barras
        }
    }

    private var cruz: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow { Color.clear.frame(width: tam, height: tam); tecla("UP", icone: "chevron.up"); Color.clear.frame(width: tam, height: tam) }
            GridRow { tecla("LEFT", icone: "chevron.left"); tecla("OK", texto: "OK", destaque: true); tecla("RIGHT", icone: "chevron.right") }
            GridRow { Color.clear.frame(width: tam, height: tam); tecla("DOWN", icone: "chevron.down"); Color.clear.frame(width: tam, height: tam) }
        }
    }

    private func tecla(_ t: String, icone: String? = nil, texto: String? = nil, destaque: Bool = false, menor: Bool = false) -> some View {
        let lado = menor ? tam - 6 : tam
        return BotaoRepete(tecla: t, repete: ["UP", "DOWN", "LEFT", "RIGHT", "CH_UP", "CH_DOWN"].contains(t), enviar: { b.tecla($0); aoMexer() }) { apertado in
            Group {
                if let icone { Image(systemName: icone).font(.system(size: tam * 0.4, weight: .bold)) }
                else { Text(texto ?? t).font(.system(size: tam * 0.3, weight: .semibold)) }
            }
            .frame(width: lado, height: lado)
            .background(apertado ? Color.white.opacity(0.25) : (destaque ? Cor.acento.opacity(0.33) : Color.black.opacity(0.3)), in: Circle())
            .overlay(Circle().stroke(destaque ? Cor.acento.opacity(0.75) : Color.white.opacity(0.33), lineWidth: 1.5))
            .scaleEffect(apertado ? 0.9 : 1)
        }
    }
    private func largo(_ t: String, _ texto: String) -> some View {
        BotaoRepete(tecla: t, repete: false, enviar: { b.tecla($0); aoMexer() }) { apertado in rotuloLargo(texto, aceso: apertado) }
    }
    private func rotuloLargo(_ texto: String, aceso: Bool) -> some View {
        Text(texto).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minWidth: 72, minHeight: tam < 50 ? 36 : 44)
            .background(aceso ? Cor.acento.opacity(0.33) : Color.black.opacity(0.3), in: Capsule())
            .overlay(Capsule().stroke(aceso ? Cor.acento : Color.white.opacity(0.33), lineWidth: 1.5))
    }
}

/// Um botão que manda a tecla ao encostar (sem esperar soltar) e, nas setas, repete enquanto segurado
struct BotaoRepete<Rotulo: View>: View {
    let tecla: String
    let repete: Bool
    let enviar: (String) -> Void
    @ViewBuilder let rotulo: (Bool) -> Rotulo
    @State private var apertado = false
    @State private var repeticao: Task<Void, Never>?

    var body: some View {
        rotulo(apertado)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !apertado else { return }
                    apertado = true
                    enviar(tecla)
                    guard repete else { return }
                    repeticao = Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        while !Task.isCancelled { enviar(tecla); try? await Task.sleep(for: .milliseconds(150)) }
                    }
                }
                .onEnded { _ in apertado = false; repeticao?.cancel(); repeticao = nil })
            .foregroundStyle(.white)
    }
}
