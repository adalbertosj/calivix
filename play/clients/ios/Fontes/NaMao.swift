// Ao vivo › Na Mão no app nativo: a imagem e o som de uma placa de captura USB ligada no próprio iPad
// (como desenharNaMao() em play/server/public/app/aovivo.js). O iPadOS vê a placa como uma câmera externa (UVC) e
// uma entrada de som USB (UAC). A imagem vai direto para a tela, sem passar pelo servidor, com o menor atraso
// possível: cada quadro da placa entra num AVSampleBufferDisplayLayer (o mesmo do No Ar), o que dá a miniatura (PiP).
// O som da placa sai pelo alto-falante (ou AirPlay/fones) por um AVAudioEngine ligado direto na entrada USB.
// Os nomes dados às placas e a resolução escolhida ficam só neste aparelho. O iPhone não aceita placa de captura.
import AVKit
import MediaPlayer
import SwiftUI
import ControleRemoto

/// Uma resolução que a placa entrega de verdade
struct ModoPlaca: Hashable, Codable {
    let w: Int32, h: Int32, fps: Double
    var nome: String { "\(w)×\(h) · \(Int(fps.rounded())) fps" }
}

enum PlacasLocais {
    /// Só o iPad (iPadOS 17 ou mais novo) e o Mac aceitam câmera externa
    static var disponivel: Bool { [.pad, .mac].contains(UIDevice.current.userInterfaceIdiom) }
    static var ehMac: Bool { UIDevice.current.userInterfaceIdiom == .mac }
    static var aparelho: String { ehMac ? "Mac" : "iPad" }

    static func lista() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
    }

    // nomes dados por você (só neste aparelho), pelo id do sistema e, de reserva, pelo nome de fábrica
    static func nome(_ d: AVCaptureDevice) -> String {
        let n = UserDefaults.standard.dictionary(forKey: "namao.nomes") as? [String: String] ?? [:]
        return n[d.uniqueID] ?? n["rotulo:" + d.localizedName] ?? d.localizedName
    }
    static func renomear(_ d: AVCaptureDevice, _ nome: String) {
        var n = UserDefaults.standard.dictionary(forKey: "namao.nomes") as? [String: String] ?? [:]
        let limpo = nome.trimmingCharacters(in: .whitespaces)
        if limpo.isEmpty || limpo == d.localizedName { n[d.uniqueID] = nil; n["rotulo:" + d.localizedName] = nil }
        else { n[d.uniqueID] = limpo; n["rotulo:" + d.localizedName] = limpo }
        UserDefaults.standard.set(n, forKey: "namao.nomes")
    }

    /// As resoluções e quadros por segundo que a placa informa (maior primeiro)
    static func modos(_ d: AVCaptureDevice) -> [ModoPlaca] {
        var l: [ModoPlaca] = []
        for f in d.formats {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            for r in f.videoSupportedFrameRateRanges {
                let padrao = [60.0, 50, 30, 25, 24].filter { $0 >= r.minFrameRate - 0.5 && $0 <= r.maxFrameRate + 0.5 }
                for fps in padrao + [r.maxFrameRate] {
                    let m = ModoPlaca(w: dim.width, h: dim.height, fps: min(fps, r.maxFrameRate))
                    if !l.contains(where: { $0.w == m.w && $0.h == m.h && abs($0.fps - m.fps) < 0.6 }) { l.append(m) }
                }
            }
        }
        return l.sorted { (Int($0.w) * Int($0.h), $0.fps) > (Int($1.w) * Int($1.h), $1.fps) }
    }

    static func modoGuardado(_ d: AVCaptureDevice) -> ModoPlaca? {
        guard let dados = UserDefaults.standard.data(forKey: "namao.modo." + d.uniqueID) else { return nil }
        return try? JSONDecoder().decode(ModoPlaca.self, from: dados)
    }
    static func guardar(_ m: ModoPlaca, _ d: AVCaptureDevice) {
        if let dados = try? JSONEncoder().encode(m) { UserDefaults.standard.set(dados, forKey: "namao.modo." + d.uniqueID) }
    }
    /// sem escolha guardada: a maior resolução, no maior número de quadros
    static func modoPadrao(_ d: AVCaptureDevice) -> ModoPlaca? {
        let l = modos(d)
        if let g = modoGuardado(d), l.contains(g) { return g }
        return l.first
    }
}

