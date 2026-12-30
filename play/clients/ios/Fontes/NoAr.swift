// Ao vivo › No Ar no app nativo: a imagem e o som de uma placa ligada no Umbrel, por WebRTC (go2rtc do servidor),
// com a mesma conexão, vigia e reconexão de play/server/public/app/noar.js (sem "adaptar", como no iPhone/iPad da web,
// e sem recorte das faixas: a imagem nunca muda de zoom sozinha).
// A imagem vai para um AVSampleBufferDisplayLayer (cada quadro do WebRTC vira um CMSampleBuffer), o que dá a
// miniatura (PiP), inclusive automática ao sair do app. O som sai por um "aparelho de áudio" próprio, só de saída:
// o padrão do WebRTC abre o microfone (modo de chamada de voz), pede permissão e piora o som.
import AVKit
import CoreAudio
import MediaPlayer
import Network
import SwiftUI
import WebRTC

/// A camada da imagem ao vivo (fica guardada na Transmissao, como a do player da biblioteca)
final class TelaImagem: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var camada: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

/// Há cabo de rede ligado neste aparelho? (Mac, ou iPad com adaptador.) Com cabo e Wi-Fi ao mesmo tempo, o WebRTC
/// escolhia o Wi-Fi, e cada pacote perdido no ar parava a imagem por até meio segundo.
@MainActor
final class CaboDeRede {
    static let shared = CaboDeRede()
    static let mudou = Notification.Name("caboDeRedeMudou")
    private(set) var ligado = false
    private let monitor = NWPathMonitor(requiredInterfaceType: .wiredEthernet)

