// Tabelas do super controle (símbolos, nomes das teclas, cores, grade), comuns ao iPhone/iPad e ao relógio.
import SwiftUI

enum SuperTabela {
    static let colunas = 4.0
    static let linha: CGFloat = 54
    static let simbolos: [(String, String)] = [
        ("⏻", "Liga/desliga"), ("▲", "Cima"), ("▼", "Baixo"), ("◀", "Esquerda"), ("▶", "Direita"), ("OK", "OK"),
        ("VOL+", "Volume +"), ("VOL−", "Volume −"), ("CH+", "Canal +"), ("CH−", "Canal −"), ("MUDO", "Mudo"), ("＋", "Mais"), ("−", "Menos"),
        ("⏯︎", "Tocar/pausar"), ("⏵︎", "Tocar"), ("⏸︎", "Pausar"), ("⏹︎", "Parar"), ("⏺︎", "Gravar"), ("⏮︎", "Anterior"), ("⏭︎", "Próximo"), ("⏪︎", "Voltar rápido"), ("⏩︎", "Avançar"),
        ("⌂", "Início"), ("↩︎", "Voltar"), ("☰", "Menu"), ("ⓘ", "Info"), ("✕", "Sair"), ("⇄", "Entrada"), ("▦", "Guia"), ("↺", "Último canal"),
        ("⚙︎", "Ajustes"), ("⌕", "Buscar"), ("🎤", "Voz"), ("CC", "Legendas"), ("★", "Favorito"), ("◷", "Timer"), ("☾", "Dormir"),
        ("1", "1"), ("2", "2"), ("3", "3"), ("4", "4"), ("5", "5"), ("6", "6"), ("7", "7"), ("8", "8"), ("9", "9"), ("0", "0"),
    ]
    static let nomes: [String: String] = {
        var d = ["POWER": "Liga/desliga", "UP": "Cima", "DOWN": "Baixo", "LEFT": "Esquerda", "RIGHT": "Direita", "OK": "OK", "BACK": "Voltar", "HOME": "Início",
                 "MENU": "Menu", "SETTINGS": "Ajustes", "VOL_UP": "Volume +", "VOL_DOWN": "Volume −", "MUTE": "Mudo", "CH_UP": "Canal +", "CH_DOWN": "Canal −",
                 "PLAY_PAUSE": "Tocar/pausar", "STOP": "Parar", "NEXT": "Próximo", "PREV": "Anterior", "REWIND": "Voltar o vídeo", "FORWARD": "Avançar o vídeo",
                 "GUIDE": "Guia", "INFO": "Info", "INPUT": "Entrada", "SEARCH": "Buscar", "ASSIST": "Assistente", "CAPTIONS": "Legendas", "DEL": "Apagar", "ENTER": "Enter",
                 "LAST": "Canal anterior", "EXIT": "Sair", "RED": "Vermelho", "GREEN": "Verde", "YELLOW": "Amarelo", "BLUE": "Azul",
                 "NETFLIX": "Netflix", "PRIME": "Prime Video", "LIST": "Lista de canais", "PLAY": "Play", "PAUSE": "Pausa",
                 "APPS": "Apps abertos", "CONTROL_CENTER": "Central de Controle", "SCREENSAVER": "Protetor de tela", "POWER_ON": "Ligar", "POWER_OFF": "Desligar"]
        for n in 0...9 { d["NUM_\(n)"] = "\(n)" }
        return d
    }()
    /// 2.0.45: as teclas do controle da TV LG (aparelho infravermelho com o modelo "tv-lg")
    static let teclasLg = ["POWER", "INPUT", "SETTINGS", "UP", "DOWN", "LEFT", "RIGHT", "OK", "BACK", "HOME", "EXIT", "GUIDE", "VOL_UP", "VOL_DOWN", "MUTE",
                           "CH_UP", "CH_DOWN", "LIST", "NETFLIX", "PRIME", "RED", "GREEN", "YELLOW", "BLUE", "REWIND", "PLAY", "PAUSE", "STOP", "FORWARD"]
        + [1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map { "NUM_\($0)" }
    static func teclasIr(_ layout: String?) -> [String] { layout == "tv-lg" || layout == "tv" ? teclasLg : teclasIr }
    static let teclasIr = ["POWER", "UP", "DOWN", "LEFT", "RIGHT", "OK", "BACK", "MENU", "GUIDE", "VOL_UP", "VOL_DOWN", "MUTE", "CH_UP", "CH_DOWN", "INFO", "LAST", "EXIT",
                           "RED", "GREEN", "YELLOW", "BLUE", "REWIND", "PLAY_PAUSE", "FORWARD"] + [1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map { "NUM_\($0)" }
    static let simboloDaTecla: [String: String] = {
        var d = ["POWER": "⏻", "UP": "▲", "DOWN": "▼", "LEFT": "◀", "RIGHT": "▶", "OK": "OK", "BACK": "↩︎", "HOME": "⌂", "MENU": "☰", "SETTINGS": "⚙︎",
                 "VOL_UP": "VOL+", "VOL_DOWN": "VOL−", "MUTE": "MUDO", "CH_UP": "CH+", "CH_DOWN": "CH−", "PLAY_PAUSE": "⏯︎", "STOP": "⏹︎", "NEXT": "⏭︎", "PREV": "⏮︎",
                 "REWIND": "⏪︎", "FORWARD": "⏩︎", "GUIDE": "▦", "INFO": "ⓘ", "INPUT": "⇄", "SEARCH": "⌕", "ASSIST": "🎤", "CAPTIONS": "CC", "LAST": "↺", "EXIT": "✕",
                 "NETFLIX": "N", "PRIME": "prime", "LIST": "LIST", "PLAY": "▶︎", "PAUSE": "⏸︎",
                 "APPS": "▣", "CONTROL_CENTER": "☷", "SCREENSAVER": "☾", "POWER_ON": "⏻", "POWER_OFF": "⏻"]
        for n in 0...9 { d["NUM_\(n)"] = "\(n)" }
        return d
    }()
    static let corDaTecla = ["RED": "#e5484d", "GREEN": "#30a46c", "YELLOW": "#f5d90a", "BLUE": "#3e63dd", "POWER": "#e5484d"]
    // 2.0.43: paleta maior (a mesma do painel web e do Feixe); dá para escolher qualquer outra
    static let cores: [(String, String)] = [("", "Normal"), ("destaque", "Destaque"), ("#e5484d", "Vermelho"), ("#f76b15", "Laranja"), ("#ffb224", "Âmbar"), ("#f5d90a", "Amarelo"),
        ("#99d52a", "Lima"), ("#30a46c", "Verde"), ("#12a594", "Verde-água"), ("#05a2c2", "Ciano"), ("#0090ff", "Azul-claro"), ("#3e63dd", "Azul"),
        ("#5b5bd6", "Índigo"), ("#8e4ec6", "Roxo"), ("#ab4aba", "Lilás"), ("#d6409f", "Rosa"), ("#e93d82", "Framboesa"), ("#ad7f58", "Marrom"),
        ("#8b8d98", "Cinza"), ("#3a3f4b", "Grafite"), ("#111318", "Preto"), ("#f0f0f3", "Branco")]
    /// cor clara: o texto por cima fica escuro
    static func claro(_ hex: String) -> Bool {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return false }
        return 0.299 * Double(v >> 16) + 0.587 * Double((v >> 8) & 255) + 0.114 * Double(v & 255) > 165
    }
    /// Color → "#rrggbb" (a cor escolhida no seletor do sistema)
    static func hex(_ c: Color) -> String? {
        #if os(iOS)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        let n = { (x: CGFloat) in max(0, min(255, Int((x * 255).rounded()))) }
        return String(format: "#%02x%02x%02x", n(r), n(g), n(b))
        #else
        return nil
        #endif
    }
    /// iniciais do nome, para o ícone sem figura e sem símbolo ("Menu Claro" → MC)
    static func sigla(_ t: String) -> String {
        t.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
    static let repete: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "DEL", "REWIND", "FORWARD"]
    /// as teclas na ordem de um controle: ligar primeiro, depois navegação, volume e canais, mídia, números e cores
    static let ordem: [String] = ["POWER", "POWER_ON", "POWER_OFF", "UP", "DOWN", "LEFT", "RIGHT", "OK", "BACK", "HOME", "MENU", "SETTINGS", "VOL_UP", "VOL_DOWN", "MUTE", "CH_UP", "CH_DOWN", "LAST",
        "GUIDE", "INFO", "EXIT", "INPUT", "LIST", "NETFLIX", "PRIME", "PLAY_PAUSE", "PLAY", "PAUSE", "STOP", "REWIND", "FORWARD", "PREV", "NEXT", "APPS", "CONTROL_CENTER", "SCREENSAVER", "SEARCH", "ASSIST", "CAPTIONS"]
        + [1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map { "NUM_\($0)" } + ["RED", "GREEN", "YELLOW", "BLUE", "DEL", "ENTER"]
    static func ordenar(_ l: [String]) -> [String] { l.sorted { (ordem.firstIndex(of: $0) ?? 99) < (ordem.firstIndex(of: $1) ?? 99) } }
    /// 0,1 s de cada vez até 1 s; depois, 0,5 s (até 10 s)
    static func passoEspera(_ v: Double, _ dir: Double) -> Double { max(0, min(10000, v + dir * ((dir > 0 ? v >= 1000 : v > 1000) ? 500 : 100))) }
    static func nome(_ t: String?) -> String { nomes[t ?? ""] ?? (t ?? "") }
    static func cor(_ hex: String) -> Color? {
        guard hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
    static func sobrepoe(_ itens: [ItemSuper], _ b: ItemSuper) -> Bool {
        itens.contains { o in o.temArea && o.id != b.id && b.x < o.x + (o.w ?? 1) && o.x < b.x + (b.w ?? 1) && b.y < o.y + (o.h ?? 1) && o.y < b.y + (b.h ?? 1) }
    }
    static func lugarLivre(_ itens: [ItemSuper], w: Double, h: Double) -> (Double, Double) {
        var y = 0.0
        while y < 80 { var x = 0.0; while x + w <= colunas { let t = ItemSuper(id: "_", tipo: "botao", x: x, y: y, w: w, h: h); if !sobrepoe(itens, t) { return (x, y) }; x += 0.5 }; y += 0.5 }
        return (0, 0)
    }
    static func fim(_ itens: [ItemSuper]) -> Double { itens.map { $0.temArea ? $0.y + ($0.h ?? 1) : $0.y + 0.6 }.max() ?? 0 }
    /// trackpad (2.0.13): as teclas que ele usa e o pedaço de dedo por seta, em pontos
    static let setasTrackpad = ["UP", "DOWN", "LEFT", "RIGHT", "OK"]
    static let passoDeslize: CGFloat = 36
    /// onde o dedo tocou no trackpad: o meio (OK) ou o anel, os 25% de fora de cada lado (a seta daquele lado)
    static func ladoTrackpad(_ p: CGPoint, _ tam: CGSize) -> String {
        let nx = (p.x - tam.width / 2) / (tam.width / 2), ny = (p.y - tam.height / 2) / (tam.height / 2)
        if max(abs(nx), abs(ny)) <= 0.5 { return "OK" }
        return abs(nx) > abs(ny) ? (nx > 0 ? "RIGHT" : "LEFT") : (ny > 0 ? "DOWN" : "UP")
    }
    /// 0,5 → "½", 1,5 → "1½", 2 → "2" (tamanhos de meia em meia coluna, 2.0.14)
    static func fracao(_ n: Double) -> String { n.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(n)) : (n < 1 ? "" : String(Int(n))) + "½" }
    static func novoId() -> String { String(UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(8)) }
}

/// Trackpad como o do Apple Remote: um retângulo com o desenho do anel. Deslizar manda uma seta a cada 36 pt na
/// direção que mais andou; tocar sem deslizar manda OK (no meio) ou a seta do lado tocado (no anel, os 25% de
/// fora); segurar no anel repete a seta. O anel acende onde a seta foi.
struct TrackpadView: View {
    let nome: String
    let falta: Bool
    let ativo: Bool
    var passo: CGFloat = SuperTabela.passoDeslize // pontos de dedo por seta (no relógio, menos)
    var aoSegurar: (Bool) -> Void = { _ in } // dedo no trackpad: a rolagem da tela para, para não roubar o gesto
    let mandar: (String) -> Void
    @State private var inicio: CGPoint?
    @State private var ancora: CGPoint = .zero
    @State private var deslizou = false
    @State private var segurou = false
    @State private var repetir: Task<Void, Never>?
    @State private var aceso: String?
    @State private var acesoEm = Date.distantPast

    var body: some View {
        GeometryReader { g in
            let lado = max(10, min(g.size.width * 0.88, g.size.height - 26))
            ZStack {
                Color.clear.vidro(RoundedRectangle(cornerRadius: 26), tracejada: falta).brightness(inicio != nil ? 0.05 : 0)
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 2)
                    Circle().stroke(Color.white.opacity(aceso == "OK" ? 0.6 : 0.08), lineWidth: 1).frame(width: lado * 0.3, height: lado * 0.3)
                    ForEach(["UP", "DOWN", "LEFT", "RIGHT"], id: \.self) { k in
                        let d = lado / 2 - lado * 0.1
                        Circle().fill(Color.white.opacity(aceso == k ? 1 : 0.25)).frame(width: 6, height: 6)
                            .shadow(color: .white.opacity(aceso == k ? 0.8 : 0), radius: 6)
                            .offset(x: k == "LEFT" ? -d : k == "RIGHT" ? d : 0, y: k == "UP" ? -d : k == "DOWN" ? d : 0)
                    }
                }
                .frame(width: lado, height: lado).offset(y: -6)
                Text(nome).font(.system(size: 10)).kerning(0.6).foregroundStyle(.white.opacity(0.28)).lineLimit(1).padding(.horizontal, 10)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 5)
            }
            .opacity(falta ? 0.5 : 1)
            .contentShape(Rectangle())
            .gesture(ativo ? gesto(g.size) : nil)
        }
    }

    private func manda(_ k: String) {
        mandar(k)
        aceso = k; acesoEm = Date()
        let em = acesoEm
        Task { try? await Task.sleep(nanoseconds: 300_000_000); if acesoEm == em { withAnimation(.easeOut(duration: 0.2)) { aceso = nil } } }
    }
    private func gesto(_ tam: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if inicio == nil {
                    aoSegurar(true)
                    inicio = v.startLocation; ancora = v.startLocation; deslizou = false; segurou = false
                    let lado = SuperTabela.ladoTrackpad(v.startLocation, tam)
                    if lado != "OK" {
                        repetir = Task {
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            guard !Task.isCancelled, !deslizou else { return }
                            segurou = true
                            while !Task.isCancelled { manda(lado); try? await Task.sleep(nanoseconds: 150_000_000) }
                        }
                    }
                }
                guard !segurou, let i = inicio else { return }
                if !deslizou {
                    if hypot(v.location.x - i.x, v.location.y - i.y) < 8 { return }
                    deslizou = true; repetir?.cancel()
                }
                let dx = v.location.x - ancora.x, dy = v.location.y - ancora.y, p = passo
                guard max(abs(dx), abs(dy)) >= p else { return }
                if abs(dx) > abs(dy) { manda(dx > 0 ? "RIGHT" : "LEFT"); ancora = CGPoint(x: ancora.x + (dx > 0 ? p : -p), y: v.location.y) }
                else { manda(dy > 0 ? "DOWN" : "UP"); ancora = CGPoint(x: v.location.x, y: ancora.y + (dy > 0 ? p : -p)) }
            }
            .onEnded { v in
                repetir?.cancel(); repetir = nil
                if !deslizou && !segurou { manda(SuperTabela.ladoTrackpad(v.startLocation, tam)) }
                inicio = nil
                aoSegurar(false)
            }
    }
}

/// 2.0.47: os ícones que se pode pôr num botão do controle infravermelho (os mesmos nomes do painel web do Calivix)
enum IconesTecla {
    static let lista: [(nome: String, simbolo: String)] = [
        ("power", "power"), ("up", "chevron.up"), ("down", "chevron.down"), ("left", "chevron.left"), ("right", "chevron.right"),
        ("back", "arrow.uturn.backward"), ("home", "house"), ("menu", "line.3.horizontal"), ("mute", "speaker.slash"),
        ("volUp", "speaker.plus"), ("volDown", "speaker.minus"), ("tocar", "play.fill"), ("pausa", "pause.fill"), ("play", "playpause"),
        ("parar", "stop.fill"), ("rew", "backward.fill"), ("ff", "forward.fill"), ("input", "display"), ("settings", "gearshape"),
        ("info", "info.circle"), ("lista", "list.bullet"), ("guia", "calendar"), ("tv", "tv"), ("estrela", "star"), ("coracao", "heart"),
        ("fechar", "xmark"),
    ]
    static func simbolo(_ nome: String?) -> String? { nome.flatMap { n in lista.first { $0.nome == n }?.simbolo } }
}
