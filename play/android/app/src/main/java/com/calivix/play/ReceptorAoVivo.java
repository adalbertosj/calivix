package com.calivix.play;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.Surface;

import org.json.JSONArray;
import org.json.JSONObject;
import org.webrtc.AudioTrack;
import org.webrtc.AudioTrackSink;
import org.webrtc.DefaultVideoDecoderFactory;
import org.webrtc.EglBase;
import org.webrtc.EglRenderer;
import org.webrtc.GlRectDrawer;
import org.webrtc.MediaConstraints;
import org.webrtc.MediaStreamTrack;
import org.webrtc.PeerConnection;
import org.webrtc.PeerConnectionFactory;
import org.webrtc.RTCStats;
import org.webrtc.RTCStatsReport;
import org.webrtc.RtpTransceiver;
import org.webrtc.SdpObserver;
import org.webrtc.SessionDescription;
import org.webrtc.SoftwareVideoEncoderFactory;
import org.webrtc.VideoFrame;
import org.webrtc.VideoSink;
import org.webrtc.VideoTrack;
import org.webrtc.audio.JavaAudioDeviceModule;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * 2.0.34: Ao vivo › No Ar na box por WebRTC NATIVO. Antes a imagem passava por uma página da web (noar.html) desenhada
 * numa tela invisível de 1920×1080 e só depois ia para o Projetor: a box decodificava 30 quadros por segundo, mas
 * mostrava bem menos. Agora o decodificador da box entrega cada quadro direto na entrada do Projetor, que continua
 * copiando para a tela do carro e para os monitores da saída HDMI, como antes.
 * A conexão, a qualidade automática pela rede (níveis), o vigia e as medidas são os de noar.js (modo "adaptar").
 */
final class ReceptorAoVivo {
    private static final String TAG = "PlayReceptor";

    interface Ouvinte {
        /** Recado por cima da imagem (null = a imagem está chegando). */
        void estado(String m);
        /** Tamanho da imagem que chega. */
        void tamanho(int w, int h);
        /** A sessão do Calivix acabou (entrar de novo). */
        void sair();
    }

    // ---------- fábrica (uma por processo) ----------
    private static PeerConnectionFactory fabrica;
    private static EglBase egl;
    private static JavaAudioDeviceModule som;