    private init() {
        monitor.pathUpdateHandler = { [weak self] c in
            let tem = c.status == .satisfied
            Task { @MainActor in
                guard let self, self.ligado != tem else { return }
                self.ligado = tem
                NotificationCenter.default.post(name: Self.mudou, object: nil)
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}

@MainActor
final class Transmissao: NSObject, ObservableObject {
    @Published var fonte: FonteAr
    @Published var qualidades: [QualidadeAr]
    /// mensagem por cima da imagem (nil = tocando)
    @Published var mensagem: String? = "Conectando ao servidor…"
    @Published var tamanho: CGSize = .zero
    @Published var mudo = UserDefaults.standard.bool(forKey: "mudoAr") {
        didSet { UserDefaults.standard.set(mudo, forKey: "mudoAr"); aplicarSom() }
    }
    @Published var pipAtivo = false
    @Published var preencher = false
    @Published var aviso: String?

    weak var estado: Estado?
    let tela = TelaImagem()
    private(set) var pip: AVPictureInPictureController?
    private let desenhista: Desenhista
    private lazy var ponte = Ponte(dono: self)

    private var pc: RTCPeerConnection?
    private var trilhaVideo: RTCVideoTrack?
    private var trilhaSom: RTCAudioTrack?
    private var tentativas = 0
    private var fechado = false
    /// esta conexão deixou o Wi-Fi de fora (há cabo de rede)
    private var peloCabo = false
    /// o cabo está ligado, mas o servidor não respondeu por ele: usa qualquer rede até o cabo mudar
    private var caboFalhou = false
    private var timerRe: Task<Void, Never>?
    private var vigia: Task<Void, Never>?
    private var alvos: [(MPRemoteCommand, Any)] = []
    private var notifs: [NSObjectProtocol] = []
    /// pausa pela miniatura (ao vivo não pausa de verdade: só tira o som)
    nonisolated(unsafe) private var pausadoPip = false

    static let fabrica: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        // reserva de imagem no aparelho, como a web em casa (noar.js, RESERVA_CASA = 200 ms): os pacotes que chegam
        // atrasados pelo Wi-Fi (o iPad travava cerca de 1 vez a cada 30 s, por meio segundo) não viram imagem parada
        // e o tipo de cada rede dito pelo sistema: sem isso, o WebRTC toma o cabo de rede do Mac e do iPad por Wi-Fi
        RTCInitFieldTrialDictionary(["WebRTC-ForcePlayoutDelay": "min_ms:200,max_ms:500", kRTCFieldTrialUseNWPathMonitor: kRTCFieldTrialEnabledValue])
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory(), audioDevice: SaidaSom.shared)
    }()

    init(fonte: FonteAr, qualidades: [QualidadeAr], estado: Estado) {
        self.fonte = fonte
        self.qualidades = qualidades
        self.estado = estado
        desenhista = Desenhista(camada: tela.camada)
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        tela.backgroundColor = .black
        tela.camada.videoGravity = .resizeAspect
        desenhista.aoMudarTamanho = { [weak self] s in Task { @MainActor in self?.tamanho = s } }
        if AVPictureInPictureController.isPictureInPictureSupported() {
            let p = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: tela.camada, playbackDelegate: self))
            p.canStartPictureInPictureAutomaticallyFromInline = true
            p.requiresLinearPlayback = true
            p.delegate = self
            pip = p
        }
        // de volta ao app: a camada pode ter parado em segundo plano (sem a miniatura)
        notifs.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.desenhista.destravar() }
        })
        // o cabo foi tirado ou voltou: troca de rede sem aviso (a última imagem fica na tela enquanto reconecta)
        notifs.append(NotificationCenter.default.addObserver(forName: CaboDeRede.mudou, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.fechado else { return }
                self.caboFalhou = false
                if CaboDeRede.shared.ligado != self.peloCabo { self.timerRe?.cancel(); self.ligar(calado: true) }
            }
        })
        ligarTelaBloqueada()
        ligar()
    }

    // ---------- conexão ----------
    private func limpar() {
        timerRe?.cancel(); timerRe = nil
        vigia?.cancel(); vigia = nil
        trilhaVideo?.remove(desenhista); trilhaVideo = nil
        trilhaSom = nil
        if let p = pc { pc = nil; p.close() }
    }

    private func reconectar(_ motivo: String?) {
        guard !fechado else { return }
        limpar()
        tentativas += 1
        let espera = min(8.0, 0.6 * Double(tentativas))
        mensagem = motivo.map { "\($0)\nTentando de novo…" } ?? "Reconectando…"
        timerRe = Task { [weak self] in
            try? await Task.sleep(for: .seconds(espera))
            if !Task.isCancelled { self?.ligar() }
        }
    }

    func religar() { tentativas = 0; ligar() }

    private func ligar(calado: Bool = false) {
        guard !fechado else { return }
        limpar()
        if tentativas == 0 && !calado { mensagem = "Conectando ao servidor…" }
        let cfg = RTCConfiguration()
        cfg.sdpSemantics = .unifiedPlan
        cfg.bundlePolicy = .maxBundle
        cfg.iceServers = []
        let regras = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        // com cabo de rede, o Wi-Fi fica de fora; sem cabo (ou se por ele o servidor não responder), valem todas as redes
        peloCabo = CaboDeRede.shared.ligado && !caboFalhou
        let redes = RTCPeerConnectionFactoryOptions()
        redes.ignoreLoopbackNetworkAdapter = true
        redes.ignoreWiFiNetworkAdapter = peloCabo
        Transmissao.fabrica.setOptions(redes)
        guard let p = Transmissao.fabrica.peerConnection(with: cfg, constraints: regras, delegate: ponte) else { return reconectar("Não deu para abrir a conexão.") }
        pc = p
        let so = RTCRtpTransceiverInit()
        so.direction = .recvOnly
        if let tv = p.addTransceiver(of: .video, init: so), let v = tv.receiver.track as? RTCVideoTrack {
            v.add(desenhista); trilhaVideo = v
        }
        if let ta = p.addTransceiver(of: .audio, init: so) { trilhaSom = ta.receiver.track as? RTCAudioTrack }
        aplicarSom()
        let id = fonte.id
        Task { [weak self] in
            do {
                let oferta: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
                    p.offer(for: regras) { d, e in if let d { c.resume(returning: d) } else { c.resume(throwing: e ?? ErroApi(mensagem: "Sem oferta", status: 0)) } }
                }
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    p.setLocalDescription(oferta) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
                }
                // espera os endereços deste aparelho (sem "trickle"): no máximo 1,5 s
                for _ in 0..<15 where p.iceGatheringState != .complete { try? await Task.sleep(for: .milliseconds(100)) }
                guard let self, p === self.pc, let sdp = p.localDescription?.sdp else { return }
                let resposta = try await Api.shared.webrtcAr(id, sdp: sdp, nivel: 0)
                guard p === self.pc else { return }
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    p.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: resposta)) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
                }
                self.vigiar(p)
            } catch {
                guard let self, p === self.pc else { return }
                let st = (error as? ErroApi)?.status ?? 0
                if st == 401 { self.fechado = true; self.limpar(); self.mensagem = "Entre de novo no Calivix."; return }
                self.reconectar(st == 404 ? "Essa placa não está ligada no servidor agora." : ((error as? ErroApi)?.mensagem ?? "Sem conexão com o servidor."))
            }
        }
    }

    fileprivate func mudouConexao(_ p: RTCPeerConnection, _ s: RTCPeerConnectionState) {
        guard p === pc else { return }
        if s == .failed && peloCabo { caboFalhou = true; ligar(calado: true) } // tenta pelas outras redes, sem aviso
        else if s == .failed { reconectar("A conexão com o servidor caiu.") }
        else if s == .disconnected {
            timerRe?.cancel()
            timerRe = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, p === self.pc, p.connectionState != .connected else { return }
                self.reconectar("A conexão com o servidor caiu.")
            }
        }
    }

    // vigia: a imagem tem que andar (o ffmpeg do servidor pode ter parado, ou a placa ficou ocupada); a cada 30 s,
    // manda as medidas ao servidor (sem adaptar, como o iPhone/iPad na web)
    private func vigiar(_ p: RTCPeerConnection) {
        vigia?.cancel()
        vigia = Task { [weak self] in
            var ultimo = -1.0, parado = 0, nunca = 0
            var ant: Medida?, medidoEm = Date.distantPast
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self, p === self.pc else { return }
                let m = await Medida.de(p)
                guard p === self.pc else { return }
                if m.quadros > 0 && m.quadros != ultimo {
                    if ultimo <= 0 { self.tentativas = 0; self.mensagem = nil; self.atualizarTelaBloqueada() }
                    ultimo = m.quadros; parado = 0
                } else if ultimo > 0 {
                    parado += 1
                    if parado >= 2 { return self.reconectar("A imagem parou.") }
                    continue
                } else {
                    nunca += 1
                    // 3 s sem conexão pelo cabo: ele não chega ao servidor; tenta por todas as redes, sem aviso
                    if self.peloCabo && nunca >= 2 && ![.connected, .completed].contains(p.iceConnectionState) {
                        self.caboFalhou = true
                        return self.ligar(calado: true)
                    }
                    if nunca >= 8 { return self.reconectar("A placa não está mandando imagem (está sendo usada por outro app?).") }
                    continue
                }
                if let a = ant, Date().timeIntervalSince(medidoEm) > 30 {
                    medidoEm = Date()
                    Api.shared.medidasAr(self.fonte.id, m.relatorio(desde: a, fpsAlvo: self.fonte.modo?.fps ?? 30))
                }
                if ant == nil || Date().timeIntervalSince(medidoEm) < 2 { ant = m }
            }
        }
    }

    // ---------- som ----------
    private func aplicarSom() { trilhaSom?.isEnabled = !(mudo || pausadoPip) }
    var temSom: Bool { fonte.temSom && fonte.ajustes.som }

    func avisar(_ m: String) {
        aviso = m
        Task { try? await Task.sleep(for: .seconds(4)); if aviso == m { aviso = nil } }
    }

    func alternarPip() {
        guard let p = pip else { return }
        if p.isPictureInPictureActive { p.stopPictureInPicture() } else { p.startPictureInPicture() }
    }

    /// Nome e qualidade novos (vale para todos os aparelhos); com a qualidade mudada, reconecta
    func mudou(_ f: FonteAr) {
        let reconectar = f.ajustes != fonte.ajustes
        fonte = f
        atualizarTelaBloqueada()
        if reconectar { religar() }
    }

    // ---------- tela bloqueada ----------
    private func ligarTelaBloqueada() {
        let c = MPRemoteCommandCenter.shared()
        func ligar(_ cmd: MPRemoteCommand, _ f: @escaping () -> Void) {
            cmd.isEnabled = true
            alvos.append((cmd, cmd.addTarget { _ in MainActor.assumeIsolated { f() }; return .success }))
        }
        ligar(c.playCommand) { [weak self] in self?.mudo = false }
        ligar(c.pauseCommand) { [weak self] in self?.mudo = true }
        ligar(c.togglePlayPauseCommand) { [weak self] in self?.mudo.toggle() }
        for cmd in [c.skipForwardCommand, c.skipBackwardCommand, c.changePlaybackPositionCommand] { cmd.isEnabled = false }
        atualizarTelaBloqueada()
    }

    private func atualizarTelaBloqueada() {
        guard !fechado else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: fonte.nome,
            MPMediaItemPropertyArtist: "Calivix · No Ar",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
    }

    func encerrar() {
        guard !fechado else { return }
        fechado = true
        limpar()
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        desenhista.limpar()
        notifs.forEach(NotificationCenter.default.removeObserver)
        notifs = []
        for (cmd, alvo) in alvos { cmd.removeTarget(alvo) }
        alvos = []
        let c = MPRemoteCommandCenter.shared()
        for cmd in [c.skipForwardCommand, c.skipBackwardCommand, c.changePlaybackPositionCommand] { cmd.isEnabled = true }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

// ---------- miniatura (Picture in Picture) ----------
extension Transmissao: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated { pipAtivo = true; estado?.mostrarPlayer = false }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            pipAtivo = false
            if pausadoPip { pausadoPip = false; aplicarSom() }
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
    // ao vivo: sem começo nem fim; "pausar" na janelinha só tira o som
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        pausadoPip = !playing
        DispatchQueue.main.async { MainActor.assumeIsolated { self.aplicarSom(); c.invalidatePlaybackState() } }
    }
    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { pausadoPip }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize s: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval i: CMTime, completion: @escaping () -> Void) { completion() }
}