/// Uma placa ligada no iPad, aberta na tela (fica viva na miniatura, como a Transmissao do No Ar)
@MainActor
final class Captura: NSObject, ObservableObject {
    let placa: AVCaptureDevice
    @Published var nome: String
    @Published var modo: ModoPlaca?
    @Published var mensagem: String? = "Abrindo a placa de captura…"
    @Published var tamanho: CGSize = .zero
    @Published var mudo = UserDefaults.standard.bool(forKey: "mudoMao") {
        didSet { UserDefaults.standard.set(mudo, forKey: "mudoMao"); aplicarSom() }
    }
    @Published var temSom = false
    @Published var pipAtivo = false
    @Published var preencher = false
    @Published var aviso: String?

    weak var estado: Estado?
    let tela = TelaImagem()
    private(set) var pip: AVPictureInPictureController?
    nonisolated(unsafe) private let sessao = AVCaptureSession()
    private let fila = DispatchQueue(label: "calivix.namao")
    private let receptor: Receptor
    private let motor = AVAudioEngine()
    private var notifs: [NSObjectProtocol] = []
    private var alvos: [(MPRemoteCommand, Any)] = []
    private var fechado = false
    nonisolated(unsafe) private var pausadoPip = false

    init(placa: AVCaptureDevice, estado: Estado) {
        self.placa = placa
        self.nome = PlacasLocais.nome(placa)
        self.modo = PlacasLocais.modoPadrao(placa)
        self.estado = estado
        receptor = Receptor(camada: tela.camada)
        super.init()
        receptor.aoMudarTamanho = { [weak self] s in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tamanho = s } } }
        tela.backgroundColor = .black
        tela.camada.videoGravity = .resizeAspect
        if AVPictureInPictureController.isPictureInPictureSupported() {
            let p = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: tela.camada, playbackDelegate: self))
            p.canStartPictureInPictureAutomaticallyFromInline = true
            p.requiresLinearPlayback = true
            p.delegate = self
            pip = p
        }
        let nc = NotificationCenter.default
        notifs.append(nc.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, (n.object as? AVCaptureDevice)?.uniqueID == self.placa.uniqueID else { return }
                self.mensagem = "A placa de captura foi desconectada.\nLigue-a de novo no USB-C."
            }
        })
        notifs.append(nc.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, (n.object as? AVCaptureDevice)?.uniqueID == self.placa.uniqueID else { return }
                self.mensagem = "Abrindo a placa de captura…"; self.ligar()
            }
        })
        notifs.append(nc.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: sessao, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, !self.pipAtivo else { return }
                let r = (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap(AVCaptureSession.InterruptionReason.init)
                self.mensagem = r == .videoDeviceInUseByAnotherClient ? "A placa está sendo usada por outro app. Feche-o e volte aqui." : "Imagem pausada pelo \(PlacasLocais.ehMac ? "macOS" : "iPadOS")."
            }
        })
        notifs.append(nc.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: sessao, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mensagem = nil; self?.receptor.destravar() }
        })
        notifs.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: sessao, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ligar() }
        })
        notifs.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.receptor.destravar() }
        })
        // som: a entrada USB pode aparecer depois da imagem
        notifs.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.temSom == false { self?.ligarSom() } }
        })
        ligarTelaBloqueada()
        ligar()
    }

    // ---------- imagem ----------
    func ligar() {
        guard !fechado else { return }
        let s = sessao, p = placa, m = modo, r = receptor
        fila.async {
            s.beginConfiguration()
            s.automaticallyConfiguresApplicationAudioSession = false
            s.sessionPreset = .inputPriority
            #if !targetEnvironment(macCatalyst)
            if s.isMultitaskingCameraAccessSupported { s.isMultitaskingCameraAccessEnabled = true }
            #endif
            s.inputs.forEach(s.removeInput)
            s.outputs.forEach(s.removeOutput)
            var erro: String?
            do {
                let entrada = try AVCaptureDeviceInput(device: p)
                if s.canAddInput(entrada) { s.addInput(entrada) } else { erro = "Não deu para abrir a placa de captura." }
                let saida = AVCaptureVideoDataOutput()
                saida.alwaysDiscardsLateVideoFrames = true
                saida.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
                saida.setSampleBufferDelegate(r, queue: r.fila)
                if s.canAddOutput(saida) { s.addOutput(saida) }
                if let m { Captura.aplicar(m, em: p) }
            } catch {
                erro = (error as NSError).code == AVError.applicationIsNotAuthorizedToUseDevice.rawValue
                    ? "Sem permissão para usar a placa de captura. Libere em Ajustes › Calivix › Câmera."
                    : "Não deu para abrir a placa: \(error.localizedDescription)"
            }
            s.commitConfiguration()
            if erro == nil && !s.isRunning { s.startRunning() }
            let e = erro
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.fechado else { return }
                    self.mensagem = e
                    if e == nil { self.ligarSom() }
                }
            }
        }
    }

    /// Resolução e quadros por segundo na própria placa (sem o iPad redimensionar)
    nonisolated static func aplicar(_ m: ModoPlaca, em p: AVCaptureDevice) {
        let cabe: (AVFrameRateRange) -> Bool = { m.fps <= $0.maxFrameRate + 0.5 && m.fps >= $0.minFrameRate - 0.5 }
        let candidatos = p.formats.filter {
            let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return d.width == m.w && d.height == m.h && $0.videoSupportedFrameRateRanges.contains(where: cabe)
        }
        // de preferência o formato que já vem em YUV 4:2:0 (sem conversão)
        let f = candidatos.first { CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange } ?? candidatos.first
        guard let f, (try? p.lockForConfiguration()) != nil else { return }
        p.activeFormat = f
        if let r = f.videoSupportedFrameRateRanges.first(where: cabe) {
            let dur = abs(m.fps - r.maxFrameRate) < 0.6 ? r.minFrameDuration : CMTime(value: 1000, timescale: CMTimeScale((m.fps * 1000).rounded()))
            p.activeVideoMinFrameDuration = dur
            p.activeVideoMaxFrameDuration = dur
        }
        p.unlockForConfiguration()
    }

    func escolher(_ m: ModoPlaca) {
        modo = m
        PlacasLocais.guardar(m, placa)
        let p = placa, s = sessao
        fila.async { s.beginConfiguration(); Captura.aplicar(m, em: p); s.commitConfiguration() }
    }

    // ---------- som ----------
    /// A entrada de som USB da placa (nome parecido com o da imagem; senão, a primeira USB)
    private func entradaDaPlaca() -> AVAudioSessionPortDescription? {
        let usb = (AVAudioSession.sharedInstance().availableInputs ?? []).filter { $0.portType == .usbAudio }
        let primeira = placa.localizedName.split(whereSeparator: { $0 == " " || $0 == "(" }).first.map(String.init)?.lowercased() ?? ""
        return usb.first { !primeira.isEmpty && $0.portName.lowercased().hasPrefix(primeira) } ?? usb.first
    }

    private func ligarSom() {
        guard !fechado, !motor.isRunning else { return }
        switch AVAudioApplication.shared.recordPermission {
        case .granted: break
        case .undetermined:
            AVAudioApplication.requestRecordPermission { ok in
                if ok { DispatchQueue.main.async { MainActor.assumeIsolated { self.ligarSom() } } }
            }
            return
        default: return
        }
        let a = AVAudioSession.sharedInstance()
        do {
            // a categoria de gravação é que deixa ver as entradas USB
            try a.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay])
            try a.setActive(true)
            // nunca ouvir o microfone do próprio iPad (faria eco): só a entrada USB da placa
            guard let entrada = entradaDaPlaca() else { temSom = false; return }
            try a.setPreferredInput(entrada)
            try? a.setPreferredIOBufferDuration(0.005)
            let e = motor.inputNode
            let formato = e.inputFormat(forBus: 0)
            guard formato.channelCount > 0, formato.sampleRate > 0 else { temSom = false; return }
            motor.connect(e, to: motor.mainMixerNode, format: formato)
            motor.prepare()
            try motor.start()
            temSom = true
            aplicarSom()
        } catch {
            temSom = false
        }
    }

    private func aplicarSom() { motor.mainMixerNode.outputVolume = (mudo || pausadoPip) ? 0 : 1 }

    func avisar(_ m: String) {
        aviso = m
        Task { try? await Task.sleep(for: .seconds(4)); if aviso == m { aviso = nil } }
    }

    func alternarPip() {
        guard let p = pip else { return }
        if p.isPictureInPictureActive { p.stopPictureInPicture() } else { p.startPictureInPicture() }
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
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: nome,
            MPMediaItemPropertyArtist: "Calivix · Na Mão",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
    }

    func encerrar() {
        guard !fechado else { return }
        fechado = true
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        let s = sessao
        fila.async { s.stopRunning(); s.inputs.forEach(s.removeInput); s.outputs.forEach(s.removeOutput) }
        motor.stop()
        motor.reset()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        receptor.limpar()
        notifs.forEach(NotificationCenter.default.removeObserver)
        notifs = []
        for (cmd, alvo) in alvos { cmd.removeTarget(alvo) }
        alvos = []
        let c = MPRemoteCommandCenter.shared()
        for cmd in [c.skipForwardCommand, c.skipBackwardCommand, c.changePlaybackPositionCommand] { cmd.isEnabled = true }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

/// Recebe os quadros da placa (na linha da captura) e põe na camada para aparecerem na hora
final class Receptor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let fila = DispatchQueue(label: "calivix.namao.quadros", qos: .userInteractive)
    private let camada: AVSampleBufferDisplayLayer
    var aoMudarTamanho: ((CGSize) -> Void)?
    private var ultimo = CGSize.zero

    init(camada: AVSampleBufferDisplayLayer) { self.camada = camada }

    func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
        if let anexos = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(anexos) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(anexos, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        let r = camada.sampleBufferRenderer
        if r.status == .failed { r.flush() }
        r.enqueue(sb)
        if let f = CMSampleBufferGetFormatDescription(sb) {
            let d = CMVideoFormatDescriptionGetDimensions(f)
            let s = CGSize(width: Int(d.width), height: Int(d.height))
            if s != ultimo { ultimo = s; aoMudarTamanho?(s) }
        }
    }

    /// De volta ao app: a camada pode ter parado em segundo plano
    func destravar() { fila.async { [camada] in if camada.sampleBufferRenderer.status == .failed { camada.sampleBufferRenderer.flush() } } }
    func limpar() { fila.async { [camada] in camada.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil) } }
}

