// Listas fixas e nomes amigáveis, iguais aos de play/server/public/tvs/core/tv.js.
import Foundation

enum TVDados {
    static let launcher = "com.gathin.tvhome"
    static let setup = "com.google.android.tungsten.setupwraith"
    static let pacoteRE = "^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z0-9_]+)+$"
    static let nucleoRE = "^(android|android\\.ext\\.(services|shared)|com\\.android\\.sdksandbox|com\\.android\\.location\\.fused|com\\.android\\.systemui|com\\.android\\.shell|com\\.android\\.phone|com\\.android\\.settings|com\\.android\\.tv\\.settings|com\\.(google\\.)?android\\.(permissioncontroller|packageinstaller|ext\\.services|ext\\.shared|modulemetadata)|com\\.google\\.android\\.overlay\\.modules.*|com\\.android\\.providers\\..*|com\\.cltv\\.mal|com\\.mediatek\\.(tis|tv\\.service|tv\\.agent))$"
    static let nucleoOkRE = "^com\\.android\\.providers\\.(calendar|contacts|userdictionary|blockednumber)$"

    static func pacoteValido(_ p: String) -> Bool { p.range(of: pacoteRE, options: .regularExpression) != nil }
    static func nucleo(_ p: String) -> Bool {
        p.range(of: nucleoRE, options: .regularExpression) != nil && p.range(of: nucleoOkRE, options: .regularExpression) == nil
    }
    /// "https://play.google.com/store/apps/details?id=com.x" ou "com.x" → "com.x"
    static func pacoteDe(_ v: String) -> String {
        let s = v.trimmingCharacters(in: .whitespaces)
        if let r = s.range(of: "[?&]id=([A-Za-z0-9_.]+)", options: .regularExpression) {
            return String(s[r]).replacingOccurrences(of: "^[?&]id=", with: "", options: .regularExpression)
        }
        return s
    }

    struct Recurso: Identifiable { let id, nome, desc: String; let pacotes: [String] }
    static let recursos: [Recurso] = [
        .init(id: "chromecast", nome: "Chromecast integrado", desc: "Transmitir do celular para a TV (YouTube, Spotify Connect…)", pacotes: ["com.google.android.apps.mediashell"]),
        .init(id: "controle", nome: "Controle pelo celular e microfone do controle", desc: "App Google TV no celular; também leva a voz do controle remoto físico", pacotes: ["com.google.android.tv.remote.service"]),
        .init(id: "midia_usb", nome: "Player de mídia USB", desc: "Fotos e vídeos de pendrive", pacotes: ["com.tcl.ui_mediaCenter"]),
        .init(id: "alexa", nome: "Alexa", desc: "Cliente Alexa da TCL", pacotes: ["com.tcl.smartalexa"]),
        .init(id: "assistente", nome: "Google Assistente", desc: "Busca por voz do Google", pacotes: ["com.google.android.katniss"]),
        .init(id: "miracast", nome: "Espelhamento (Miracast)", desc: "Espelhar a tela de um celular Android", pacotes: ["com.tcl.miracast"]),
        .init(id: "jogos", nome: "Barra de jogos", desc: "Sobreposição do modo jogo para consoles", pacotes: ["com.tcl.gamebar"]),
        .init(id: "protetor", nome: "Protetor de tela Ambiente (Google)", desc: "O launcher limpo traz um relógio no lugar", pacotes: ["com.google.android.apps.tv.dreamx"]),
    ]

    struct AppLoja: Identifiable { let pacote, nome, tipo: String; var id: String { pacote } }
    static let loja: [AppLoja] = [
        .init(pacote: "com.tailscale.ipn", nome: "Tailscale", tipo: "Rede"),
        .init(pacote: "com.google.android.youtube.tv", nome: "YouTube", tipo: "Vídeo"),
        .init(pacote: "com.netflix.ninja", nome: "Netflix", tipo: "Vídeo"),
        .init(pacote: "com.amazon.amazonvideo.livingroom", nome: "Prime Video", tipo: "Vídeo"),
        .init(pacote: "com.globo.globotv", nome: "Globoplay", tipo: "Vídeo"),
        .init(pacote: "com.disney.disneyplus", nome: "Disney+", tipo: "Vídeo"),
        .init(pacote: "com.wbd.stream", nome: "Max", tipo: "Vídeo"),
        .init(pacote: "com.apple.atve.androidtv.appletv", nome: "Apple TV", tipo: "Vídeo"),
        .init(pacote: "com.cbs.ca", nome: "Paramount+", tipo: "Vídeo"),
        .init(pacote: "com.crunchyroll.crunchyroid", nome: "Crunchyroll", tipo: "Vídeo"),
        .init(pacote: "tv.pluto.android", nome: "Pluto TV", tipo: "Vídeo"),
        .init(pacote: "tv.twitch.android.app", nome: "Twitch", tipo: "Vídeo"),
        .init(pacote: "com.spotify.tv.android", nome: "Spotify", tipo: "Música"),
        .init(pacote: "deezer.android.app", nome: "Deezer", tipo: "Música"),
        .init(pacote: "com.plexapp.android", nome: "Plex", tipo: "Mídia da casa"),
        .init(pacote: "org.jellyfin.androidtv", nome: "Jellyfin", tipo: "Mídia da casa"),
        .init(pacote: "org.videolan.vlc", nome: "VLC", tipo: "Mídia da casa"),
        .init(pacote: "org.xbmc.kodi", nome: "Kodi", tipo: "Mídia da casa"),
        .init(pacote: "com.valvesoftware.steamlink", nome: "Steam Link", tipo: "Jogos"),
        .init(pacote: "com.limelight", nome: "Moonlight", tipo: "Jogos"),
        .init(pacote: "com.yablio.sendfilestotv", nome: "Send Files to TV", tipo: "Ferramentas"),
        .init(pacote: "com.lonelycatgames.Xplore", nome: "X-plore (arquivos)", tipo: "Ferramentas"),
        .init(pacote: "com.tvwebbrowser.v22", nome: "TV Web Browser", tipo: "Ferramentas"),
        .init(pacote: "com.esaba.downloader", nome: "Downloader", tipo: "Ferramentas"),
    ]
    static var tiposLoja: [String] { var v: [String] = []; for a in loja where !v.contains(a.tipo) { v.append(a.tipo) }; return v }