/// Avisos do WebRTC (chegam na linha dele) levados para a principal
final class Ponte: NSObject, RTCPeerConnectionDelegate {
    weak var dono: Transmissao?
    init(dono: Transmissao) { self.dono = dono }
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCPeerConnectionState) {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.dono?.mudouConexao(p, s) } }
    }
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCSignalingState) {}
    func peerConnection(_ p: RTCPeerConnection, didAdd s: RTCMediaStream) {}
    func peerConnection(_ p: RTCPeerConnection, didRemove s: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ p: RTCPeerConnection) {}
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCIceConnectionState) {}
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCIceGatheringState) {}
    func peerConnection(_ p: RTCPeerConnection, didGenerate c: RTCIceCandidate) {}
    func peerConnection(_ p: RTCPeerConnection, didRemove c: [RTCIceCandidate]) {}
    func peerConnection(_ p: RTCPeerConnection, didOpen d: RTCDataChannel) {}
}

/// Números do getStats() que o vigia e as medidas usam
struct Medida {
    var quadros = 0.0, recebidos = 0.0, perdidos = 0.0, fps = 0.0, pulados = 0.0, decodif = 0.0, largura = 0.0, altura = 0.0
    var congel = 0.0, congelS = 0.0, reservaS = 0.0, reservaN = 0.0, somFalho = 0.0, somTotal = 0.0
    var rtt: Double?