// ---------- miniatura (Picture in Picture) ----------
extension Captura: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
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

// ---------- lista das placas ligadas no iPad ----------
struct AbaNaMao: View {
    @EnvironmentObject var estado: Estado
    @State private var placas: [AVCaptureDevice] = []
    @State private var permissao = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var renomear: AVCaptureDevice?
    @State private var novoNome = ""
    @State private var versao = 0 // redesenha depois de renomear ou trocar a resolução

    var body: some View {
        VStack(spacing: 12) {
            switch permissao {
            case .notDetermined:
                VStack(spacing: 14) {
                    Text("Ligue a placa de captura no USB\(PlacasLocais.ehMac ? "" : "-C") do \(PlacasLocais.aparelho) para ver e ouvir a fonte ligada a ela (videogame, câmera, outro computador…).")
                        .multilineTextAlignment(.center)
                    Text("O \(PlacasLocais.aparelho) vai pedir permissão para usar a câmera e o microfone: é assim que ele chama a placa de captura.")
                        .font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                    Button("Procurar placa de captura") {
                        Task {
                            _ = await AVCaptureDevice.requestAccess(for: .video)
                            _ = await AVAudioApplication.requestRecordPermission()
                            atualizar()
                        }
                    }
                    .botaoSistema(principal: true)
                }
                .padding(.vertical, 30).padding(.horizontal, 20)
            case .denied, .restricted:
                #if targetEnvironment(macCatalyst)
                Vazio(texto: "Sem permissão para usar a placa de captura.", detalhe: "Libere o Calivix em Ajustes do Sistema › Privacidade e Segurança › Câmera e Microfone.")
                Button("Abrir os Ajustes do Sistema") { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { UIApplication.shared.open(u) } }
                    .botaoSistema(principal: false)
                #else
                Vazio(texto: "Sem permissão para usar a placa de captura.", detalhe: "Libere em Ajustes › Calivix › Câmera e Microfone.")
                Button("Abrir os Ajustes") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .buttonStyle(.bordered)
                #endif
            default:
                if placas.isEmpty {
                    Vazio(texto: "Nenhuma placa de captura encontrada.", detalhe: "Ligue a placa no USB\(PlacasLocais.ehMac ? "" : "-C") do \(PlacasLocais.aparelho): ela aparece aqui sozinha.")
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14, alignment: .top)], spacing: 18) {
                        ForEach(placas, id: \.uniqueID) { p in cartao(p) }
                    }
                    .id(versao)
                    Text("A imagem vai direto da placa para a tela, sem passar pelo servidor. Os nomes e a resolução ficam só neste aparelho.")
                        .font(.footnote).foregroundStyle(Cor.fraco).multilineTextAlignment(.center)
                }
            }
        }
        .onAppear { atualizar() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in atualizar() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in atualizar() }
        .alert("Nome da placa", isPresented: Binding(get: { renomear != nil }, set: { if !$0 { renomear = nil } })) {
            TextField(renomear?.localizedName ?? "Nome", text: $novoNome)
            Button("Cancelar", role: .cancel) {}
            Button("Usar o de fábrica") { if let p = renomear { PlacasLocais.renomear(p, ""); versao += 1 } }
            Button("Salvar") { if let p = renomear { PlacasLocais.renomear(p, novoNome); versao += 1 } }
        } message: { Text("O nome fica só neste aparelho. Nome de fábrica: \(renomear?.localizedName ?? "")") }
    }

    private func atualizar() {
        permissao = AVCaptureDevice.authorizationStatus(for: .video)
        placas = permissao == .authorized ? PlacasLocais.lista() : []
    }

    private func cartao(_ p: AVCaptureDevice) -> some View {
        let modo = PlacasLocais.modoPadrao(p)
        let aberta = estado.naMao?.placa.uniqueID == p.uniqueID
        return VStack(alignment: .leading, spacing: 6) {
            Color.black.opacity(0.35).aspectRatio(16 / 9, contentMode: .fit)
                .overlay { Image(systemName: "cable.connector.horizontal").font(.largeTitle).foregroundStyle(Cor.linha) }
                .overlay(alignment: .topLeading) {
                    Text(aberta ? "ABERTA" : "USB-C").font(.caption2.weight(.bold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(aberta ? Color.red : Color.gray, in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(.white).padding(8)
                }
                .overlay {
                    Image(systemName: "play.fill").font(.title2).foregroundStyle(.white)
                        .frame(width: 52, height: 52).background(.black.opacity(0.45), in: Circle())
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    Menu {
                        Button { novoNome = PlacasLocais.nome(p); renomear = p } label: { Label("Renomear", systemImage: "pencil") }
                        Menu {
                            ForEach(PlacasLocais.modos(p), id: \.self) { m in
                                Button { PlacasLocais.guardar(m, p); versao += 1 } label: {
                                    if m == modo { Label(m.nome, systemImage: "checkmark") } else { Text(m.nome) }
                                }
                            }
                        } label: { Label("Resolução", systemImage: "slider.horizontal.3") }
                    } label: {
                        Image(systemName: "ellipsis").font(.body.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 34, height: 30).background(.black.opacity(0.55), in: Capsule()).padding(6)
                    }
                }
            Text(PlacasLocais.nome(p)).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(modo.map { "Na Mão · \($0.nome)" } ?? "Na Mão · resolução automática").font(.caption).foregroundStyle(Cor.fraco).lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { estado.abrirNaMao(p) }
    }
}

// ---------- tela ao vivo (Na Mão) ----------
struct TelaNaMao: View {
    @EnvironmentObject var estado: Estado
    @ObservedObject var c: Captura
    @State private var visiveis = true
    @State private var esconder: Task<Void, Never>?
    @ObservedObject private var flutuante = Flutuante.shared
    @State private var controle = false
    /// Mac: o controle ao lado da imagem, como no No Ar
    @State private var expandido = false
    @AppStorage("larguraControle") private var largura = LarguraControle.padrao
    private let divide = LarguraControle.divideATela
    private var embutido: Bool { divide && controle && !flutuante.ativo }
    @StateObject private var botoes: BotoesNaTela

    init(c: Captura) {
        self.c = c
        // o controle padrão desta placa fica na chave "local:<nome>" (como na web)
        _botoes = StateObject(wrappedValue: BotoesNaTela(placa: "local:" + c.nome))
    }

    var body: some View {
        GeometryReader { g in
            let d = Divisao(g, imagem: c.tamanho, dividido: embutido, largura: largura)
            ZStack {
                Color.black.ignoresSafeArea()
                CamadaCaptura(c: c).noLugar(d.imagem)
                Color.clear.contentShape(Rectangle())
                    .aoTocarNoVideo(visiveis: visiveis, ocultar: ocultar, acordar: acordar)
                    .gesture(MagnifyGesture().onEnded { g in withAnimation { c.preencher = g.magnification > 1 } })
                    .noLugar(d.imagem)
                // o mouse (Mac, e iPad com mouse ou trackpad) vale direto na tela da TV, com o controle aberto ou fechado
                if !expandido && !flutuante.ativo {
                    CamadaMouse(imagem: c.tamanho, preencher: !embutido && c.preencher, aoMexer: acordar,
                                aoDedo: { visiveis ? ocultar() : acordar() }, aoPinca: { v in withAnimation { c.preencher = v } })
                        .noLugar(embutido ? d.botoes : d.imagem)
                }
                ZStack {
                    if let m = c.mensagem {
                        VStack(spacing: 12) { ProgressView().controlSize(.large).tint(.white); Text(m).font(.subheadline).multilineTextAlignment(.center) }
                            .padding(18).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14)).padding(embutido ? 8 : 30)
                    }
                    if visiveis && !flutuante.ativo { controles.transition(.opacity) }
                    if let a = c.aviso {
                        VStack { Text(a).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Cor.cartao2, in: Capsule()).padding(.top, 70); Spacer() }
                    }
                }
                .noLugar(d.botoes)
                if embutido {
                    let r = expandido ? d.tudo : d.controle
                    TelaControleRemoto(servidor: estado.api.servidor, token: estado.api.token,
                                       painel: PainelControle(expandido: expandido, expandir: { expandido.toggle() }, fechar: { controle = false }))
                        .environment(\.verticalSizeClass, r.height < 430 ? .compact : .regular)
                        .noLugar(r)
                        .transition(.move(edge: d.deitado ? .trailing : .bottom))
                    if !expandido && d.deitado { PuxadorControle(largura: $largura, total: g.size.width).noLugar(d.puxador) }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: controle)
            .animation(.easeInOut(duration: 0.25), value: expandido)
        }
        .ignoresSafeArea(.keyboard)
        .janelaFlutuante(flutuante)
        .foregroundStyle(.white)
        .animation(.easeOut(duration: 0.2), value: visiveis)
        .statusBarHidden(!visiveis && !embutido)
        .persistentSystemOverlays(.hidden)
        .onAppear { acordar() }
        .onChange(of: embutido) { _, v in estado.controleAberto = v }
        .onDisappear { estado.controleAberto = false }
        .onChange(of: c.mensagem) { _, m in if m == nil { acordar() } else { esconder?.cancel(); visiveis = true } }
        // teclado do iPad e do Mac: vai para o aparelho mesmo com o controle fechado
        .tecladoNoAparelho(painelAberto: divide ? embutido : controle, servidor: estado.api.servidor, token: estado.api.token, seguirNoAr: false)
        .sheet(isPresented: Binding(get: { controle && !divide }, set: { if !$0 { controle = false } })) {
            TelaControleRemoto(servidor: estado.api.servidor, token: estado.api.token, daImagem: true)
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }

    private var detalhe: String {
        guard c.tamanho.width > 0 else { return "Na Mão" }
        let fps = c.modo.map { " · \(Int($0.fps.rounded())) fps" } ?? ""
        return "Na Mão · \(Int(c.tamanho.width))×\(Int(c.tamanho.height))\(fps)"
    }

    private var controles: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { estado.fecharPlayer() } label: { BotaoImagem(icone: "chevron.left") }
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.nome).font(.headline).lineLimit(1)
                    Text(detalhe).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                BotaoMiniatura(temPip: c.pip != nil) { c.alternarPip() }
            }
            if !controle && c.mensagem == nil {
                CamadaBotoes(b: botoes) { acordar() }.padding(.vertical, 8)
            } else {
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if c.temSom {
                    Button { c.mudo.toggle(); acordar() } label: { Pilula(icone: c.mudo ? "speaker.slash.fill" : "speaker.wave.2.fill", texto: c.mudo ? "Sem som" : "Som") }
                }
                Menu {
                    ForEach(PlacasLocais.modos(c.placa), id: \.self) { m in
                        Button { c.escolher(m) } label: {
                            if m == c.modo { Label(m.nome, systemImage: "checkmark") } else { Text(m.nome) }
                        }
                    }
                } label: { Pilula(icone: "slider.horizontal.3", texto: "Resolução") }
                if !embutido { Button { expandido = false; controle = true } label: { Pilula(icone: "appletvremote.gen4.fill", texto: "Controle") } }
                Spacer(minLength: 0)
                BotaoTelaCheia { acordar() }
                Button { withAnimation { c.preencher.toggle() }; acordar() } label: {
                    BotaoImagem(icone: IconePreencher.nome(c.preencher))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background { Degrades() }
    }

    private func acordar() {
        visiveis = true
        esconder?.cancel()
        Task { await botoes.buscar() }
        esconder = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && c.mensagem == nil && (!controle || divide) { visiveis = false }
        }
    }
    private func ocultar() { esconder?.cancel(); if c.mensagem == nil { visiveis = false } }
}

struct CamadaCaptura: UIViewRepresentable {
    @ObservedObject var c: Captura
    func makeUIView(context: Context) -> TelaImagem { c.tela }
    func updateUIView(_ v: TelaImagem, context: Context) { v.camada.videoGravity = c.preencher ? .resizeAspectFill : .resizeAspect }
    static func dismantleUIView(_ v: TelaImagem, coordinator: ()) { v.removeFromSuperview() }
}