    /** Prepara o WebRTC. Devolve false se a biblioteca não carregar nesta box (aí o No Ar usa a página, como antes). */
    static synchronized boolean preparar(Context c) {
        if (fabrica != null) return true;
        try {
            PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions.builder(c.getApplicationContext())
                // reserva de imagem na box: os pacotes da rede do celular chegam em rajadas (noar.js guardava 300 ms);
                // 2.0.41: 1 s de reserva (era 0,3 s), como um vídeo guardado: os buracos de até 1 s da rede do celular não
                // viram mais trancos; o WebRTC aumenta sozinho até 2 s quando a rede fica mais irregular.
                // 2.0.41 (2): 2 s não bastaram (o go2rtc não reenvia o que se perde: cada perda para a imagem com ou sem
                // reserva). O Estável (HLS) volta a ser o modo de assistir e o Ao vivo fica para o controle: reserva
                // curta (0,3 s, até 1 s), para a TV responder logo aos botões
                // 2.0.41 (3): 0,1 s (até 1 s): os 0,3 s eram a maior parte da demora dos botões na box, e sem reenvio do
                // go2rtc a reserva maior não evitava os congelamentos por perda
                .setFieldTrials("WebRTC-ForcePlayoutDelay/min_ms:100,max_ms:1000/")
                .createInitializationOptions());
            egl = EglBase.create();
            som = JavaAudioDeviceModule.builder(c.getApplicationContext())
                .setUseHardwareAcousticEchoCanceler(false)
                .setUseHardwareNoiseSuppressor(false)
                .setUseStereoOutput(true)
                // som de filme (volume de mídia), não de chamada de voz
                .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
                .createAudioDeviceModule();
            fabrica = PeerConnectionFactory.builder()
                .setAudioDeviceModule(som)
                .setVideoDecoderFactory(new DefaultVideoDecoderFactory(egl.getEglBaseContext()))
                .setVideoEncoderFactory(new SoftwareVideoEncoderFactory())
                .createPeerConnectionFactory();
            return true;
        } catch (Throwable e) {
            Log.e(TAG, "WebRTC nativo indisponível", e);
            fabrica = null;
            return false;
        }
    }

    // ---------- uma conexão (um nível) ----------
    private final class Conexao implements PeerConnection.Observer, VideoSink {
        final int nivel;
        PeerConnection pc;
        VideoTrack video;
        AudioTrack audio;
        volatile boolean fechada;
        volatile long quadros; // quadros que chegaram a esta conexão
        // vigia
        double ultimo = -1; int parado, nunca, ruins, ruinsRede, bons, semSom, semTocador; double rttMin = Double.MAX_VALUE;
        long inicio = SystemClock.uptimeMillis(), medidoEm;
        Medida ant;

        Conexao(int nivel) { this.nivel = nivel; }

        @Override public void onFrame(VideoFrame q) {
            if (fechada) return;
            quadros++;
            if (mostrando != this) {
                // a imagem nova só entra quando já está chegando (a antiga continua até lá)
                h.post(() -> assumir(this));
                return;
            }
            mostrados++;
            chegada.quadro();
            int w = q.getRotatedWidth(), hh = q.getRotatedHeight();
            if (!comSuperficie) {
                // por baixo do Estável (controle aberto): só avisa que a imagem chegou; a entrada do Projetor ainda é do player
                if (!avisouQuadro) { avisouQuadro = true; h.post(() -> { if (!fechado) ouvinte.tamanho(w, hh); }); }
                return;
            }
            if (w != imgW || hh != imgH) {
                imgW = w; imgH = hh;
                // 2.0.37: a entrada do Projetor fica sempre com 1080 de altura (1920x1080 numa fonte 16:9), qualquer
                // que seja o nível: o quadro é esticado nela. Antes ela mudava de tamanho a cada troca de nível
                // (1080p → 720p) e, por alguns quadros, o desenho saía no tamanho antigo (zoom e imagem deslocada).
                int ew = Math.max(2, Math.round(1080f * w / Math.max(1, hh)) & ~1);
                if (ew != entW) { entW = ew; projetor.tamanhoEntrada(ew, 1080); }
                projetor.video(w, hh, 1f);
                h.post(() -> { if (!fechado) ouvinte.tamanho(w, hh); });
            }
            desenho.onFrame(q);
        }

        @Override public void onConnectionChange(PeerConnection.PeerConnectionState s) { h.post(() -> mudouConexao(this, s)); }
        @Override public void onSignalingChange(PeerConnection.SignalingState s) {}
        @Override public void onIceConnectionChange(PeerConnection.IceConnectionState s) {}
        @Override public void onIceConnectionReceivingChange(boolean b) {}
        @Override public void onIceGatheringChange(PeerConnection.IceGatheringState s) {}
        @Override public void onIceCandidate(org.webrtc.IceCandidate c) {}
        @Override public void onIceCandidatesRemoved(org.webrtc.IceCandidate[] c) {}
        @Override public void onAddStream(org.webrtc.MediaStream s) {}
        @Override public void onRemoveStream(org.webrtc.MediaStream s) {}
        @Override public void onDataChannel(org.webrtc.DataChannel d) {}
        @Override public void onRenegotiationNeeded() {}
    }

    // ---------- estado ----------
    private final Context ctx;
    private final String fonte, base, token, chave;
    private final Projetor projetor;
    private final Ouvinte ouvinte;
    private final Handler h = new Handler(Looper.getMainLooper());
    private final EglRenderer desenho = new EglRenderer("calivix-noar");
    private volatile boolean comSuperficie, avisouQuadro;
    /** Quadros de reserva no Projetor (3; o Ao vivo do controle usa 1, para responder mais rápido). */
    volatile int reservaQuadros = 3;
    /** Começa no nível mais leve que ainda é 720p (o Ao vivo do controle: decodificar 1080p junto com o Estável
     *  engasgava a imagem na box). */
    volatile boolean leve;
    private Conexao atual, antigo;
    private volatile Conexao mostrando;
    private volatile int imgW, imgH, entW;
    private volatile long mostrados;
    private final Ritmo chegada = new Ritmo();
    private boolean fechado = true, somLigado = true;
    private int tentativas, niveis = 1, nivel;
    // 2.0.41: topo = o nível mais pesado que a box usa (a 1080p de 6 Mb/s fazia o decodificador da box jogar quadros
    // fora: 15 q/s); piso = o mais leve a que ela desce por rede ruim (720p). Abaixo do piso só se a imagem parar.
    private volatile int topo, piso = Integer.MAX_VALUE;
    private double fpsAlvo = 30;
    private long bloqueioSubir, esperaSubir = 60000;
    private int sincMs;
    private SomAtrasado atrasado;

    ReceptorAoVivo(Context c, String fonte, Surface entrada, Projetor projetor, Ouvinte ouvinte) {
        ctx = c.getApplicationContext();
        this.fonte = fonte;
        this.projetor = projetor;
        this.ouvinte = ouvinte;
        base = Ajustes.servidor(c);
        token = Ajustes.token(c);
        chave = "noar.nivel3." + fonte;
        desenho.init(egl.getEglBaseContext(), EglBase.CONFIG_PLAIN, new GlRectDrawer());
        if (entrada != null) { desenho.createEglSurface(entrada); comSuperficie = true; }
    }

    /** 2.0.41: passa a desenhar na entrada do Projetor (o player do Estável já a soltou). */
    void ligarSuperficie(Surface entrada) {
        if (comSuperficie) return;
        imgW = imgH = entW = 0; // o próximo quadro acerta o tamanho da entrada
        desenho.createEglSurface(entrada);
        comSuperficie = true;
        projetor.suavizar(true, fpsAlvo, reservaQuadros);
    }

    /** 2.0.41: solta a entrada do Projetor (volta para o player do Estável); feito roda quando ela estiver livre. */
    void soltarSuperficie(Runnable feito) {
        comSuperficie = false;
        desenho.releaseEglSurface(feito);
    }

    private SharedPreferences prefs() { return ctx.getSharedPreferences("play", Context.MODE_PRIVATE); }

    // o nível guardado só vale por 10 minutos (como em noar.js): cada sessão nova começa pela qualidade cheia
    private int nivelGuardado() {
        try {
            JSONObject g = new JSONObject(prefs().getString(chave, "{}"));
            return System.currentTimeMillis() - g.optLong("em") < 600000 ? Math.max(0, g.optInt("nivel")) : 0;
        } catch (Exception e) { return 0; }
    }
    private void guardar() {
        if (leve) return; // o nível do controle não vale para o modo Ao vivo
        try { prefs().edit().putString(chave, new JSONObject().put("nivel", nivel).put("em", System.currentTimeMillis()).toString()).apply(); } catch (Exception ignore) {}
    }

    // ---------- comandos do NoAr ----------
    void iniciar() {
        if (!fechado) return;
        fechado = false;
        avisouQuadro = false;
        tentativas = 0; niveis = 1; esperaSubir = 60000;
        nivel = nivelGuardado();
        ligar(false);
    }

    void parar() {
        fechado = true;
        limpar();
        if (atrasado != null) { atrasado.parar(); atrasado = null; }
        imgW = imgH = entW = 0;
    }

    void liberar() {
        parar();
        desenho.release();
    }

    void religar() { if (fechado) return; tentativas = 0; niveis = 1; esperaSubir = 60000; ligar(false); }

    /** Troca o nível na mão (diagnóstico, como calivix.nivel(n) na página). */
    void nivel(int n) { if (n >= 0 && n < niveis) trocar(n, false); }

    void som(boolean ligado) { somLigado = ligado; aplicarSom(); }

    /** Espera do som (ms), para ficar junto da imagem quando o som da box chega antes. */
    void sincronia(int ms) { sincMs = Math.max(0, Math.min(3000, ms)); aplicarSom(); }

    /** Quadros que chegaram à tela desde o começo (para o título e as medidas). */
    long mostrados() { return mostrados; }

    // ---------- conexão ----------
    private final Runnable religarAgora = () -> ligar(false);

    private void limpar() {
        h.removeCallbacks(religarAgora);
        h.removeCallbacks(vigia);
        if (atual != null) { fechar(atual); atual = null; }
        if (antigo != null) { fechar(antigo); antigo = null; }
        mostrando = null;
        aplicarSom();
    }

    private void fechar(Conexao c) {
        c.fechada = true;
        if (mostrando == c) mostrando = null;
        final PeerConnection p = c.pc;
        c.pc = null;
        if (p != null) Api.FILA.execute(() -> { try { p.dispose(); } catch (Throwable ignore) {} });
    }

    private void reconectar(String motivo) {
        if (fechado) return;
        limpar();
        tentativas++;
        long espera = Math.min(8000, 600L * tentativas);
        ouvinte.estado(motivo != null ? motivo + "\nTentando de novo…" : "Reconectando…");
        h.postDelayed(religarAgora, espera);
    }

    /** Troca de nível: a nova conexão entra por baixo; duro = a rede está cheia, a antiga fecha antes (noar.js 2.0.21). */
    private void trocar(int n, boolean duro) {
        if (fechado || n == nivel || n < 0 || n >= niveis) return;
        if (n > nivel) bloqueioSubir = SystemClock.uptimeMillis() + 20000; // ficou mais leve: se subir e engasgar, espera mais
        else if (SystemClock.uptimeMillis() < bloqueioSubir) esperaSubir = Math.min(esperaSubir * 2, 240000);
        nivel = n;
        guardar();
        ligar(!duro);
    }

    private void ligar(boolean semPreto) {
        if (fechado) return;
        h.removeCallbacks(religarAgora);
        h.removeCallbacks(vigia);
        if (semPreto && mostrando != null && atual == mostrando) {
            if (antigo != null) fechar(antigo);
            antigo = atual;
            atual = null;
        } else limpar();
        if (tentativas == 0 && !semPreto) ouvinte.estado("Conectando ao servidor…");

        PeerConnection.RTCConfiguration cfg = new PeerConnection.RTCConfiguration(Collections.emptyList());
        cfg.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN;
        cfg.bundlePolicy = PeerConnection.BundlePolicy.MAXBUNDLE;
        final Conexao c = new Conexao(nivel);
        PeerConnection p = fabrica.createPeerConnection(cfg, c);
        if (p == null) { reconectar("Não deu para abrir a conexão."); return; }
        c.pc = p;
        atual = c;
        RtpTransceiver.RtpTransceiverInit so = new RtpTransceiver.RtpTransceiverInit(RtpTransceiver.RtpTransceiverDirection.RECV_ONLY);
        RtpTransceiver tv = p.addTransceiver(MediaStreamTrack.MediaType.MEDIA_TYPE_VIDEO, so);
        RtpTransceiver ta = p.addTransceiver(MediaStreamTrack.MediaType.MEDIA_TYPE_AUDIO, so);
        if (tv.getReceiver().track() instanceof VideoTrack) { c.video = (VideoTrack) tv.getReceiver().track(); c.video.addSink(c); }
        if (ta.getReceiver().track() instanceof AudioTrack) { c.audio = (AudioTrack) ta.getReceiver().track(); c.audio.setEnabled(false); }

        final boolean buscarNiveis = niveis == 1;
        final int n0 = nivel;
        Api.FILA.execute(() -> {
            int n = n0;
            try {
                // 2.0.41: sem a lista de níveis não liga (antes ligava no nível 0, o de 6 Mb/s que a box não aguenta)
                if (buscarNiveis) { if (!lerNiveis()) throw new Exception("níveis"); n = nivel; }
                SessionDescription oferta = esperarSdp(obs -> p.createOffer(obs, new MediaConstraints()));
                esperar(obs -> p.setLocalDescription(obs, oferta));
                // espera os endereços desta box (sem "trickle"): no máximo 1,5 s
                for (int i = 0; i < 15 && p.iceGatheringState() != PeerConnection.IceGatheringState.COMPLETE; i++) Thread.sleep(100);
                if (c.fechada) return;
                String resposta = enviarOferta(p.getLocalDescription().description, n);
                if (c.fechada) return;
                esperar(obs -> p.setRemoteDescription(obs, new SessionDescription(SessionDescription.Type.ANSWER, resposta)));
                h.post(() -> { if (c == atual && !fechado) { h.removeCallbacks(vigia); h.postDelayed(vigia, 1500); } });
            } catch (Exception e) {
                final int st = e instanceof Api.ErroApi ? ((Api.ErroApi) e).status : 0;
                final String msg = e instanceof Api.ErroApi ? e.getMessage() : null;
                Log.w(TAG, "conexão nível " + n0, e);
                h.post(() -> {
                    if (c != atual || fechado) return;
                    if (st == 401) { fechado = true; limpar(); ouvinte.estado("Entre de novo no Calivix."); ouvinte.sair(); return; }
                    reconectar(st == 404 ? "Essa placa não está ligada no servidor agora." : msg != null ? msg : "Sem conexão com o servidor.");
                });
            }
        });
    }

    /** A conexão nova já tem imagem: passa a ser a mostrada e a antiga fecha. */
    private void assumir(Conexao c) {
        if (fechado || c.fechada || c != atual || mostrando == c) return;
        mostrando = c;
        c.inicio = SystemClock.uptimeMillis(); c.ant = null;
        if (antigo != null) { fechar(antigo); antigo = null; }
        aplicarSom();
    }

    private void mudouConexao(Conexao c, PeerConnection.PeerConnectionState s) {
        if (c != atual || fechado) return;
        if (s == PeerConnection.PeerConnectionState.FAILED) reconectar("A conexão com o servidor caiu.");
        else if (s == PeerConnection.PeerConnectionState.DISCONNECTED) {
            h.removeCallbacks(religarAgora);
            h.postDelayed(() -> {
                if (c == atual && !fechado && c.pc != null && c.pc.connectionState() != PeerConnection.PeerConnectionState.CONNECTED)
                    reconectar("A conexão com o servidor caiu.");
            }, 4000);
        }
    }

    // ---------- som ----------
    private void aplicarSom() {
        Conexao m = mostrando;
        for (Conexao c : new Conexao[] {atual, antigo}) if (c != null && c.audio != null && !c.fechada) {
            try { c.audio.setEnabled(c == m); } catch (Throwable ignore) {}
        }
        boolean atrasar = sincMs > 0 && m != null && m.audio != null;
        // sem espera: o som sai pelo próprio WebRTC; com espera, por um tocador nosso que guarda sincMs de som
        if (som != null) som.setSpeakerMute(!somLigado || atrasar);
        // 2.0.37: o tocador com espera continua o mesmo na troca de nível (só passa a ouvir a trilha nova). Antes ele
        // era refeito a cada troca e começava com a espera inteira em silêncio: o som falhava a cada troca.
        // Sem conexão na tela (troca "dura"), ele espera a próxima em vez de parar.
        if (atrasado != null && (atrasado.ms != sincMs || !atrasado.vivo())) { atrasado.parar(); atrasado = null; }
        if (atrasar) {
            if (atrasado == null) atrasado = new SomAtrasado(m.audio, sincMs);
            else atrasado.trocar(m.audio);
        } else if (atrasado != null && sincMs <= 0) { atrasado.parar(); atrasado = null; }
        if (atrasado != null) atrasado.volume(somLigado ? 1f : 0f);
    }

    /** Toca o som da conexão com uma espera fixa (o som da box chegava antes da imagem; o usuário mediu 0,7 s). */
    private static final class SomAtrasado implements AudioTrackSink {
        private AudioTrack trilha;
        final int ms;
        volatile long ultimoDado = SystemClock.uptimeMillis();
        private final ArrayBlockingQueue<byte[]> fila = new ArrayBlockingQueue<>(400);
        private volatile boolean ligado = true;
        private volatile float vol = 1f;
        private volatile int taxa, canais;
        private final Thread fio;

        SomAtrasado(AudioTrack t, int ms) {
            this.ms = ms;
            trocar(t);
            fio = new Thread(this::tocar, "calivix-som");
            fio.start();
        }

        /** Passa a tocar outra trilha (a conexão nova da troca de nível), sem refazer a espera. */
        void trocar(AudioTrack t) {
            if (t == trilha) return;
            if (trilha != null) try { trilha.removeSink(this); } catch (Throwable ignore) {}
            trilha = t;
            ultimoDado = SystemClock.uptimeMillis();
            if (t != null) try { t.addSink(this); } catch (Throwable e) { Log.w(TAG, "som: trilha", e); }
        }

        /** Refaz a ligação com a trilha atual (o som parou de chegar a este tocador). */
        void religar() { AudioTrack t = trilha; trilha = null; trocar(t); }

        boolean vivo() { return ligado && fio.isAlive(); }

        void volume(float v) { vol = v; }

        void parar() {
            ligado = false;
            if (trilha != null) try { trilha.removeSink(this); } catch (Throwable ignore) {}
            trilha = null;
            fio.interrupt();
        }

        @Override public void onData(ByteBuffer dados, int bits, int taxa, int canais, int quadros, long ts) {
            if (!ligado || bits != 16) return;
            ultimoDado = SystemClock.uptimeMillis();
            this.taxa = taxa; this.canais = canais;
            byte[] b = new byte[quadros * canais * 2];
            dados.get(b, 0, Math.min(b.length, dados.remaining()));
            if (!fila.offer(b)) { fila.poll(); fila.offer(b); }
        }

        private void tocar() {
            android.media.AudioTrack sai = null;
            try {
                byte[] primeiro = fila.take();
                int t = taxa, ch = canais;
                int cfg = ch == 1 ? AudioFormat.CHANNEL_OUT_MONO : AudioFormat.CHANNEL_OUT_STEREO;
                int min = android.media.AudioTrack.getMinBufferSize(t, cfg, AudioFormat.ENCODING_PCM_16BIT);
                sai = new android.media.AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
                    .setAudioFormat(new AudioFormat.Builder().setSampleRate(t).setChannelMask(cfg).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                    .setBufferSizeInBytes(Math.max(min * 2, t * ch * 2 / 5))
                    .setTransferMode(android.media.AudioTrack.MODE_STREAM).build();
                sai.play();
                byte[] silencio = new byte[(int) ((long) t * ms / 1000) * ch * 2];
                sai.write(silencio, 0, silencio.length);
                int limite = (int) ((long) (ms + 600) * t / 1000 / Math.max(1, primeiro.length / (ch * 2))); // pedaços na fila além da espera
                byte[] b = primeiro;
                while (ligado) {
                    if (taxa != t || canais != ch) break; // outro formato na trilha nova: o fio recomeça (vivo() = falso)
                    sai.setVolume(vol);
                    sai.write(b, 0, b.length);
                    // a fila não cresce sem parar (o relógio da placa e o da box nunca são idênticos)
                    while (fila.size() > limite) fila.poll();
                    b = fila.take();
                }
            } catch (InterruptedException ignore) {
            } catch (Throwable e) {
                Log.w(TAG, "som com espera", e);
            } finally {
                if (sai != null) try { sai.stop(); sai.release(); } catch (Throwable ignore) {}
            }
        }
    }

    // ---------- servidor ----------
    private boolean lerNiveis() {
        boolean ok = false;
        try {
            JSONObject j = Api.chamar(base, token, "GET", "/api/aovivo", null);
            JSONArray fs = j.optJSONArray("fontes");
            for (int i = 0; fs != null && i < fs.length(); i++) {
                JSONObject f = fs.optJSONObject(i);
                if (f == null || !fonte.equals(f.optString("id"))) continue;
                JSONArray nv = f.optJSONArray("niveis");
                ok = true;
                if (nv != null && nv.length() > 0) {
                    niveis = nv.length();
                    int t = 0, p = niveis - 1;
                    JSONObject n0 = nv.optJSONObject(0);
                    if (niveis > 1 && n0 != null && n0.optInt("kbps") > 4000) t = 1;
                    for (int k = niveis - 1; k > t; k--) { JSONObject nk = nv.optJSONObject(k); if (nk != null && nk.optInt("altura") < 720) p = k - 1; }
                    topo = t; piso = Math.max(t, p);
                }
                JSONObject m = f.optJSONObject("modo");
                if (m != null && m.optDouble("fps", 0) > 0) fpsAlvo = m.optDouble("fps");
            }
        } catch (Exception ignore) {}
        if (nivel >= niveis) nivel = niveis - 1;
        if (nivel < topo) nivel = topo;
        if (nivel > piso && piso < niveis) nivel = piso; // nível guardado abaixo do piso (de antes da 2.0.41)
        if (leve && piso < niveis) nivel = piso;
        if (comSuperficie) projetor.suavizar(true, fpsAlvo, reservaQuadros);
        return ok;
    }

    private String enviarOferta(String sdp, int n) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(base + "/api/aovivo/" + Uri.encode(fonte) + "/webrtc" + (n > 0 ? "?nivel=" + n : "")).openConnection();
        c.setConnectTimeout(8000);
        c.setReadTimeout(20000);
        c.setRequestMethod("POST");
        c.setDoOutput(true);
        c.setRequestProperty("Content-Type", "application/sdp");
        if (token != null && !token.isEmpty()) c.setRequestProperty("Authorization", "Bearer " + token);
        try (OutputStream o = c.getOutputStream()) { o.write(sdp.getBytes(StandardCharsets.UTF_8)); }
        int st = c.getResponseCode();
        InputStream in = st >= 400 ? c.getErrorStream() : c.getInputStream();
        String txt = "";
        if (in != null) {
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[8192]; int k;
            while ((k = in.read(buf)) > 0) b.write(buf, 0, k);
            in.close();
            txt = b.toString("UTF-8");
        }
        if (st >= 400) {
            String erro = "O servidor respondeu " + st;
            try { erro = new JSONObject(txt).optString("erro", erro); } catch (Exception ignore) {}
            throw new Api.ErroApi(erro, st);
        }
        return txt;
    }

    /** Medidas para o registro do servidor (dá para ver depois o que aconteceu na box). */
    private void enviarMedidas(JSONObject m) {
        try { m.put("nivel", nivel); } catch (Exception ignore) {}
        final String caminho = "/api/aovivo/" + Uri.encode(fonte) + "/medidas";
        Api.FILA.execute(() -> { try { Api.chamar(base, token, "POST", caminho, m); } catch (Exception ignore) {} });
    }

    // ---------- espera das respostas do WebRTC (numa linha à parte) ----------
    private interface ComSdp { void pedir(SdpObserver o); }

    private static SessionDescription esperarSdp(ComSdp f) throws Exception {
        final SessionDescription[] r = new SessionDescription[1];
        final String[] erro = new String[1];
        CountDownLatch fim = new CountDownLatch(1);
        f.pedir(new SdpObserver() {
            @Override public void onCreateSuccess(SessionDescription d) { r[0] = d; fim.countDown(); }
            @Override public void onSetSuccess() { fim.countDown(); }
            @Override public void onCreateFailure(String e) { erro[0] = e; fim.countDown(); }
            @Override public void onSetFailure(String e) { erro[0] = e; fim.countDown(); }
        });
        if (!fim.await(10, TimeUnit.SECONDS)) throw new Exception("WebRTC não respondeu");
        if (erro[0] != null) throw new Exception(erro[0]);
        return r[0];
    }
    private static void esperar(ComSdp f) throws Exception { esperarSdp(f); }

    // ---------- vigia e qualidade automática (noar.js, modo adaptar) ----------
    private static final class Medida {
        double quadros, recebidos, perdidos, fps, pulados, decodif, largura, altura, congel, congelS, somFalho, somTotal;
        double bufV, bufVn, bufA, bufAn, somPacotes; // jitterBufferDelay (s) e quadros/amostras que saíram dele
        Double rtt;
        long em = SystemClock.uptimeMillis();
        long mostrados;

        static double n(java.util.Map<String, Object> v, String k) {
            Object o = v.get(k);
            return o instanceof Number ? ((Number) o).doubleValue() : 0;
        }

        static Medida de(RTCStatsReport r) {
            Medida m = new Medida();
            String par = null;
            for (RTCStats s : r.getStatsMap().values()) {
                java.util.Map<String, Object> v = s.getMembers();
                if ("inbound-rtp".equals(s.getType()) && "video".equals(v.get("kind"))) {
                    m.quadros = n(v, "framesDecoded"); m.recebidos = n(v, "packetsReceived"); m.perdidos = n(v, "packetsLost");
                    m.fps = n(v, "framesPerSecond"); m.pulados = n(v, "framesDropped"); m.decodif = n(v, "totalDecodeTime");
                    m.largura = n(v, "frameWidth"); m.altura = n(v, "frameHeight");
                    m.congel = n(v, "freezeCount"); m.congelS = n(v, "totalFreezesDuration");
                    m.bufV = n(v, "jitterBufferDelay"); m.bufVn = n(v, "jitterBufferEmittedCount");
                }
                if ("inbound-rtp".equals(s.getType()) && "audio".equals(v.get("kind"))) { m.somFalho = n(v, "concealedSamples"); m.somTotal = n(v, "totalSamplesReceived");
                    m.bufA = n(v, "jitterBufferDelay"); m.bufAn = n(v, "jitterBufferEmittedCount"); m.somPacotes = n(v, "packetsReceived"); }
                if ("transport".equals(s.getType()) && v.get("selectedCandidatePairId") instanceof String) par = (String) v.get("selectedCandidatePairId");
            }
            for (RTCStats s : r.getStatsMap().values()) {
                if (!"candidate-pair".equals(s.getType())) continue;
                java.util.Map<String, Object> v = s.getMembers();
                boolean certo = par != null ? s.getId().equals(par) : Boolean.TRUE.equals(v.get("nominated")) && "succeeded".equals(v.get("state"));
                if (certo && v.get("currentRoundTripTime") instanceof Number) m.rtt = ((Number) v.get("currentRoundTripTime")).doubleValue();
            }
            return m;
        }
    }

    private final Runnable vigia = new Runnable() {
        @Override public void run() {
            final Conexao c = atual;
            if (fechado || c == null || c.pc == null) return;
            h.postDelayed(this, 1500);
            c.pc.getStats(r -> {
                Medida m = Medida.de(r);
                m.mostrados = mostrados;
                h.post(() -> analisar(c, m));
            });
        }
    };

    private void analisar(Conexao c, Medida m) {
        if (c != atual || fechado) return;
        if (m.quadros > 0 && m.quadros != c.ultimo) {
            if (c.ultimo <= 0) { tentativas = 0; if (mostrando == c || antigo == null) ouvinte.estado(null); }
            c.ultimo = m.quadros; c.parado = 0;
        } else if (c.ultimo > 0) {
            if (++c.parado >= 2) {
                enviarMedidas(j("rtt", m.rtt, "motivo", "imagem parou · nativo"));
                if (nivel < niveis - 1) { trocar(nivel + 1, true); return; }
                reconectar("A imagem parou.");
            }
            return;
        } else {
            // a imagem que não chega desce um nível (a rede do carro pode não dar conta da mais pesada)
            if (++c.nunca >= 5 && nivel < niveis - 1) { enviarMedidas(j("rtt", m.rtt, "motivo", "imagem não chegou · nativo")); trocar(nivel + 1, true); return; }
            if (c.nunca >= 8) reconectar("A placa não está mandando imagem (está sendo usada por outro app?).");
            return;
        }
        if (antigo != null) return;
        if (mostrando != c) { c.ant = m; return; }
        if (m.rtt != null) c.rttMin = Math.min(c.rttMin, m.rtt);
        long agora = SystemClock.uptimeMillis();
        Medida a = c.ant;
        if (vigiarSom(c, m, a, agora)) return;
        // 2.0.37: julga a conexão só a partir de 3 s depois de a imagem dela aparecer (o decodificador e o degrau do
        // servidor ainda estão aquecendo). Antes a box descia do nível 0 ao 3 em 35 s logo ao abrir, e cada troca
        // fazia o som falhar e a imagem mudar.
        if (a != null && a.em - c.inicio >= 3000) {
            double dr = m.recebidos - a.recebidos, dp = Math.max(0, m.perdidos - a.perdidos);
            double perda = dr + dp > 0 ? dp / (dr + dp) : 0;
            boolean filaCheia = m.rtt != null && m.rtt > Math.max(0.35, c.rttMin * 3 + 0.1);
            double dq = m.quadros - a.quadros, dPul = Math.max(0, m.pulados - a.pulados);
            double seg = Math.max(0.001, (m.em - a.em) / 1000.0);
            double msQuadro = dq > 0 ? (m.decodif - a.decodif) * 1000 / dq : 0;
            double fpsReal = dq > 0 ? dq / seg : 0;
            double fpsTela = (m.mostrados - a.mostrados) / seg;
            boolean semFolego = (dq > 0 && msQuadro > 1500 / fpsAlvo && fpsReal < fpsAlvo * 0.85) || (dq + dPul > 0 && dPul / (dq + dPul) > 0.08);
            boolean ruim = filaCheia || perda > 0.03 || semFolego;
            boolean folgado = (m.rtt == null || m.rtt < Math.max(0.15, c.rttMin * 1.6)) && perda < 0.005;
            c.ruins = ruim ? c.ruins + 1 : 0;
            if (agora - c.medidoEm > 15000 || (c.ruins == 1 && agora - c.medidoEm > 5000)) {
                c.medidoEm = agora;
                // ritmo (2.0.38): c = quadros que saem do decodificador, t = quadros desenhados nas telas
                // ("tropeços/maior intervalo ms:média/maior ms para desenhar")
                StringBuilder mot = new StringBuilder();
                if (filaCheia) mot.append("fila");
                if (perda > 0.03) mot.append(mot.length() > 0 ? "+" : "").append("perda");
                if (semFolego) mot.append(mot.length() > 0 ? "+" : "").append("decodificar");
                mot.append(mot.length() > 0 ? " · " : "").append("nativo");
                double dVn = m.bufVn - a.bufVn, dAn = m.bufAn - a.bufAn;
                long bV = dVn > 0 ? Math.round((m.bufV - a.bufV) * 1000 / dVn) : -1, bA = dAn > 0 ? Math.round((m.bufA - a.bufA) * 1000 / dAn) : -1;
                mot.insert(0, "c" + chegada.ler() + " t" + projetor.ritmo.ler() + " bV" + bV + " bA" + bA + " s" + sincMs + " · ");
                Log.i(TAG, "medida: " + m.largura + "x" + m.altura + " " + Math.round(fpsTela) + " q/s, ida e volta " + (m.rtt == null ? "-" : Math.round(m.rtt * 1000)) + " ms, perda " + Math.round(perda * 1000) / 10.0 + "%, " + mot);
                enviarMedidas(j("largura", m.largura, "altura", m.altura, "fps", m.fps, "fpsAlvo", fpsAlvo, "rtt", m.rtt,
                    "rttMin", c.rttMin == Double.MAX_VALUE ? null : c.rttMin, "perda", perda, "msQuadro", msQuadro, "pulados", dPul,
                    "congel", m.congel - a.congel, "congelMs", (m.congelS - a.congelS) * 1000, "mostrados", fpsTela,
                    "somFalho", m.somTotal > a.somTotal ? (m.somFalho - a.somFalho) / (m.somTotal - a.somTotal) : null, "motivo", mot.toString()));
            }
            c.bons = folgado ? c.bons + 1 : 0;
            // 2.0.41: desce só com a rede ruim por 3 medidas seguidas (4,5 s; antes 2, e um pico de 0,8 s já descia),
            // sem passar do piso (720p) e com a troca por baixo (sem tela preta). Quadros jogados fora não descem
            // mais: eles vinham das rajadas depois de um engasgo da rede, e a 720p e a 360p também jogavam; cada
            // descida trocava o tamanho da imagem e travava de novo.
            boolean rede = filaCheia || perda > 0.03;
            c.ruinsRede = rede ? c.ruinsRede + 1 : 0;
            if (c.ruinsRede >= 3 && nivel < Math.min(piso, niveis - 1)) { c.ant = null; trocar(nivel + 1, false); return; }
            if (nivel > topo && agora > bloqueioSubir && c.bons * 1500L >= esperaSubir) { c.ant = null; trocar(nivel - 1, false); return; }
        }
        c.ant = m;
    }

    /**
     * 2.0.37: vigia do som. Se o som chega à conexão mas não ao tocador com espera, refaz a ligação (e o tocador, se o
     * fio dele morreu); se não chega nem à conexão por 6 s com a imagem andando, abre uma conexão nova por baixo, no
     * mesmo nível. Antes o som podia sumir de vez e só voltava saindo do No Ar.
     */
    private long somRefeitoEm;
    private boolean vigiarSom(Conexao c, Medida m, Medida a, long agora) {
        if (a == null || c.audio == null || !somLigado) return false;
        boolean chegando = m.somTotal > a.somTotal;
        SomAtrasado s = atrasado;
        if (sincMs > 0 && chegando && (s == null || !s.vivo() || agora - s.ultimoDado > 3000)) {
            enviarMedidas(j("rtt", m.rtt, "motivo", "som parado no tocador · nativo"));
            if (s != null && s.vivo()) s.religar();
            else { if (s != null) s.parar(); atrasado = null; aplicarSom(); }
            return false;
        }
        // 2.0.41: o som chega pela rede mas o tocador do WebRTC não começou (AudioTrack.play falhou ao abrir, ex.: o
        // carro com o som ocupado): nenhuma amostra sai e o WebRTC não tenta de novo. Uma conexão nova abre o tocador outra vez.
        if (m.somTotal <= 0 && m.somPacotes > a.somPacotes) {
            if (++c.semTocador >= 4 && agora - somRefeitoEm > 20000 && antigo == null) {
                somRefeitoEm = agora; c.semTocador = 0;
                enviarMedidas(j("rtt", m.rtt, "motivo", "tocador de som não abriu · nativo"));
                ligar(true);
                return true;
            }
            return false;
        }
        c.semTocador = 0;
        if (chegando || m.somTotal <= 0) { c.semSom = 0; return false; }
        if (++c.semSom >= 4 && agora - somRefeitoEm > 30000 && antigo == null) {
            somRefeitoEm = agora;
            c.semSom = 0;
            enviarMedidas(j("rtt", m.rtt, "motivo", "som parou na rede · nativo"));
            ligar(true);
            return true;
        }
        return false;
    }

    private static JSONObject j(Object... kv) {
        JSONObject o = new JSONObject();
        for (int i = 0; i + 1 < kv.length; i += 2) {
            Object v = kv[i + 1];
            if (v instanceof Double && (((Double) v).isNaN() || ((Double) v).isInfinite())) v = null;
            try { o.put((String) kv[i], v == null ? JSONObject.NULL : v); } catch (Exception ignore) {}
        }
        return o;
    }
}