    static func de(_ p: RTCPeerConnection) async -> Medida {
        let r: RTCStatisticsReport = await withCheckedContinuation { c in p.statistics { c.resume(returning: $0) } }
        var m = Medida(), par: String?
        func n(_ v: [String: NSObject], _ k: String) -> Double { (v[k] as? NSNumber)?.doubleValue ?? 0 }
        for s in r.statistics.values {
            let v = s.values
            if s.type == "inbound-rtp", (v["kind"] as? String) == "video" {
                m.quadros = n(v, "framesDecoded"); m.recebidos = n(v, "packetsReceived"); m.perdidos = n(v, "packetsLost")
                m.fps = n(v, "framesPerSecond"); m.pulados = n(v, "framesDropped"); m.decodif = n(v, "totalDecodeTime")
                m.largura = n(v, "frameWidth"); m.altura = n(v, "frameHeight"); m.congel = n(v, "freezeCount")
                m.congelS = n(v, "totalFreezesDuration"); m.reservaS = n(v, "jitterBufferDelay"); m.reservaN = n(v, "jitterBufferEmittedCount")
            }
            if s.type == "inbound-rtp", (v["kind"] as? String) == "audio" { m.somFalho = n(v, "concealedSamples"); m.somTotal = n(v, "totalSamplesReceived") }
            if s.type == "transport", let id = v["selectedCandidatePairId"] as? String { par = id }
        }
        for s in r.statistics.values where s.type == "candidate-pair" {
            let v = s.values
            let certo = par.map { s.id == $0 } ?? ((v["nominated"] as? NSNumber)?.boolValue == true && (v["state"] as? String) == "succeeded")
            if certo, let t = v["currentRoundTripTime"] as? NSNumber { m.rtt = t.doubleValue }
        }
        return m
    }