    static let fixosDock = ["com.google.android.youtube.tv", "com.netflix.ninja", "com.amazon.amazonvideo.livingroom", "com.disney.disneyplus",
                            "com.globo.globotv", "com.spotify.tv.android", "com.android.vending"]

    static func nome(_ p: String) -> String {
        let conhecidos: [String: String] = [
            "com.google.android.youtube.tv": "YouTube", "com.netflix.ninja": "Netflix", "com.amazon.amazonvideo.livingroom": "Prime Video",
            "com.globo.globotv": "Globoplay", "com.disney.disneyplus": "Disney+", "com.wbd.stream": "Max", "com.spotify.tv.android": "Spotify",
            "com.apple.atve.androidtv.appletv": "Apple TV", "org.jellyfin.androidtv": "Jellyfin", "com.cbs.ca": "Paramount+",
            "com.mercadolibre.android.mplay_tv": "Mercado Play", "com.brasilparalelo.athena": "Brasil Paralelo", "com.tvwebbrowser.v22": "TV Web Browser",
            "io.github.visnkmr.wirelessexplorer": "Wireless Explorer", "com.google.android.youtube.tvmusic": "YouTube Music",
            "com.google.android.videos": "Google TV (loja)", "com.android.vending": "Play Store", "com.tcl.tv": "TV ao vivo (TCL)",
            "com.google.android.apps.tv.launcherx": "Tela inicial do Google TV", launcher: "Launcher limpo (Calivix)",
        ]
        if let n = conhecidos[p] { return n }
        if let r = recursos.first(where: { $0.pacotes.contains(p) }) { return r.nome }
        if let a = loja.first(where: { $0.pacote == p }) { return a.nome }
        let ult = p.split(separator: ".").last.map(String.init) ?? p
        return ult.prefix(1).uppercased() + ult.dropFirst()
    }

    /// Grupos das listas testadas, em português
    static func grupo(_ n: String?) -> String {
        let s = n ?? ""
        let t: [(String, String)] = [("telemetry|analytics", "Telemetria e análise"), ("content|ads|promo|recommend", "Conteúdo, anúncios e promoções"),
                                     ("background", "Serviços em segundo plano"), ("preload|bloat|bundled", "Apps pré-instalados"),
                                     ("by choice|optional", "Desligados por escolha"), ("home|launcher|setup", "Tela inicial e configuração"),
                                     ("voice|assistant", "Voz e assistente")]
        return t.first { s.range(of: $0.0, options: [.regularExpression, .caseInsensitive]) != nil }?.1 ?? (s.isEmpty ? "Pacotes" : s)
    }

    static func quando(_ iso: String?) -> String {
        guard let iso, let d = ISO8601DateFormatter.comFracao.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "nunca" }
        let s = Date().timeIntervalSince(d)
        if s < 60 { return "agora" }
        if s < 3600 { return "há \(Int((s / 60).rounded())) min" }
        if s < 86400 { return "há \(Int((s / 3600).rounded())) h" }
        let f = DateFormatter(); f.dateFormat = "dd/MM/yy"; return f.string(from: d)
    }
    static func dataHora(_ iso: String?) -> String {
        guard let iso, let d = ISO8601DateFormatter.comFracao.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short; f.locale = Locale(identifier: "pt_BR"); return f.string(from: d)
    }
    /// "192.168.0.43" ou "192.168.0.4:5188" → (ip, porta)
    static func lerEndereco(_ s: String) -> (ip: String, porta: Int)? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.range(of: "^\\d{1,3}(\\.\\d{1,3}){3}(:\\d{1,5})?$", options: .regularExpression) != nil else { return nil }
        let p = t.split(separator: ":")
        let porta = p.count > 1 ? Int(p[1]) ?? 0 : 5555
        return (1...65535).contains(porta) ? (String(p[0]), porta) : nil
    }
}

extension ISO8601DateFormatter {
    static let comFracao: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}
