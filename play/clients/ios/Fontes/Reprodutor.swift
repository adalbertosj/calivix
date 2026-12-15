// O player da biblioteca (AVPlayer): HLS do servidor ou o arquivo original, qualidade automática que desce um
// degrau quando trava (como play/server/public/app/app.js), legendas WebVTT desenhadas por cima do vídeo,
// posição guardada no servidor, miniatura (PiP) automática ao sair do app, AirPlay e a tela bloqueada (Now Playing).
import AVKit
import MediaPlayer
import VideoToolbox
import SwiftUI

/// A camada do vídeo. Fica guardada no Reprodutor: com a miniatura aberta, o player sai da tela e o vídeo continua.
final class TelaVideo: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var camada: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct Cue { let ini: Double; let fim: Double; let texto: String }

/// kbit/s necessários para cada versão sem travar
let NECESSARIO: [String: Double] = ["1080": 9000, "720": 4500, "480": 2000, "360": 0]

@MainActor
final class Reprodutor: NSObject, ObservableObject {
    let video: Video
    weak var estado: Estado?
    let player = AVPlayer()
    let tela = TelaVideo()
    private(set) var pip: AVPictureInPictureController?

    @Published var tempo: Double = 0
    @Published var duracao: Double
    @Published var tocando = false
    @Published var esperando = false
    @Published var mensagem: String? = "Preparando…"
    @Published var fonte = ""
    @Published var modo: String
    @Published var legenda = -1
    @Published var textoLegenda = ""
    @Published var pipAtivo = false
    @Published var preencher = false
    @Published var aviso: String?
    private(set) var escada: [String] = []

    private var cues: [Cue] = []
    private var esperas: [Date] = []
    private var timerEspera: Task<Void, Never>?
    private var inicioCarga = Date()
    private var trocando = false
    private var pulando = false
    private var pulo: Double?
    private var ultimoEnvio = Date()
    private var obsItem: NSKeyValueObservation?
    private var obsEstado: NSKeyValueObservation?
    private var obsTempo: Any?
    private var notifs: [NSObjectProtocol] = []
    private var alvos: [(MPRemoteCommand, Any)] = []
    private(set) var encerrado = false

