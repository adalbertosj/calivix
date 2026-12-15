// Miniatura de um vídeo (/api/videos/<id>/miniatura), guardada em memória e em disco.
import SwiftUI

@MainActor
final class Imagens {
    static let shared = Imagens()
    private let cache = NSCache<NSString, UIImage>()
    private var semImagem: Set<String> = []
    private var pedindo: [String: Task<UIImage?, Never>] = [:]

    func guardada(_ id: String) -> UIImage? { cache.object(forKey: id as NSString) }

    func carregar(_ id: String) async -> UIImage? {
        if let i = guardada(id) { return i }
        if semImagem.contains(id) { return nil }
        if let t = pedindo[id] { return await t.value }
        let t = Task<UIImage?, Never> {
            guard let r = Api.shared.pedido("/api/videos/\(id)/miniatura"),
                  let (d, resp) = try? await Api.shared.sessaoImagens.data(for: r) else { return nil }
            if (resp as? HTTPURLResponse)?.statusCode == 404 { semImagem.insert(id); return nil }
            guard let img = UIImage(data: d) else { return nil }
            // decodifica fora da tela, para a rolagem não engasgar
            return await img.byPreparingForDisplay() ?? img
        }
        pedindo[id] = t
        let i = await t.value
        pedindo[id] = nil
        if let i { cache.setObject(i, forKey: id as NSString) }
        return i
    }
}

struct Miniatura: View {
    let id: String
    @State private var img: UIImage?
    var body: some View {
        ZStack {
            Rectangle().fill(Cor.cartao2)
            if let img { Image(uiImage: img).resizable().scaledToFill() }
            else { Image(systemName: "film").font(.title2).foregroundStyle(Cor.linha) }
        }
        .clipped()
        .task(id: id) {
            if img == nil { img = Imagens.shared.guardada(id) }
            if img == nil { img = await Imagens.shared.carregar(id) }
        }
    }
}
