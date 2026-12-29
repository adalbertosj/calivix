// Ponte iPhone ↔ Apple Watch: o iPhone passa o servidor e o acesso já liberado para o relógio,
// assim ninguém precisa digitar endereço e senha no pulso.
import Foundation
import WatchConnectivity

final class Ponte: NSObject, WCSessionDelegate {
    static let shared = Ponte()
    private weak var modelo: Modelo?

    func iniciar(_ m: Modelo) {
        modelo = m
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    private var pacote: [String: Any] {
        ["servidor": Api.shared.servidor, "token": Api.shared.token, "casa": Api.shared.casa, "visual": Visual.atual.rawValue]
    }

    /// iPhone: deixa o acesso atual à mão do relógio (chega mesmo com o app do relógio fechado)
    func enviar() {
        #if os(iOS)
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(pacote)
        #endif
    }
    /// Relógio: pede ao iPhone (aberto ou não) o acesso, quando ainda não entrou
    func pedir() {
        #if os(watchOS)
        let s = WCSession.default
        if let c = s.receivedApplicationContext as [String: Any]?, !c.isEmpty { receber(c) }
        guard s.activationState == .activated, s.isReachable else { return }
        s.sendMessage(["pedir": true], replyHandler: { [weak self] r in self?.receber(r) }, errorHandler: nil)
        #endif
    }
    private func receber(_ c: [String: Any]) {
        let servidor = c["servidor"] as? String ?? "", token = c["token"] as? String ?? "", casa = c["casa"] as? String
        if let v = c["visual"] as? String, Visual(rawValue: v) != nil { DispatchQueue.main.async { UserDefaults.standard.set(v, forKey: Visual.chave) } }
        Task { @MainActor in self.modelo?.recebeu(servidor: servidor, token: token, casa: casa) }
    }

    // ---------- WCSessionDelegate ----------
    func session(_ s: WCSession, activationDidCompleteWith st: WCSessionActivationState, error: Error?) {
        #if os(iOS)
        enviar()
        #else
        pedir()
        #endif
    }
    func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) {
        #if os(watchOS)
        receber(c)
        #endif
    }
    func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler(pacote)
    }
    #if os(iOS)
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { WCSession.default.activate() }
    func sessionWatchStateDidChange(_ s: WCSession) { enviar() }
    #else
    func sessionReachabilityDidChange(_ s: WCSession) { if s.isReachable { pedir() } }
    #endif
}
