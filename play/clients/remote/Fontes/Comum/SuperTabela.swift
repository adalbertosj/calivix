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
                 "LAST": "Canal anterior", "EXIT": "Sair", "RED": "Vermelho", "GREEN": "Verde", "YELLOW": "Amarelo", "BLUE": "Azul"]
        for n in 0...9 { d["NUM_\(n)"] = "\(n)" }
        return d
    }()
    static let teclasIr = ["POWER", "UP", "DOWN", "LEFT", "RIGHT", "OK", "BACK", "MENU", "GUIDE", "VOL_UP", "VOL_DOWN", "MUTE", "CH_UP", "CH_DOWN", "INFO", "LAST", "EXIT",
                           "RED", "GREEN", "YELLOW", "BLUE", "REWIND", "PLAY_PAUSE", "FORWARD"] + [1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map { "NUM_\($0)" }
    static let simboloDaTecla: [String: String] = {
        var d = ["POWER": "⏻", "UP": "▲", "DOWN": "▼", "LEFT": "◀", "RIGHT": "▶", "OK": "OK", "BACK": "↩︎", "HOME": "⌂", "MENU": "☰", "SETTINGS": "⚙︎",
                 "VOL_UP": "VOL+", "VOL_DOWN": "VOL−", "MUTE": "MUDO", "CH_UP": "CH+", "CH_DOWN": "CH−", "PLAY_PAUSE": "⏯︎", "STOP": "⏹︎", "NEXT": "⏭︎", "PREV": "⏮︎",
                 "REWIND": "⏪︎", "FORWARD": "⏩︎", "GUIDE": "▦", "INFO": "ⓘ", "INPUT": "⇄", "SEARCH": "⌕", "ASSIST": "🎤", "CAPTIONS": "CC", "LAST": "↺", "EXIT": "✕"]
        for n in 0...9 { d["NUM_\(n)"] = "\(n)" }
        return d
    }()
    static let corDaTecla = ["RED": "#e5484d", "GREEN": "#30a46c", "YELLOW": "#f5d90a", "BLUE": "#3e63dd", "POWER": "#e5484d"]
    static let cores: [(String, String)] = [("", "Normal"), ("destaque", "Destaque"), ("#e5484d", "Vermelho"), ("#30a46c", "Verde"), ("#f5d90a", "Amarelo"), ("#3e63dd", "Azul")]
    static let repete: Set<String> = ["UP", "DOWN", "LEFT", "RIGHT", "VOL_UP", "VOL_DOWN", "CH_UP", "CH_DOWN", "DEL", "REWIND", "FORWARD"]
    /// as teclas na ordem de um controle: ligar primeiro, depois navegação, volume e canais, mídia, números e cores
    static let ordem: [String] = ["POWER", "UP", "DOWN", "LEFT", "RIGHT", "OK", "BACK", "HOME", "MENU", "SETTINGS", "VOL_UP", "VOL_DOWN", "MUTE", "CH_UP", "CH_DOWN", "LAST",
        "GUIDE", "INFO", "EXIT", "INPUT", "PLAY_PAUSE", "STOP", "REWIND", "FORWARD", "PREV", "NEXT", "SEARCH", "ASSIST", "CAPTIONS"]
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
        itens.contains { o in o.botao && o.id != b.id && b.x < o.x + (o.w ?? 1) && o.x < b.x + (b.w ?? 1) && b.y < o.y + (o.h ?? 1) && o.y < b.y + (b.h ?? 1) }
    }
    static func lugarLivre(_ itens: [ItemSuper], w: Double, h: Double) -> (Double, Double) {
        var y = 0.0
        while y < 80 { var x = 0.0; while x + w <= colunas { let t = ItemSuper(id: "_", tipo: "botao", x: x, y: y, w: w, h: h); if !sobrepoe(itens, t) { return (x, y) }; x += 1 }; y += 0.5 }
        return (0, 0)
    }
    static func fim(_ itens: [ItemSuper]) -> Double { itens.map { $0.botao ? $0.y + ($0.h ?? 1) : $0.y + 0.6 }.max() ?? 0 }
    static func novoId() -> String { String(UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(8)) }
}
