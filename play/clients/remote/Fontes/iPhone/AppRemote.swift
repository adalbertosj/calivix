// Calivix Remote: o app (fica num arquivo próprio para as telas do controle também entrarem no app Calivix
// nativo, play/clients/ios, como o módulo ControleRemoto).
import SwiftUI

@main
struct CalivixRemoteApp: App {
    @StateObject private var m = Modelo()
    @Environment(\.scenePhase) private var fase
    var body: some Scene {
        WindowGroup {
            Group { if m.entrou { ControleView() } else { EntrarView() } }
                .environmentObject(m)
                .preferredColorScheme(.dark)
                .tint(Cor.acento)
        }
        .onChange(of: fase) { _, f in if f == .active, m.entrou { m.iniciar() } else if f == .background { m.parar() } }
    }
}
