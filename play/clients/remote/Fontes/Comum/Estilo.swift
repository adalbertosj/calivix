// Cores e botões usados no iPhone e no relógio.
import SwiftUI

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

// ---------- botão que repete enquanto o dedo fica nele ----------
struct BotaoTecla<Rotulo: View>: View {
    let repete: Bool
    let acao: () -> Void
    @ViewBuilder let rotulo: () -> Rotulo
    @State private var apertado = false
    @State private var timer: Timer?
    var body: some View {
        rotulo()
            .scaleEffect(apertado ? 0.92 : 1).animation(.easeOut(duration: 0.08), value: apertado)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !apertado else { return }
                    apertado = true; acao()
                    if repete {
                        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
                            timer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { _ in acao() }
                        }
                    }
                }
                .onEnded { _ in apertado = false; timer?.invalidate(); timer = nil })
            .onDisappear { timer?.invalidate() }
    }
}

struct Redondo: View {
    let icone: String; var cor: Color = Cor.cartao2; var tam: CGFloat = 56
    var body: some View {
        Image(systemName: icone).font(.system(size: tam * 0.36, weight: .semibold))
            .frame(width: tam, height: tam).background(cor, in: Circle())
            .overlay(Circle().stroke(Cor.linha, lineWidth: 1))
    }
}