    func relatorio(desde a: Medida, fpsAlvo: Double) -> [String: Any] {
        let dr = recebidos - a.recebidos, dp = max(0, perdidos - a.perdidos), dq = quadros - a.quadros
        var c: [String: Any] = [
            "nivel": 0, "largura": largura, "altura": altura, "fps": fps, "fpsAlvo": fpsAlvo,
            "perda": dr + dp > 0 ? dp / (dr + dp) : 0, "msQuadro": dq > 0 ? (decodif - a.decodif) * 1000 / dq : 0,
            "pulados": max(0, pulados - a.pulados), "congel": congel - a.congel, "congelMs": (congelS - a.congelS) * 1000,
            "motivo": "sem adaptar · app nativo",
        ]
        if let rtt { c["rtt"] = rtt }
        if reservaN > a.reservaN { c["reservaMs"] = (reservaS - a.reservaS) * 1000 / (reservaN - a.reservaN) }
        if somTotal > a.somTotal { c["somFalho"] = (somFalho - a.somFalho) / (somTotal - a.somTotal) }
        return c
    }
}

/// Recebe os quadros do WebRTC e os entrega à camada como CMSampleBuffer (mostrados na hora em que chegam)
final class Desenhista: NSObject, RTCVideoRenderer {
    let camada: AVSampleBufferDisplayLayer
    var aoMudarTamanho: ((CGSize) -> Void)?
    private var formato: CMVideoFormatDescription?
    private var pool: CVPixelBufferPool?
    private var poolTam = (0, 0)
    private var ultimoTam = CGSize.zero

    init(camada: AVSampleBufferDisplayLayer) { self.camada = camada }

    func setSize(_ s: CGSize) {}

    func renderFrame(_ q: RTCVideoFrame?) {
        guard let q, let pb = pixels(q) else { return }
        let s = CGSize(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        if s != ultimoTam { ultimoTam = s; aoMudarTamanho?(s) }
        if formato == nil || !CMVideoFormatDescriptionMatchesImageBuffer(formato!, imageBuffer: pb) {
            formato = nil
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &formato)
        }
        guard let formato else { return }
        var tempo = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var amostra: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: formato, sampleTiming: &tempo, sampleBufferOut: &amostra)
        guard let amostra else { return }
        if let a = CMSampleBufferGetSampleAttachmentsArray(amostra, createIfNecessary: true), CFArrayGetCount(a) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(a, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let r = camada.sampleBufferRenderer
        if r.status == .failed || r.requiresFlushToResumeDecoding { r.flush() }
        r.enqueue(amostra)
    }

    func destravar() {
        let r = camada.sampleBufferRenderer
        if r.status == .failed || r.requiresFlushToResumeDecoding { r.flush() }
    }
    func limpar() { camada.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil) }

    /// O quadro como CVPixelBuffer: direto quando o decodificador do aparelho (VideoToolbox) já entrega um; senão,
    /// copia o I420 para um NV12
    private func pixels(_ q: RTCVideoFrame) -> CVPixelBuffer? {
        if let b = q.buffer as? RTCCVPixelBuffer { return b.pixelBuffer }
        let i = q.buffer.toI420()
        let w = Int(i.width), h = Int(i.height)
        guard w > 0, h > 0 else { return nil }
        if pool == nil || poolTam != (w, h) {
            pool = nil; poolTam = (w, h)
            let at: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                     kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                                     kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
            CVPixelBufferPoolCreate(nil, nil, at as CFDictionary, &pool)
        }
        guard let pool else { return nil }
        var saida: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &saida)
        guard let pb = saida else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        if let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0) {
            let passo = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
            for l in 0..<h { memcpy(y + l * passo, i.dataY + l * Int(i.strideY), w) }
        }
        if let uv = CVPixelBufferGetBaseAddressOfPlane(pb, 1)?.assumingMemoryBound(to: UInt8.self) {
            let passo = CVPixelBufferGetBytesPerRowOfPlane(pb, 1)
            let cw = (w + 1) / 2, ch = (h + 1) / 2
            for l in 0..<ch {
                let u = i.dataU + l * Int(i.strideU), v = i.dataV + l * Int(i.strideV), d = uv + l * passo
                for c in 0..<cw { d[2 * c] = u[c]; d[2 * c + 1] = v[c] }
            }
        }
        return pb
    }
}

