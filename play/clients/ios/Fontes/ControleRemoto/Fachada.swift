// O controle remoto do Calivix Remote (play/clients/remote) dentro do app nativo: as telas e o modelo dele são
// compilados como o módulo ControleRemoto (sem cópia), e o app só enxerga o que está aqui.
import SwiftUI

/// O controle remoto inteiro (aparelhos, controle, super controle, parear, ensinar infravermelho), com a sessão do app.
/// seguirNoAr: no No Ar, o controle vai para o aparelho ligado na placa que está no ar (como na web); placa: a que está
/// aberta (sem aparelho conhecido nela, o servidor descobre pela imagem ou o controle pergunta).
/// daImagem: é o controle da imagem aberta no app; o mouse sobre ela (CamadaMouse) vai para o aparelho dele.
public struct TelaControleRemoto: View {
    let servidor: String
    let token: String
    let seguirNoAr: Bool
    let placa: String?
    let painel: PainelControle?
    let daImagem: Bool
    @StateObject private var m = Modelo()
    @Environment(\.scenePhase) private var fase

    public init(servidor: String, token: String, seguirNoAr: Bool = false, placa: String? = nil, painel: PainelControle? = nil, daImagem: Bool = false) {
        self.servidor = servidor; self.token = token; self.seguirNoAr = seguirNoAr; self.placa = placa; self.painel = painel; self.daImagem = daImagem || painel != nil
    }

    public var body: some View {
        ControleView()
            .environmentObject(m)
            .environment(\.painelControle, painel)
            .environment(\.controleDaImagem, daImagem)
            .environment(\.cenaPropria, false) // o fundo é desenhado aqui, na largura toda
            .tint(Cor.acento)
            #if targetEnvironment(macCatalyst)
            // Mac: ao lado da imagem ocupa o painel todo (a largura é a que o usuário puxar); sozinho numa janela
            // larga, cresce com ela até ficar largo demais para um controle
            .frame(maxWidth: painel == nil || painel?.expandido == true ? 820 : .infinity).frame(maxWidth: .infinity)
            .background { CenaVidro().ignoresSafeArea() }
            #else
            // iPad: em tela cheia o controle não estica além de um tamanho bom de usar
            .frame(maxWidth: painel?.expandido == true ? 820 : .infinity).frame(maxWidth: .infinity)
            .background { CenaVidro().ignoresSafeArea() }
            #endif
            .onAppear {
                m.placa = placa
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
    /// iPad e Mac: enquanto o vídeo de uma placa (ou do Na Mão) está aberto, o teclado e o mouse sobre a imagem vão para o aparelho
    /// dela mesmo com o painel do controle fechado, como na página web. Um controle invisível fica montado por baixo
    /// da imagem só para receber as teclas; com o painel aberto, quem recebe é o do painel.
    /// O Esc é sempre do app: fecha o vídeo. O Voltar do aparelho é o Tab.
    public func tecladoNoAparelho(painelAberto: Bool, servidor: String, token: String, seguirNoAr: Bool, placa: String? = nil) -> some View {
        background {
            if !painelAberto && [.pad, .mac].contains(UIDevice.current.userInterfaceIdiom) {
                TelaControleRemoto(servidor: servidor, token: token, seguirNoAr: seguirNoAr, placa: placa, daImagem: true)
                    .frame(width: 1, height: 1).opacity(0)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
