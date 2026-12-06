// Estado do app: a lista de aparelhos, qual está sendo controlado e o que está no ar no No Ar.
import Foundation
import SwiftUI
import UIKit

@MainActor
final class Modelo: ObservableObject {
    @Published var entrou = !Api.shared.token.isEmpty
    @Published var situacao: Situacao?
    @Published var erro: String?
    @Published var aviso: String?
    /// Escolha manual (aba Aparelhos); sem ela, vale o aparelho ligado na placa que está no ar.
    @Published var escolhido: String? = UserDefaults.standard.string(forKey: "aparelho") {
        didSet { UserDefaults.standard.set(escolhido, forKey: "aparelho") }
    }
    private var timer: Timer?
    private let toque = UIImpactFeedbackGenerator(style: .light)

    var aparelhos: [Aparelho] { (situacao?.aparelhos ?? []).filter { $0.oculto != true } }
    var esquecidos: [Aparelho] { (situacao?.aparelhos ?? []).filter { $0.oculto == true } }
    /// Teclado físico (iPad com teclado): com Ativado, setas, Enter e o que for digitado vão para a TV
    @Published var tecladoAtivo = UserDefaults.standard.object(forKey: "teclado") as? Bool ?? true {
        didSet { UserDefaults.standard.set(tecladoAtivo, forKey: "teclado") }
    }
    /// Tudo vai para a TV em fila: as teclas e o texto chegam na ordem em que foram dados
    private var fila: Task<Void, Never>?
    private func naFila(_ f: @escaping () async -> Void) {
        let antes = fila
        fila = Task { await antes?.value; await f() }
    }
    /// A placa no ar (alguém assistindo) com um aparelho ligado nela.
    var noAr: PlacaNoAr? {
        let l = situacao?.noAr ?? []
        return l.first { $0.assistindo > 0 && $0.aparelho != nil } ?? (l.count == 1 && l[0].aparelho != nil ? l[0] : nil)
    }
    var atual: Aparelho? {
        if let e = escolhido, let a = aparelhos.first(where: { $0.id == e }) { return a }
        if let p = noAr?.aparelho, let a = aparelhos.first(where: { $0.id == p }) { return a }
        return aparelhos.first { $0.pronto }
    }
    var placaDoAtual: PlacaNoAr? { (situacao?.noAr ?? []).first { $0.aparelho == atual?.id } }

    func iniciar() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in Task { await self?.atualizar(silencioso: true) } }
        Task { await atualizar() }
    }
    func parar() { timer?.invalidate(); timer = nil }

    func atualizar(silencioso: Bool = false) async {
        guard entrou else { return }
        do { situacao = try await Api.shared.situacao(); erro = nil }
        catch let e as ErroApi where e.status == 401 { sair() }
        catch { if !silencioso || situacao == nil { erro = error.localizedDescription } }
    }

    func usar(_ a: Aparelho?) {
        escolhido = a?.id
        if let a { Task { if let n = try? await Api.shared.conectar(a.id) { trocar(n) } } }
    }
    private func trocar(_ a: Aparelho) {
        guard var s = situacao, let i = s.aparelhos?.firstIndex(where: { $0.id == a.id }) else { return }
        s.aparelhos?[i] = a; situacao = s
    }

    func tecla(_ t: String) {
        guard let a = atual else { return }
        toque.impactOccurred()
        naFila {
            do { try await Api.shared.tecla(a.id, t); if self.aviso != nil { self.aviso = nil } }
            catch { self.aviso = error.localizedDescription; await self.atualizar(silencioso: true) }
        }
    }
    func digitar(_ s: String) {
        guard let a = atual, !s.isEmpty else { return }
        naFila {
            do { try await Api.shared.digitar(a.id, s) } catch { self.aviso = error.localizedDescription }
        }
    }
    func esquecer(_ a: Aparelho, _ sim: Bool) {
        Task {
            do { try await Api.shared.esquecer(a.id, sim); if sim && escolhido == a.id { escolhido = nil }; await atualizar() }
            catch { aviso = error.localizedDescription }
        }
    }
    func abrir(_ app: String) {
        guard let a = atual else { return }
        toque.impactOccurred()
        Task { do { try await Api.shared.abrir(a.id, app: app) } catch { aviso = error.localizedDescription } }
    }

    func sair() { Api.shared.token = ""; entrou = false; situacao = nil; parar() }
}