    init(video: Video, inicio: Double, estado: Estado) {
        self.video = video
        self.estado = estado
        duracao = video.duracao ?? 0
        modo = UserDefaults.standard.string(forKey: "qualidade") ?? "auto"
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        tela.backgroundColor = .black
        tela.camada.player = player
        tela.camada.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        if AVPictureInPictureController.isPictureInPictureSupported(), let p = AVPictureInPictureController(playerLayer: tela.camada) {
            p.canStartPictureInPictureAutomaticallyFromInline = true
            p.delegate = self
            pip = p
        }
        obsEstado = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.mudouEstado() }
        }
        obsTempo = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.passou(t.seconds) }
        }
        let nc = NotificationCenter.default
        notifs.append(nc.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { if (n.object as? AVPlayerItem) === self?.player.currentItem { self?.guardar(fim: true) } }
        })
        notifs.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.guardar() }
        })
        ligarTelaBloqueada()
        escada = calcularEscada()
        if UserDefaults.standard.object(forKey: "legendas") as? Bool ?? true, !video.legendas.isEmpty { escolherLegenda(0) }
        Task { await comecar(inicio) }
    }

    // ---------- qualidade ----------
    private func podeOriginal() -> Bool {
        let vc = (video.vcodec ?? "").lowercased(), ac = (video.acodec ?? "").lowercased(), f = (video.formato ?? "").lowercased()
        guard ac.isEmpty || ["aac", "mp3", "ac3", "eac3", "alac", "flac"].contains(ac) else { return false }
        guard ["mp4", "m4v", "mov"].contains(f) else { return false }
        switch vc {
        case "h264": return true
        case "hevc": return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
        case "av1": return VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
        default: return false
        }
    }

    private func calcularEscada() -> [String] {
        let qs = (estado?.cat?.qualidades ?? ["1080", "720", "480", "360"])
            .filter { (Int($0) ?? 0) <= max(360, video.altura ?? 1080) }
            .sorted { (Int($0) ?? 0) > (Int($1) ?? 0) }
        return (podeOriginal() ? ["original"] : []) + qs
    }

    private func escolherPelaBanda() async -> String {
        mensagem = "Medindo a conexão…"
        let kbps = await medirBanda()
        let taxa = (video.duracao ?? 0) > 0 ? (video.tamanho ?? 0) * 8 / 1000 / (video.duracao ?? 1) : .infinity
        return escada.first { $0 == "original" ? kbps > taxa * 1.6 : kbps >= (NECESSARIO[$0] ?? 0) } ?? escada.last ?? "480"
    }

    private func comecar(_ inicio: Double) async {
        var f = modo
        if f == "auto" { f = await escolherPelaBanda() }
        else if f == "original" && !escada.contains("original") {
            avisar("Este aparelho não toca o arquivo original deste vídeo: usando uma versão convertida.")
            f = escada.first { $0 != "original" } ?? "720"
        } else if !escada.contains(f) { f = escada.first { $0 != "original" } ?? f }
        guard !encerrado else { return }
        carregar(f, inicio)
    }

    /// Baixa um pedaço do arquivo por até 3 s e mede a velocidade (kbit/s), como a página faz.
    private func medirBanda() async -> Double {
        guard var r = Api.shared.pedido("/api/videos/\(video.id)/arquivo") else { return 0 }
        r.setValue("bytes=0-6291455", forHTTPHeaderField: "Range")
        let m = Medidor()
        let s = URLSession(configuration: .ephemeral, delegate: m, delegateQueue: .main)
        let t0 = Date()
        let tarefa = s.dataTask(with: r)
        tarefa.resume()
        while Date().timeIntervalSince(t0) < 3 && tarefa.state == .running { try? await Task.sleep(for: .milliseconds(100)) }
        tarefa.cancel(); s.invalidateAndCancel()
        return Double(m.bytes) * 8 / 1000 / max(0.3, Date().timeIntervalSince(t0))
    }

    private func carregar(_ f: String, _ inicio: Double) {
        trocando = true
        fonte = f
        esperas = []
        inicioCarga = Date()
        timerEspera?.cancel()
        mensagem = "Carregando…"
        let api = Api.shared
        // o token vai no endereço: vale também para o AirPlay (a Apple TV busca o vídeo sozinha, sem o cookie)
        let caminho = f == "original" ? "/api/videos/\(video.id)/arquivo" : "/api/videos/\(video.id)/hls/\(f)/index.m3u8"
        guard let url = api.url(caminho + "?t=" + api.token) else { return }
        var opcoes: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer " + api.token]]
        if let ck = HTTPCookieStorage.shared.cookies(for: url) { opcoes[AVURLAssetHTTPCookiesKey] = ck }
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: opcoes))
        item.externalMetadata = metadados()
        pulo = inicio > 1 ? inicio : nil
        obsItem = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in self?.mudouItem(it) }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        Task { try? await Task.sleep(for: .seconds(1.5)); trocando = false }
    }

    private func mudouItem(_ it: AVPlayerItem) {
        guard it === player.currentItem else { return }
        switch it.status {
        case .readyToPlay:
            if duracao <= 0, it.duration.seconds.isFinite { duracao = it.duration.seconds }
            if let p = pulo { pulo = nil; pular(para: p) }
        case .failed:
            if fonte == "original" {
                avisar("Este aparelho não toca o arquivo original: usando uma versão convertida.")
                descer(forcar: true)
            } else if !trocando {
                mensagem = "Não deu para tocar o vídeo. Tente outra qualidade."
            }
        default: break
        }
    }

    private func mudouEstado() {
        switch player.timeControlStatus {
        case .playing:
            mensagem = nil; tocando = true; esperando = false
            timerEspera?.cancel()
        case .paused:
            tocando = false; esperando = false
            timerEspera?.cancel()
            guardar()
        case .waitingToPlayAtSpecifiedRate:
            tocando = true; esperando = true
            if !pulando && player.reasonForWaitingToPlay != .noItemToPlay { inicioEspera() }
        @unknown default: break
        }
        atualizarTelaBloqueada()
    }

    /// Travou: com a qualidade automática, desce um degrau e continua do mesmo ponto.
    private func inicioEspera() {
        timerEspera?.cancel()
        let limite: Double = Date().timeIntervalSince(inicioCarga) < 20 ? 12 : 8
        timerEspera = Task { [weak self] in
            try? await Task.sleep(for: .seconds(limite))
            if !Task.isCancelled { self?.descer() }
        }
        esperas.append(Date())
        esperas = esperas.filter { Date().timeIntervalSince($0) < 90 }
        if esperas.count >= 3 && Date().timeIntervalSince(inicioCarga) > 15 { descer() }
    }

    func descer(forcar: Bool = false) {
        guard modo == "auto" || forcar, let i = escada.firstIndex(of: fonte), i + 1 < escada.count else { return }
        let prox = escada[i + 1]
        avisar("Conexão lenta: mudando para \(QUAL_NOMES[prox] ?? prox).")
        carregar(prox, tempo)
    }

    func escolherQualidade(_ q: String) {
        modo = q
        let pos = tempo
        Task {
            let f = q == "auto" ? await escolherPelaBanda() : q
            guard !encerrado else { return }
            carregar(f, pos)
        }
    }

    var nomeQualidade: String { (modo == "auto" ? "Auto · " : "") + (QUAL_NOMES[fonte] ?? (fonte.isEmpty ? "…" : fonte)) }

    // ---------- tempo, comandos ----------
    private func passou(_ t: Double) {
        guard t.isFinite, !pulando else { return }
        tempo = t
        if duracao <= 0, let d = player.currentItem?.duration.seconds, d.isFinite { duracao = d }
        if !cues.isEmpty {
            let txt = cues.filter { $0.ini <= t && t < $0.fim }.map(\.texto).joined(separator: "\n")
            if txt != textoLegenda { textoLegenda = txt }
        }
        if player.timeControlStatus == .playing && Date().timeIntervalSince(ultimoEnvio) > 10 { guardar() }
    }

    func alternar() { player.timeControlStatus == .paused ? player.play() : player.pause() }

    func pular(para t: Double) {
        let alvo = max(0, duracao > 0 ? min(t, duracao - 1) : t)
        pulando = true
        tempo = alvo
        player.seek(to: CMTime(seconds: alvo, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor in self?.pulando = false; self?.atualizarTelaBloqueada() }
        }
    }

    func andar(_ s: Double) { pular(para: tempo + s) }

    func alternarPip() {
        guard let p = pip else { return }
        p.isPictureInPictureActive ? p.stopPictureInPicture() : p.startPictureInPicture()
    }

    func avisar(_ m: String) {
        aviso = m
        Task { try? await Task.sleep(for: .seconds(4)); if aviso == m { aviso = nil } }
    }

    // ---------- legendas (WebVTT do servidor, desenhadas por cima do vídeo) ----------
    func escolherLegenda(_ n: Int) {
        legenda = n
        cues = []; textoLegenda = ""
        guard n >= 0, n < video.legendas.count, let r = Api.shared.pedido("/api/videos/\(video.id)/legendas/\(video.legendas[n].i).vtt") else { return }
        Task {
            guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else {
                avisar("Não deu para carregar a legenda."); return
            }
            let l = Reprodutor.lerVtt(String(decoding: d, as: UTF8.self))
            if legenda == n { cues = l }
        }
    }

    func nomeLegenda(_ n: Int) -> String {
        guard n >= 0, n < video.legendas.count else { return "Sem legenda" }
        let l = video.legendas[n]
        return l.nome ?? l.idioma ?? "Legenda \(n + 1)"
    }

    static func lerVtt(_ s: String) -> [Cue] {
        func segundos(_ t: String) -> Double? {
            let p = t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
            guard (2...3).contains(p.count) else { return nil }
            var s = 0.0
            for x in p { guard let v = Double(x) else { return nil }; s = s * 60 + v }
            return s
        }
        var r: [Cue] = []
        for bloco in s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n") {
            let linhas = bloco.components(separatedBy: "\n")
            guard let i = linhas.firstIndex(where: { $0.contains("-->") }) else { continue }
            let partes = linhas[i].components(separatedBy: "-->")
            guard partes.count == 2, let a = segundos(partes[0]),
                  let z = segundos(partes[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") else { continue }
            let texto = linhas[(i + 1)...].joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !texto.isEmpty { r.append(Cue(ini: a, fim: z, texto: texto)) }
        }
        return r.sorted { $0.ini < $1.ini }
    }

    // ---------- tela bloqueada e Central de Controle ----------
    private func metadados() -> [AVMetadataItem] {
        let t = AVMutableMetadataItem()
        t.identifier = .commonIdentifierTitle; t.value = video.titulo as NSString; t.extendedLanguageTag = "und"
        var l: [AVMetadataItem] = [t]
        if let img = Imagens.shared.guardada(video.id), let d = img.jpegData(compressionQuality: 0.8) {
            let a = AVMutableMetadataItem()
            a.identifier = .commonIdentifierArtwork; a.value = d as NSData; a.dataType = kCMMetadataBaseDataType_JPEG as String; a.extendedLanguageTag = "und"
            l.append(a)
        }
        return l
    }

    private func ligarTelaBloqueada() {
        let c = MPRemoteCommandCenter.shared()
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.preferredIntervals = [10]
        func ligar(_ cmd: MPRemoteCommand, _ f: @escaping (MPRemoteCommandEvent) -> Void) {
            cmd.isEnabled = true
            alvos.append((cmd, cmd.addTarget { e in MainActor.assumeIsolated { f(e) }; return .success }))
        }
        ligar(c.playCommand) { [weak self] _ in self?.player.play() }
        ligar(c.pauseCommand) { [weak self] _ in self?.player.pause() }
        ligar(c.togglePlayPauseCommand) { [weak self] _ in self?.alternar() }
        ligar(c.skipForwardCommand) { [weak self] _ in self?.andar(10) }
        ligar(c.skipBackwardCommand) { [weak self] _ in self?.andar(-10) }
        ligar(c.changePlaybackPositionCommand) { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { self?.pular(para: e.positionTime) }
        }
    }

    private func atualizarTelaBloqueada() {
        guard !encerrado else { return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: video.titulo,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: tempo,
            MPNowPlayingInfoPropertyPlaybackRate: player.timeControlStatus == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if duracao > 0 { i[MPMediaItemPropertyPlaybackDuration] = duracao }
        if let p = video.pasta, !p.isEmpty { i[MPMediaItemPropertyAlbumTitle] = p }
        if let img = Imagens.shared.guardada(video.id) { i[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }

    // ---------- posição e fim ----------
    func guardar(fim: Bool = false) {
        let pos = fim ? duracao : tempo
        guard pos >= 3 else { return }
        ultimoEnvio = Date()
        estado?.guardar(video, posicao: pos, duracao: duracao)
    }

    func encerrar() {
        guard !encerrado else { return }
        guardar()
        encerrado = true
        timerEspera?.cancel()
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        player.pause()
        if let o = obsTempo { player.removeTimeObserver(o) }
        obsTempo = nil; obsItem = nil; obsEstado = nil
        notifs.forEach(NotificationCenter.default.removeObserver)
        notifs = []
        for (cmd, alvo) in alvos { cmd.removeTarget(alvo) }
        alvos = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        player.replaceCurrentItem(with: nil)
    }
}

// ---------- miniatura (Picture in Picture) ----------
extension Reprodutor: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            pipAtivo = true
            // o vídeo segue na janelinha; o app volta para a biblioteca
            estado?.mostrarPlayer = false
        }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            pipAtivo = false
            // fechou a janelinha sem voltar para o player: acabou
            if estado?.mostrarPlayer == false { estado?.encerrarPlayer() }
        }
    }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        MainActor.assumeIsolated { avisar("Não deu para abrir a miniatura.") }
    }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler pronto: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated {
            estado?.mostrarPlayer = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pronto(true) }
        }
    }
}

final class Medidor: NSObject, URLSessionDataDelegate {
    var bytes = 0
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { bytes += data.count }
}
