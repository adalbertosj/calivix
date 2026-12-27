// O controle remoto do Calivix Remote (play/clients/remote) dentro do app nativo: as telas e o modelo dele são
// compilados como o módulo ControleRemoto (sem cópia), e o app só enxerga o que está aqui.
import SwiftUI

/// O controle remoto inteiro (aparelhos, controle, super controle, parear, ensinar infravermelho), com a sessão do app.
/// seguirNoAr: no No Ar, o controle vai para o aparelho ligado na placa que está no ar (como na web).
public struct TelaControleRemoto: View {
    let servidor: String
    let token: String
    let seguirNoAr: Bool
    let painel: PainelControle?
    @StateObject private var m = Modelo()
    @Environment(\.scenePhase) private var fase

    public init(servidor: String, token: String, seguirNoAr: Bool = false, painel: PainelControle? = nil) {
        self.servidor = servidor; self.token = token; self.seguirNoAr = seguirNoAr; self.painel = painel
    }

    public var body: some View {
        ControleView()
            .environmentObject(m)
            .environment(\.painelControle, painel)
            .tint(Cor.acento)
            #if targetEnvironment(macCatalyst)
            // Mac: a janela pode ficar bem larga; o controle fica do tamanho de um controle, no meio
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
            .background(Cor.fundo.ignoresSafeArea())
            #endif
            .onAppear {
                if seguirNoAr { m.escolhido = nil; m.superEscolhido = nil }
                m.recebeu(servidor: servidor, token: token, casa: nil)
                m.iniciar()
            }
            .onDisappear { m.parar() }
            .onChange(of: fase) { _, f in if f == .active { m.iniciar() } else if f == .background { m.parar() } }
            // menu Controle do Mac (e atalhos ⌘↑, ⌘↓…): a tecla vai para o aparelho escolhido neste controle
            .onReceive(NotificationCenter.default.publisher(for: ComandoControle.aviso)) { n in
                if let t = n.object as? String { m.tecla(t) }
            }
    }
}

/// Teclas mandadas de fora da tela do controle (menu Controle do Mac). Só um controle fica aberto por vez.
public enum ComandoControle {
    static let aviso = Notification.Name("calivix.controle.tecla")
    public static func enviar(_ tecla: String) { NotificationCenter.default.post(name: aviso, object: tecla) }
}

extension View {
    /// iPad com teclado: enquanto o vídeo de uma placa (ou do Na Mão) está aberto, o teclado vai para o aparelho
    /// dela mesmo com o painel do controle fechado, como na página web. Um controle invisível fica montado por baixo
    /// da imagem só para receber as teclas; com o painel aberto, quem recebe é o do painel.
    /// (No Mac as teclas continuam indo só para o controle aberto, pelo foco, e para os atalhos do menu Controle.)
    public func tecladoNoAparelho(painelAberto: Bool, servidor: String, token: String, seguirNoAr: Bool) -> some View {
        background {
            #if !targetEnvironment(macCatalyst)
            if !painelAberto && UIDevice.current.userInterfaceIdiom == .pad {
                TelaControleRemoto(servidor: servidor, token: token, seguirNoAr: seguirNoAr)
                    .frame(width: 1, height: 1).opacity(0)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            #endif
        }
    }
}