/// Saída de som do WebRTC só para tocar (RemoteIO, 48 kHz estéreo), no lugar do aparelho de chamada de voz padrão
final class SaidaSom: NSObject, RTCAudioDevice {
    static let shared = SaidaSom()
    private var unidade: AudioUnit?
    fileprivate var pegar: RTCAudioDeviceGetPlayoutDataBlock?
    private var delegado: RTCAudioDeviceDelegate?
    private var obs: NSObjectProtocol?

    var deviceInputSampleRate: Double { 48000 }
    var inputIOBufferDuration: TimeInterval { 0.01 }
    var inputNumberOfChannels: Int { 1 }
    var inputLatency: TimeInterval { 0 }
    var deviceOutputSampleRate: Double { 48000 }
    var outputIOBufferDuration: TimeInterval { AVAudioSession.sharedInstance().ioBufferDuration }
    var outputNumberOfChannels: Int { 2 }
    var outputLatency: TimeInterval { AVAudioSession.sharedInstance().outputLatency }
    private(set) var isInitialized = false
    private(set) var isPlayoutInitialized = false
    private(set) var isPlaying = false
    private(set) var isRecordingInitialized = false
    private(set) var isRecording = false

    func initialize(with d: RTCAudioDeviceDelegate) -> Bool {
        delegado = d
        pegar = d.getPlayoutData
        isInitialized = true
        // ligação, Siri, outro app: volta a tocar quando a interrupção acaba
        obs = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let t = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, t == AVAudioSession.InterruptionType.ended.rawValue,
                  self.isPlaying, let u = self.unidade else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            AudioOutputUnitStart(u)
        }
        return true
    }

    func terminateDevice() -> Bool {
        _ = stopPlayout()
        if let u = unidade { AudioUnitUninitialize(u); AudioComponentInstanceDispose(u) }
        unidade = nil
        isPlayoutInitialized = false
        isInitialized = false
        if let obs { NotificationCenter.default.removeObserver(obs) }
        obs = nil
        delegado = nil
        return true
    }

    func initializePlayout() -> Bool {
        if unidade == nil {
            var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_RemoteIO,
                                                 componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
            guard let comp = AudioComponentFindNext(nil, &desc) else { return false }
            var u: AudioUnit?
            guard AudioComponentInstanceNew(comp, &u) == noErr, let u else { return false }
            var fmt = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
                                                  mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                                  mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
            AudioUnitSetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, UInt32(MemoryLayout<AudioStreamBasicDescription>.size))
            var cb = AURenderCallbackStruct(inputProc: { ref, flags, ts, bus, quadros, dados in
                let eu = Unmanaged<SaidaSom>.fromOpaque(ref).takeUnretainedValue()
                guard let dados else { return noErr }
                if let pegar = eu.pegar { return pegar(flags, ts, Int(bus), quadros, dados) }
                for b in UnsafeMutableAudioBufferListPointer(dados) { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } }
                return noErr
            }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
            AudioUnitSetProperty(u, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size))
            guard AudioUnitInitialize(u) == noErr else { AudioComponentInstanceDispose(u); return false }
            unidade = u
        }
        isPlayoutInitialized = true
        return true
    }

    func startPlayout() -> Bool {
        guard let u = unidade else { return false }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard AudioOutputUnitStart(u) == noErr else { return false }
        isPlaying = true
        return true
    }

    func stopPlayout() -> Bool {
        if let u = unidade, isPlaying { AudioOutputUnitStop(u) }
        isPlaying = false
        return true
    }

    // sem microfone: o No Ar só recebe
    func initializeRecording() -> Bool { isRecordingInitialized = true; return true }
    func startRecording() -> Bool { isRecording = true; return true }
    func stopRecording() -> Bool { isRecording = false; return true }
}
