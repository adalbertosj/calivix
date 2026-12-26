package com.calivix.play;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONObject;

/**
 * Ao vivo › No Ar na box: uma placa ligada no Umbrel, transmitida pelo servidor (WebRTC). A imagem vem pela
 * página noar.html do servidor (o WebView da box já sabe WebRTC), aberta numa tela virtual do tamanho da imagem.
 * O Projetor (o mesmo dos vídeos) copia essa tela para a do carro e, com monitores ligados (saída HDMI, modo
 * Moldura), também para os monitores: uma conexão só, recebida e decodificada uma vez, cada tela com a imagem
 * do maior tamanho que couber na proporção certa e sem as faixas pretas da fonte.
 * Dois modos (botão Modo, guardado no aparelho):
 * - Estável (padrão): como o YouTube. O Umbrel corta a placa em pedaços de 1 s em várias qualidades (HLS, H.265)
 *   e o player dos vídeos (ExoPlayer) guarda alguns segundos adiantados e troca de qualidade sem parar. A imagem
 *   chega uns segundos depois do vivo, mas não engasga com as quedas da internet do carro.
 * - Ao vivo: a página noar.html por WebRTC (atraso de décimos de segundo), para quando a resposta imediata importa.
 */
public class NoAr extends Activity {
    private static final String TAG = "PlayNoAr";
    private final Handler h = new Handler(Looper.getMainLooper());
    private WebView web; // na tela virtual (só existe depois que o Projetor fica pronto)
    private Projetor projetor;
    private android.hardware.display.VirtualDisplay virtual;
    private Pagina pagina;
    private int virtW = 1280, virtH = 720;
    private static final int DPI_VIRTUAL = 160;
    private boolean estavel;
    private androidx.media3.exoplayer.ExoPlayer player;
    private TextView botaoModo, botaoSinc;
    // Sincronia (modo Estável): quanto a imagem vai adiantada em relação ao som, para quando o som chega antes
    private static final int[] SINCRONIAS = {0, 100, 200, 300, 400, 500, 700, 1000, 1500};
    private volatile long adiantoUs;
    private final Runnable tentarDeNovo = this::tocarHls;
    private boolean continuo; // Ao vivo contínuo (MP4 pela conexão do servidor) no lugar do HLS
    private TextView titulo, estado, botaoSom, botaoFaixas, botaoMon;
    private View barra;
    private FrameLayout raiz;
    // 2.0.34: WebRTC nativo (o decodificador entrega direto ao Projetor); a página noar.html fica só de reserva,
    // se a biblioteca não carregar nesta box (ou com a preferência aovivo.web ligada, para comparar)
    private ReceptorAoVivo receptor;
    private boolean nativo;
    private long mostradosAntes, medidoEm;
    private Web painel; // controle remoto (Calivix Remote), ao lado da imagem
    private BotoesNativos botoes; // botões semitransparentes sobre a imagem
    private android.view.SurfaceView telaPrincipal; // a imagem na tela da box (encolhe para o painel caber ao lado)
    private TextView botaoCtl;
    private Monitor monitor;
    private boolean aberto, somLigado, faixas;
    private String fonte, nome;
    private JSONObject dados;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        fonte = getIntent().getStringExtra("fonte");
        nome = getIntent().getStringExtra("nome");
        try { dados = new JSONObject(getIntent().getStringExtra("json")); } catch (Exception e) { dados = new JSONObject(); }
        // 2.0.41: reaberto pelos recentes depois que o app foi fechado (atualização, falta de memória), o Android entrega
        // o No Ar sem a placa: o Estável pedia "null" e o servidor respondia 404 ("Sem conexão com o Umbrel"). Usa a
        // última placa aberta; sem nenhuma, volta para o início.
        android.content.SharedPreferences prU = getSharedPreferences("play", MODE_PRIVATE);
        if (fonte == null || fonte.isEmpty()) {
            fonte = prU.getString("aovivo.ultima.fonte", null);
            nome = prU.getString("aovivo.ultima.nome", nome);
            try { dados = new JSONObject(prU.getString("aovivo.ultima.json", "{}")); } catch (Exception e) { dados = new JSONObject(); }
            if (fonte == null) { startActivity(new Intent(this, Inicio.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP)); super.finish(); return; }
        } else prU.edit().putString("aovivo.ultima.fonte", fonte).putString("aovivo.ultima.nome", nome)
            .putString("aovivo.ultima.json", dados.toString()).apply();
        if (nome == null) nome = "No Ar";
        somLigado = getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.som", true);
        // 2.0.41: sem corte automático das faixas por padrão (a imagem inteira, sempre do mesmo tamanho); quem quiser
        // liga no botão Faixas. Vale uma vez para todos, depois a escolha do botão.
        android.content.SharedPreferences prF = getSharedPreferences("play", MODE_PRIVATE);
        if (!prF.getBoolean("aovivo.recorteSemAuto", false))
            prF.edit().putBoolean("aovivo.recorteSemAuto", true).putBoolean("aovivo.recorte", false).apply();
        faixas = prF.getBoolean("aovivo.recorte", false);
        // 2.0.4: o Ao vivo passa a ser o padrão na box (som e imagem juntos, controle quase na hora); quem estava
        // no Estável passa uma vez para o Ao vivo. Depois disso vale a escolha do usuário no botão de modo.
        android.content.SharedPreferences pr0 = getSharedPreferences("play", MODE_PRIVATE);
        if (!pr0.getBoolean("aovivo.padraoAoVivo", false))
            pr0.edit().putBoolean("aovivo.padraoAoVivo", true).putBoolean("aovivo.estavel", false).remove("aovivo.estavelAntes").remove("aovivo.manterEstavel").apply();
        // 2.0.41: o Estável volta a ser o padrão (fluido como o YouTube); com o controle aberto a imagem passa, sem
        // parar, para o Ao vivo, que responde na hora, e volta ao Estável quando o controle fecha. Vale uma vez para
        // todos, depois a escolha do botão Modo.
        if (!pr0.getBoolean("aovivo.padraoEstavel", false))
            pr0.edit().putBoolean("aovivo.padraoEstavel", true).putBoolean("aovivo.estavel", true).apply();
        if (pr0.getBoolean("aovivo.estavelAntes", false)) // troca do jeito antigo (antes da 2.0.41) que ficou pela metade
            pr0.edit().putBoolean("aovivo.estavel", true).remove("aovivo.estavelAntes").apply();
        pr0.edit().remove("aovivo.manterEstavel").apply();
        // 2.0.41 (contínuo): a box usa um modo só por vez, sem trocar durante o controle. O Ao vivo passa a ser a placa
        // como um vídeo contínuo pela conexão do servidor (TCP: o que se perde no 4G é reenviado, sem congelar), com
        // ~1,5 s de reserva; o Estável segue em pedaços (HLS), ~6 s atrás. Vale uma vez para todos, depois o botão Modo.
        if (!pr0.getBoolean("aovivo.continuo2041", false))
            pr0.edit().putBoolean("aovivo.continuo2041", true).putBoolean("aovivo.estavel", true).putBoolean("aovivo.continuo", true).apply();
        continuo = pr0.getBoolean("aovivo.continuo", true);
        if (continuo) pr0.edit().putBoolean("aovivo.estavel", true).apply();
        estavel = pr0.getBoolean("aovivo.estavel", true);
        // 0,7 s por padrão: na box o som chega antes da imagem (o usuário mediu esse valor)
        // 2.0.41: o ajuste estava em 0 nesta box e o som saía antes da imagem no Estável; volta uma vez aos 0,7 s medidos
        // (o servidor entrega som e imagem alinhados: a diferença é da imagem até a tela do carro)
        if (!pr0.getBoolean("aovivo.sinc2041", false))
            pr0.edit().putBoolean("aovivo.sinc2041", true).putInt("aovivo.sincronia", 700).apply();
        adiantoUs = getSharedPreferences("play", MODE_PRIVATE).getInt("aovivo.sincronia", 700) * 1000L;
        nativo = !estavel && !pr0.getBoolean("aovivo.web", false) && ReceptorAoVivo.preparar(this);
        montarTela();
        telaCheia();
        if (getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.controle", false)) abrirControle();
        projetor = new Projetor(this::entradaPronta, h);
        // só nas compilações de teste: adb shell am broadcast -a com.calivix.play.NIVEL --ei n 2
        if ((getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0)
            registerReceiver(nivelTeste, new android.content.IntentFilter("com.calivix.play.NIVEL"), Context.RECEIVER_EXPORTED);
    }
    private final android.content.BroadcastReceiver nivelTeste = new android.content.BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            if (receptor == null) return;
            if (i.hasExtra("sinc")) receptor.sincronia(i.getIntExtra("sinc", 0)); else receptor.nivel(i.getIntExtra("n", 0));
        }
    };

    /** O Projetor está pronto: cria a tela virtual que desenha nele e abre a página nela. */
    private void entradaPronta(android.view.Surface entrada) {
        if (isDestroyed() || entrada == null) return;
        if (estavel) { entradaPlayer = entrada; criarPlayer(entrada); carregar(); if (painel != null) { querRapido = true; iniciarRapido(); } return; }
        if (nativo) {
            projetor.medirFaixas(faixas);
            projetor.travarCorte(true);
            receptor = new ReceptorAoVivo(this, fonte, entrada, projetor, new ReceptorAoVivo.Ouvinte() {
                @Override public void estado(String m) { avisar(m); }
                @Override public void tamanho(int w, int hh) { tocando(w, hh); }
                @Override public void sair() { avisar("Entre de novo no Calivix."); }
            });
            receptor.som(somLigado);
            receptor.sincronia((int) (adiantoUs / 1000));
            carregar();
            return;
        }
        entradaVirtual = entrada;
        projetor.tamanhoEntrada(virtW, virtH, () -> {
            if (isDestroyed()) return;
            try {
                virtual = getSystemService(android.hardware.display.DisplayManager.class)
                    .createVirtualDisplay("calivix-noar", virtW, virtH, DPI_VIRTUAL, entrada, 0);
                pagina = new Pagina(this, virtual.getDisplay());
                pagina.show();
            } catch (Exception e) { Log.e(TAG, "tela virtual", e); avisar("Não deu para abrir a imagem nesta box."); }
        });
    }
    private android.view.Surface entradaVirtual;

    // 2.0.16: vigia da imagem. Se a transmissão está chegando (a página já disse o tamanho) mas nenhum quadro passa
    // da tela virtual para o Projetor há 3 s, a tela virtual é religada à entrada; se nem assim voltar, a página
    // é aberta de novo. Antes a imagem podia ficar congelada para sempre depois de uma troca de resolução.
    private int religadas;
    private final Runnable vigia = new Runnable() {
        @Override public void run() {
            h.postDelayed(this, 2000);
            if (!aberto || estavel || virtual == null || projetor == null || entradaVirtual == null || imgW == 0) { religadas = 0; return; }
            long parado = projetor.semQuadroHa();
            if (parado < 3000) { religadas = 0; return; }
            religadas++;
            Log.w(TAG, "imagem parada há " + parado + " ms; religando (" + religadas + ")");
            projetor.zerarEspera();
            if (religadas <= 2) { virtual.setSurface(null); virtual.setSurface(entradaVirtual); }
            else { religadas = 0; imgW = 0; js("window.calivix && calivix.religar()"); }
        }
    };

    private void carregar() {
        if (estavel) { if (player != null && aberto) tocarHls(); return; }
        if (receptor != null) { if (aberto) { receptor.iniciar(); h.removeCallbacks(contarQuadros); h.postDelayed(contarQuadros, 2000); } return; }
        if (web != null && aberto) web.loadUrl(endereco(this, fonte, !somLigado, faixas) + "&gl=1&auto=1" + (painel != null ? "&rapido=1" : "") + "&sinc=" + (adiantoUs / 1000) / 1000.0);
    }

    // ---------- modo Estável (HLS pelo player dos vídeos) ----------
    @androidx.annotation.OptIn(markerClass = androidx.media3.common.util.UnstableApi.class)
    private void criarPlayer(android.view.Surface entrada) {
        androidx.media3.datasource.DefaultHttpDataSource.Factory http = new androidx.media3.datasource.DefaultHttpDataSource.Factory()
            .setDefaultRequestProperties(java.util.Collections.singletonMap("Authorization", "Bearer " + Ajustes.token(this)))
            .setConnectTimeoutMs(10000).setReadTimeoutMs(20000);
        // reserva de vários segundos (até onde o vivo deixa): as quedas curtas da internet não aparecem
        androidx.media3.exoplayer.DefaultLoadControl carga = new androidx.media3.exoplayer.DefaultLoadControl.Builder()
            .setBufferDurationsMs(continuo ? 1_500 : 4_000, continuo ? 6_000 : 30_000, continuo ? 1_000 : 1_500, continuo ? 1_500 : 2_500)
            .build();
        player = new androidx.media3.exoplayer.ExoPlayer.Builder(this)
            .setMediaSourceFactory(new androidx.media3.exoplayer.source.DefaultMediaSourceFactory(http))
            .setLoadControl(carga)
            // 2.0.41: a banda medida em pedaços de 1 s pela rede do celular sai baixa; com a fração padrão (0,7) o player
            // ficava em 480p tendo internet para 720p. Usa 90% da banda medida e sobe depois de 6 s de reserva.
            .setTrackSelector(new androidx.media3.exoplayer.trackselection.DefaultTrackSelector(this,
                new androidx.media3.exoplayer.trackselection.AdaptiveTrackSelection.Factory(6_000, 25_000, 25_000, 0.9f)))
            .setRenderersFactory(new androidx.media3.exoplayer.DefaultRenderersFactory(this) {
                // o relógio do player é o do som: somar o adianto faz cada quadro aparecer antes, junto do som
                @Override protected androidx.media3.exoplayer.audio.AudioSink buildAudioSink(Context c, boolean f, boolean p) {
                    androidx.media3.exoplayer.audio.AudioSink s = super.buildAudioSink(c, f, p);
                    if (s == null) return null;
                    // 2.0.41: na ligação (a central do carro para a saída de som da box) o relógio do som parava e a
                    // imagem travava junto; tirar a faixa de som fazia o player se refazer (mais um tranco). Agora a
                    // saída de som da ligação descarta o som e o relógio anda pelo relógio do sistema; quando a ligação
                    // acaba, a saída de som é refeita no ponto atual (som de volta, imagem sem parar).
                    return new androidx.media3.exoplayer.audio.ForwardingAudioSink(s) {
                        private boolean mudo;
                        private long basePos, baseReal, ultima = CURRENT_POSITION_NOT_SET;
                        private float vel = 1f;
                        private long agoraUs() { return android.os.SystemClock.elapsedRealtimeNanos() / 1000; }
                        private long falsa() { return basePos + (long) ((agoraUs() - baseReal) * vel); }
                        @Override public long getCurrentPositionUs(boolean fim) {
                            if (mudo) return falsa() + adiantoUs;
                            long t = super.getCurrentPositionUs(fim);
                            if (t != CURRENT_POSITION_NOT_SET) ultima = t;
                            return t == CURRENT_POSITION_NOT_SET ? t : t + adiantoUs;
                        }
                        @Override public boolean handleBuffer(java.nio.ByteBuffer b, long pts, int n) throws InitializationException, WriteException {
                            boolean quer = semSaidaDeSom;
                            if (quer != mudo) {
                                if (quer) {
                                    basePos = ultima != CURRENT_POSITION_NOT_SET ? ultima : pts; baseReal = agoraUs(); mudo = true;
                                    try { super.pause(); } catch (Throwable ignore) {}
                                } else {
                                    mudo = false; ultima = CURRENT_POSITION_NOT_SET;
                                    super.flush(); super.play();
                                }
                            }
                            if (mudo) { b.position(b.limit()); return true; }
                            int pico = picoDe(b);
                            boolean foi = super.handleBuffer(b, pts, n);
                            if (foi) { somEm = android.os.SystemClock.uptimeMillis(); somPico = Math.max(somPico, pico); }
                            return foi;
                        }
                        @Override public boolean hasPendingData() { return !mudo && super.hasPendingData(); }
                        @Override public void play() { if (!mudo) super.play(); }
                        @Override public void flush() { if (mudo) { basePos = falsa(); baseReal = agoraUs(); } super.flush(); }
                        @Override public void setPlaybackParameters(androidx.media3.common.PlaybackParameters p) {
                            if (mudo) { basePos = falsa(); baseReal = agoraUs(); }
                            vel = p.speed;
                            super.setPlaybackParameters(p);
                        }
                    };
                }
            })
            .build();
        player.setVideoSurface(entrada);
        player.setVolume(somLigado ? 1f : 0f);
        projetor.medirFaixas(faixas);
        player.addListener(new androidx.media3.common.Player.Listener() {
            @Override public void onVideoSizeChanged(@androidx.annotation.NonNull androidx.media3.common.VideoSize v) {
                if (v.width <= 0) return;
                hlsW = v.width; hlsH = v.height;
                if (rapidoNaTela) return; // a tela é da conexão Ao vivo do controle
                projetor.video(v.width, v.height, v.pixelWidthHeightRatio);
                imgW = v.width; imgH = v.height;
                titulo.setText(nome + " · No Ar · " + nomeModo() + " · " + v.width + "×" + v.height);
            }
            @Override public void onPlaybackStateChanged(int st) {
                if (rapidoNaTela) return;
                if (st == androidx.media3.common.Player.STATE_READY) avisar(null);
                else if (st == androidx.media3.common.Player.STATE_ENDED && continuo) { h.removeCallbacks(tentarDeNovo); h.postDelayed(tentarDeNovo, 300); }
                else if (st == androidx.media3.common.Player.STATE_BUFFERING && imgW == 0) avisar(continuo ? "Preparando a transmissão ao vivo…" : "Preparando a transmissão estável…");
            }
            @Override public void onPlayerError(@androidx.annotation.NonNull androidx.media3.common.PlaybackException e) {
                Log.w(TAG, "estável", e);
                if (e.errorCode == androidx.media3.common.PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
                    // ficou para trás do vivo (a internet parou por muito tempo): volta para perto do vivo
                    player.seekToDefaultPosition(); player.prepare(); return;
                }
                avisar("Sem conexão com o servidor.\nTentando de novo…");
                h.removeCallbacks(tentarDeNovo);
                h.postDelayed(tentarDeNovo, 3000);
            }
        });
        player.addAnalyticsListener(new androidx.media3.exoplayer.analytics.AnalyticsListener() {
            @Override public void onDroppedVideoFrames(@androidx.annotation.NonNull EventTime t, int n, long ms) { estJogados += n; }
            @Override public void onBandwidthEstimate(@androidx.annotation.NonNull EventTime t, int ms, long bytes, long bps) { estBanda = bps; }
            @Override public void onPlaybackStateChanged(@androidx.annotation.NonNull EventTime t, int st) {
                long agora = android.os.SystemClock.uptimeMillis();
                if (st == androidx.media3.common.Player.STATE_BUFFERING) { estEsperas++; estEsperaDesde = agora; if (continuo && jaTocou) esperaDesde = agora; }
                else if (estEsperaDesde > 0) { estEsperaMs += agora - estEsperaDesde; estEsperaDesde = 0; }
                if (st == androidx.media3.common.Player.STATE_READY && continuo) {
                    if (esperaDesde > 0) { esperou(agora - esperaDesde); esperaDesde = 0; }
                    jaTocou = true;
                }
            }
        });
        player.setPlayWhenReady(true);
        h.removeCallbacks(medirEstavel); h.postDelayed(medirEstavel, 10000);
        somEm = 0; somPico = 0; somPulos = 0;
        h.removeCallbacks(vigiaSom); h.postDelayed(vigiaSom, 2000);
    }

    // 2.0.51: vigia do som. O som sumia com a imagem andando e só voltava saindo do No Ar. Se o som para de chegar à
    // saída por 6 s com a imagem tocando (fora de uma ligação), a transmissão é reaberta. E a cada minuto a box conta ao
    // servidor se o som passou e com que força: "pico 0" = veio em silêncio do servidor; pico alto sem som no carro = a
    // saída de som da box ficou muda.
    private volatile long somEm;
    private volatile int somPico;
    private int somPulos;
    private long somReabertoEm, somContadoEm, somEsperaReabrir = 60_000;
    /** O maior valor (0 a 32767) das amostras de 16 bits do pedaço, sem mexer nele. */
    private static int picoDe(java.nio.ByteBuffer b) {
        java.nio.ByteBuffer c = b.duplicate().order(java.nio.ByteOrder.nativeOrder());
        int p = 0;
        for (int i = c.position(); i + 1 < c.limit(); i += 16) p = Math.max(p, Math.abs((int) c.getShort(i)));
        return Math.min(p, 32767);
    }
    private void contarSom(String motivo) {
        Log.i(TAG, "som: " + motivo);
        final JSONObject j = new JSONObject();
        try { j.put("nivel", continuo ? nivelContinuo : 0); j.put("largura", imgW); j.put("altura", imgH); j.put("motivo", nomeModo() + " · som: " + motivo); } catch (Exception ignore) {}
        final String caminho = "/api/aovivo/" + Uri.encode(fonte) + "/medidas";
        Api.FILA.execute(() -> { try { Api.chamar(Ajustes.servidor(this), Ajustes.token(this), "POST", caminho, j); } catch (Exception ignore) {} });
    }
    private final Runnable vigiaSom = new Runnable() {
        @Override public void run() {
            if (player == null || isDestroyed()) return;
            h.postDelayed(this, 2000);
            long agora = android.os.SystemClock.uptimeMillis();
            boolean tocando = aberto && somLigado && !emLigacao && !rapidoNaTela && player.getPlayWhenReady()
                && player.getPlaybackState() == androidx.media3.common.Player.STATE_READY;
            // somEm = 0: esta transmissão ainda não teve som (a placa pode estar sem som mesmo)
            if (!tocando || somEm == 0 || agora - somEm < 2500) somPulos = 0; else somPulos++;
            if (somPulos >= 3 && agora - somReabertoEm > somEsperaReabrir) {
                // se reabrir não resolver, tenta cada vez menos (até 10 min), para não cortar a imagem à toa
                somEsperaReabrir = agora - somReabertoEm < 2 * somEsperaReabrir ? Math.min(somEsperaReabrir * 2, 600_000) : 60_000;
                somReabertoEm = agora; somPulos = 0;
                contarSom("parou, reabrindo");
                tocarHls();
            } else if (tocando && somEm > 0 && agora - somContadoEm > 60_000) {
                somContadoEm = agora;
                contarSom("ok, pico " + somPico * 100 / 32767 + "%");
                somPico = 0;
            }
        }
    };

    // 2.0.41: medidas do Estável no log (adb logcat -s PlayNoAr): esperas por falta de dados, quadros jogados fora pelo
    // decodificador, qualidade em uso, banda estimada, reserva e ritmo do desenho.
    private int estEsperas, estJogados; private long estEsperaMs, estEsperaDesde, estBanda;
    private final Runnable medirEstavel = new Runnable() {
        @Override public void run() {
            if (player == null || isDestroyed()) return;
            h.postDelayed(this, 10000);
            androidx.media3.common.Format f = player.getVideoFormat();
            Log.i(TAG, "estável: esperas " + estEsperas + " (" + estEsperaMs + " ms) jogados " + estJogados
                + " formato " + (f == null ? "-" : f.width + "x" + f.height + " " + f.bitrate / 1000 + "k " + f.codecs)
                + " banda " + estBanda / 1000 + "k reserva " + (player.getBufferedPosition() - player.getCurrentPosition())
                + " ms atrás " + player.getCurrentLiveOffset() + " ms desenho t" + (projetor != null ? projetor.ritmo.ler() : "-")
                + (rapidoNaTela ? " (ao vivo na tela)" : ""));
            estEsperas = 0; estJogados = 0; estEsperaMs = 0;
        }
    };

    private void tocarHls() {
        if (player == null || !aberto) return;
        h.removeCallbacks(tentarDeNovo);
        if (continuo) {
            // 1080p a 2,2 Mb/s em H.264 (degrau 2); a 720p (degrau 3) a perda de nitidez aparecia
            int nivel = nivelContinuo;
            jaTocou = false;
            player.setMediaItem(new androidx.media3.common.MediaItem.Builder()
                .setUri(Ajustes.servidor(this) + "/api/aovivo/" + Uri.encode(fonte) + "/continuo.mp4?nivel=" + nivel)
                .setMimeType(androidx.media3.common.MimeTypes.VIDEO_MP4).build());
            player.prepare();
            h.removeCallbacks(segurarAtraso); h.postDelayed(segurarAtraso, 1000);
            return;
        }
        String url = Ajustes.servidor(this) + "/api/aovivo/" + Uri.encode(fonte) + "/hls/master.m3u8";
        androidx.media3.common.MediaItem m = new androidx.media3.common.MediaItem.Builder()
            .setUri(url)
            .setMimeType(androidx.media3.common.MimeTypes.APPLICATION_M3U8)
            // uns 6 s atrás do vivo: é a reserva contra as quedas da internet
            .setLiveConfiguration(new androidx.media3.common.MediaItem.LiveConfiguration.Builder()
                .setTargetOffsetMs(6000).setMinOffsetMs(3000).setMaxOffsetMs(15000).build())
            .build();
        player.setMediaItem(m);
        player.prepare();
    }

    // ---------- 2.0.41: Ao vivo contínuo, 1080p ou 720p sozinho ----------
    // Começa em 1080p (degrau 2, 2,2 Mb/s). Desce para 720p (degrau 3, 1,6 Mb/s) só com a internet ruim de verdade:
    // uma parada de 4 s ou mais, ou 3 paradas em 90 s (uma parada curta, sozinha, não desce). Volta ao 1080p depois de
    // 5 min sem nenhuma parada; se a volta não aguentar (desce de novo em menos de 3 min), a próxima tentativa espera o
    // dobro (até 20 min). Cada troca reabre a transmissão (uns 2 s de imagem parada), por isso elas são raras.
    private int nivelContinuo = 2;
    private boolean jaTocou;
    private long esperaDesde, ultimaEspera, trocouEm, subirApos = 5 * 60_000L;
    private final java.util.ArrayDeque<Long> paradas = new java.util.ArrayDeque<>();
    private void esperou(long ms) {
        long agora = android.os.SystemClock.uptimeMillis();
        ultimaEspera = agora;
        paradas.addLast(agora);
        while (!paradas.isEmpty() && agora - paradas.peekFirst() > 90_000) paradas.pollFirst();
        Log.i(TAG, "ao vivo: parou " + ms + " ms (" + paradas.size() + " em 90 s) a " + (nivelContinuo == 2 ? "1080p" : "720p"));
        if (nivelContinuo != 2 || ms < 4000 && paradas.size() < 3) return;
        if (agora - trocouEm < 3 * 60_000L) subirApos = Math.min(subirApos * 2, 20 * 60_000L); // a volta ao 1080p não aguentou
        trocarNivel(3, "internet fraca");
    }
    private void conferirSubida() {
        if (nivelContinuo != 3) return;
        long agora = android.os.SystemClock.uptimeMillis();
        if (agora - trocouEm < subirApos || agora - ultimaEspera < subirApos) return;
        trocarNivel(2, "internet boa há " + subirApos / 60_000 + " min");
    }
    private void trocarNivel(int n, String motivo) {
        Log.i(TAG, "ao vivo: " + (n == 2 ? "sobe para 1080p" : "desce para 720p") + " (" + motivo + ")");
        nivelContinuo = n;
        trocouEm = android.os.SystemClock.uptimeMillis();
        paradas.clear();
        tocarHls();
    }

    private String nomeModo() { return continuo ? "Ao vivo" : "Estável"; }

    // Contínuo: a reserva fica entre 1,5 e 2,5 s (o que segura as oscilações do 4G sem atrasar demais). Abaixo de 1 s o
    // player anda 8% mais devagar até juntar 1,5 s; depois de uma queda da internet o que estava parado chega de uma
    // vez e a reserva cresce: acima de 2,5 s ele anda 8% mais rápido até voltar a 1,8 s. O som não muda de tom.
    private float ritmo = 1f;
    private final Runnable segurarAtraso = new Runnable() {
        @Override public void run() {
            if (player == null || !continuo || isDestroyed()) return;
            h.postDelayed(this, 500);
            if (player.getPlaybackState() != androidx.media3.common.Player.STATE_READY) return;
            conferirSubida();
            long reserva = player.getBufferedPosition() - player.getCurrentPosition();
            float quer = ritmo;
            if (reserva < 1000) quer = 0.92f;
            else if (reserva > 2500) quer = 1.08f;
            else if (ritmo < 1f && reserva >= 1500 || ritmo > 1f && reserva <= 1800) quer = 1f;
            if (quer != ritmo) { ritmo = quer; player.setPlaybackSpeed(quer); Log.i(TAG, "ao vivo: reserva " + reserva + " ms, ritmo " + quer); }
        }
    };

    private String textoSinc() {
        long ms = adiantoUs / 1000;
        return ms == 0 ? "Sincronia: 0" : "Sincronia: " + (ms < 1000 ? "0," + (ms / 100) : (ms / 1000) + "," + (ms % 1000 / 100)) + " s";
    }

    /** Próximo valor de sincronia (volta ao 0 depois do maior). Vale na hora, sem reconectar. */
    private void alternarSinc() {
        int atual = (int) (adiantoUs / 1000), prox = SINCRONIAS[0];
        for (int i = 0; i < SINCRONIAS.length; i++) if (SINCRONIAS[i] == atual) { prox = SINCRONIAS[(i + 1) % SINCRONIAS.length]; break; }
        adiantoUs = prox * 1000L;
        getSharedPreferences("play", MODE_PRIVATE).edit().putInt("aovivo.sincronia", prox).apply();
        Icones.rotular(botaoSinc, R.drawable.ic_sincronia, textoSinc());
        if (!estavel) js("window.calivix && calivix.sincronia(" + prox / 1000.0 + ")");
        if (receptor != null) receptor.sincronia(prox);
        if (rapido != null) rapido.sincronia(prox);
        android.widget.Toast.makeText(this, prox == 0 ? "Imagem e som como chegam do servidor." : "Som " + textoSinc().substring(11) + " depois, para ficar junto da imagem.", android.widget.Toast.LENGTH_SHORT).show();
    }

    private void alternarModo() {
        // 2.0.41: alterna entre o Ao vivo contínuo e o Estável (os dois pelo mesmo player)
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.estavel", true).putBoolean("aovivo.continuo", !continuo).apply();
        recreate();
    }

    // ---------- 2.0.41: Estável com o controle aberto ----------
    // O Estável chega uns segundos atrasado: a TV parecia não responder aos botões. Com o controle aberto, uma conexão
    // Ao vivo (reserva curta) abre por baixo; quando a imagem dela chega, ela assume a tela e o som, sem parar a
    // imagem. O player do Estável continua carregando, mudo e sem tela; ao fechar o controle ele volta na hora, perto do
    // vivo. Antes a tela inteira era refeita nas duas trocas (a transmissão cortava).
    private android.view.Surface entradaPlayer;
    private ReceptorAoVivo rapido;
    private boolean rapidoNaTela;
    private int hlsW, hlsH;

    // 2.0.41: a conexão abre na primeira tecla (ou com o controle aberto) e assume a tela quando a imagem chega. Abrir
    // já ao mostrar os botões deixava os botões lentos ao toque e engasgava o Estável na box.
    private boolean querRapido;
    // 2.0.41: desligado. Trocar entre Estável e Ao vivo durante o uso do controle atrapalhava assistir; a box usa um
    // modo por vez (ver continuo).
    private static final boolean HIBRIDO = false;
    private long rapidoDesde, teclouEm;
    private int rapW, rapH;

    private void iniciarRapido() {
        if (!HIBRIDO) return;
        if (rapido != null) { if (querRapido && rapW > 0) mostrarRapido(rapW, rapH); return; }
        if (!estavel || player == null || entradaPlayer == null || !aberto) {
            Log.i(TAG, "controle: ao vivo não abriu (estável " + estavel + ", player " + (player != null) + ", entrada " + (entradaPlayer != null) + ", aberto " + aberto + ")");
            return;
        }
        if (!ReceptorAoVivo.preparar(this)) { Log.i(TAG, "controle: WebRTC indisponível"); return; }
        Log.i(TAG, "controle: abrindo o ao vivo" + (querRapido ? " (tecla)" : " (botões na tela)"));
        quadroAntes = 0; android.view.Choreographer.getInstance().postFrameCallback(vigiaQuadros);
        rapidoDesde = android.os.SystemClock.uptimeMillis();
        final ReceptorAoVivo r = new ReceptorAoVivo(this, fonte, null, projetor, new ReceptorAoVivo.Ouvinte() {
            @Override public void estado(String m) { if (rapidoNaTela) avisar(m); }
            @Override public void tamanho(int w, int hh) { rapW = w; rapH = hh; if (querRapido) mostrarRapido(w, hh); }
            @Override public void sair() {}
        });
        rapido = r;
        r.reservaQuadros = 1;
        r.leve = true;
        r.som(false);
        r.sincronia((int) (adiantoUs / 1000));
        r.iniciar();
    }

    private void mostrarRapido(int w, int hh) {
        if (rapido == null || player == null) return;
        if (rapidoNaTela) { titulo.setText(nome + " · No Ar · Ao vivo (controle) · " + w + "×" + hh); return; }
        long ag = android.os.SystemClock.uptimeMillis();
        Log.i(TAG, "controle: ao vivo na tela (" + w + "x" + hh + ", conexão " + (ag - rapidoDesde) + " ms, tecla há " + (teclouEm > 0 ? (ag - teclouEm) + " ms" : "-") + ")");
        player.setVideoSurface(null); // espera o player soltar a entrada
        Log.i(TAG, "controle: soltar a entrada levou " + (android.os.SystemClock.uptimeMillis() - ag) + " ms");
        rapidoNaTela = true;
        faixaSom(); // a faixa de som do Estável sai enquanto o Ao vivo tem a tela (ver faixaSom)
        // o Estável segue na qualidade normal por baixo: na volta ele já tem reserva boa (antes, com a qualidade mais
        // leve, a volta trocava de qualidade e engasgava)
        rapido.ligarSuperficie(entradaPlayer);
        rapido.som(somLigado && !emLigacao);
        avisar(null);
        titulo.setText(nome + " · No Ar · Ao vivo (controle) · " + w + "×" + hh);
    }

    // Botões na tela (com o controle fechado): passam para o Ao vivo enquanto são usados e voltam ao Estável 15 s
    // depois do último toque.
    private final Runnable voltarEstavel = () -> { if (painel == null) pararRapido(true); };
    // medida (2.0.41): intervalos longos entre quadros da linha principal (a tela do app e os botões travam)
    private long quadroAntes;
    private int travadas; private long piorTravada;
    private final android.view.Choreographer.FrameCallback vigiaQuadros = new android.view.Choreographer.FrameCallback() {
        @Override public void doFrame(long t) {
            long ms = quadroAntes > 0 ? (t - quadroAntes) / 1_000_000 : 0;
            quadroAntes = t;
            if (ms > 100) { travadas++; piorTravada = Math.max(piorTravada, ms); }
            if (rapido != null) android.view.Choreographer.getInstance().postFrameCallback(this);
            else { if (travadas > 0) Log.i(TAG, "controle: linha principal travou " + travadas + "x (pior " + piorTravada + " ms)"); travadas = 0; piorTravada = 0; quadroAntes = 0; }
        }
    };

    private void usouBotoes() {
        if (!estavel || !HIBRIDO) return;
        teclouEm = android.os.SystemClock.uptimeMillis();
        Log.i(TAG, "controle: tecla (ao vivo " + (rapidoNaTela ? "na tela" : rapido != null ? "conectando" : "fechado") + ")");
        querRapido = true;
        iniciarRapido();
        h.removeCallbacks(voltarEstavel);
        if (painel == null) h.postDelayed(voltarEstavel, 15000);
    }


    /** Fecha a conexão Ao vivo do controle; com voltar, o player do Estável retoma a tela perto do vivo. */
    private void pararRapido(boolean voltar) {
        final ReceptorAoVivo r = rapido;
        if (r == null) return;
        rapido = null;
        final boolean naTela = rapidoNaTela;
        Log.i(TAG, "controle: fecha o ao vivo" + (naTela ? " e volta ao Estável" : ""));
        querRapido = false; rapW = rapH = 0;
        rapidoNaTela = false;
        // 2.0.41: fechar o WebRTC fora da linha principal. Numa ligação o som do WebRTC fica preso e o fechamento
        // esperava por ele: a imagem parava e o app acabava fechando por erro uns 20 s depois.
        final boolean[] feito = {false};
        final Runnable devolver = () -> {
            if (feito[0]) return;
            feito[0] = true;
            new Thread(() -> { try { r.liberar(); } catch (Throwable ignore) {} }, "libera-aovivo").start();
            if (projetor != null && hlsW > 0) projetor.video(hlsW, hlsH, 1f);
            if (projetor != null) projetor.suavizar(false, 0);
            if (player == null || isDestroyed()) return;
            long t0 = android.os.SystemClock.uptimeMillis();
            player.setVideoSurface(entradaPlayer);
            Log.i(TAG, "controle: devolver a entrada levou " + (android.os.SystemClock.uptimeMillis() - t0) + " ms");
            aplicarSom();
            renovarSomEstavel();
            // volta uns 3,5 s atrás do fim da reserva: dentro do que já foi baixado (sem esperar a internet) e repetindo
            // menos do que já apareceu no Ao vivo
            if (voltar) {
                long agora = player.getCurrentPosition(), alvo = player.getBufferedPosition() - 3500;
                if (alvo > agora + 500) player.seekTo(alvo);
            }
            if (hlsW > 0) titulo.setText(nome + " · No Ar · " + nomeModo() + " · " + hlsW + "×" + hlsH);
        };
        new Thread(() -> {
            try { r.som(false); r.parar(); } catch (Throwable ignore) {}
            if (!naTela) {
                try { r.liberar(); } catch (Throwable ignore) {}
                h.post(this::renovarSomEstavel);
                return;
            }
            try { r.soltarSuperficie(() -> h.post(devolver)); } catch (Throwable e) { h.post(devolver); }
        }, "fecha-aovivo").start();
        // se o WebRTC não soltar a tela em 1,5 s, o Estável volta assim mesmo
        if (naTela) h.postDelayed(devolver, 1500);
    }


    /** A página da placa, numa tela virtual (ninguém vê direto: o Projetor copia para as telas de verdade). */
    private final class Pagina extends android.app.Presentation {
        Pagina(Context c, android.view.Display d) { super(c, d); }

        @Override
        protected void onCreate(Bundle b) {
            super.onCreate(b);
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE);
            web = criarWeb(getContext(), new Ponte());
            setContentView(web);
            carregar();
        }
    }

    /** Uma tela de verdade (a do carro ou a dos monitores) que recebe a imagem do Projetor. */
    private android.view.SurfaceView telaDoProjetor(Context c) {
        android.view.SurfaceView sv = new android.view.SurfaceView(c);
        sv.getHolder().addCallback(new android.view.SurfaceHolder.Callback() {
            @Override public void surfaceCreated(android.view.SurfaceHolder s) {}
            @Override public void surfaceChanged(android.view.SurfaceHolder s, int f, int w, int hh) { if (projetor != null) projetor.adicionar(s.getSurface(), w, hh); }
            @Override public void surfaceDestroyed(android.view.SurfaceHolder s) { if (projetor != null) projetor.remover(s.getSurface()); }
        });
        return sv;
    }

    private int dp(float v) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics())); }

    private TextView pilula(int icone, String t) { return Icones.pilula(this, icone, t); }

    /** O endereço da página que mostra a placa (a sessão da box vai junto, para o servidor deixar entrar). */
    static String endereco(Context c, String fonte, boolean mudo, boolean recorte) {
        return Ajustes.servidor(c) + "/app/noar.html?fonte=" + Uri.encode(fonte) + "&t=" + Uri.encode(Ajustes.token(c))
            + "&mudo=" + (mudo ? 1 : 0) + "&recorte=" + (recorte ? 1 : 0);
    }

    /**
     * 2.0.18: WebView cujo teclado da box abre por cima da tela (sem o modo de tela cheia do Android deitado, que
     * mostra o texto numa janela branca separada e esconde o campo e a imagem).
     */
    static final class Web extends WebView {
        Web(Context c) { super(c); }
        @Override public android.view.inputmethod.InputConnection onCreateInputConnection(android.view.inputmethod.EditorInfo ei) {
            android.view.inputmethod.InputConnection ic = super.onCreateInputConnection(ei);
            ei.imeOptions |= android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI | android.view.inputmethod.EditorInfo.IME_FLAG_NO_FULLSCREEN;
            return ic;
        }
        /** Painel do controle: o campo de texto da página recebe o foco e o teclado da box aparece (ou some). */
        void teclado(boolean on) {
            android.view.inputmethod.InputMethodManager imm = (android.view.inputmethod.InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
            if (on) { requestFocus(); if (imm != null) imm.showSoftInput(this, 0); }
            else if (imm != null) imm.hideSoftInputFromWindow(getWindowToken(), 0);
        }
    }

    /** Painel do controle remoto (Calivix Remote) ao lado da imagem: aceita o toque e o teclado da box. */
    static Web criarPainel(Context c, Object ponte) {
        Web w = (Web) criarWeb(c, ponte);
        w.setBackgroundColor(0xf20b1022);
        w.setFocusable(true);
        w.setFocusableInTouchMode(true); // sem isto o campo de texto da página não pega o foco e o teclado não abre
        return w;
    }

    static WebView criarWeb(Context c, Object ponte) {
        WebView w = new Web(c);
        w.setBackgroundColor(Color.BLACK);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false); // a imagem e o som começam sozinhos
        s.setCacheMode(WebSettings.LOAD_NO_CACHE);
        w.setWebViewClient(new WebViewClient());
        w.setWebChromeClient(new WebChromeClient());
        if (ponte != null) w.addJavascriptInterface(ponte, "CalivixBox");
        w.setFocusable(false);
        return w;
    }

    private void montarTela() {
        raiz = new FrameLayout(this);
        raiz.setBackgroundColor(Color.BLACK);
        telaPrincipal = telaDoProjetor(this);
        raiz.addView(telaPrincipal, new FrameLayout.LayoutParams(-1, -1));
        // um toque na imagem mostra os botões
        View toque = new View(this);
        toque.setOnClickListener(v -> alternarTudo());
        raiz.addView(toque, new FrameLayout.LayoutParams(-1, -1));

        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        topo.setPadding(dp(12), dp(10), dp(12), dp(24));
        topo.setBackground(new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM, new int[] {0xcc000000, 0x00000000}));
        TextView voltar = pilula(R.drawable.ic_voltar, "Voltar");
        voltar.setOnClickListener(v -> finish());
        topo.addView(voltar);
        titulo = new TextView(this);
        titulo.setTextColor(Color.WHITE);
        titulo.setTextSize(16);
        titulo.setSingleLine(true);
        titulo.setPadding(dp(14), 0, dp(14), 0);
        titulo.setText(nome + " · No Ar");
        topo.addView(titulo, new LinearLayout.LayoutParams(0, -2, 1));
        botaoSom = pilula(R.drawable.ic_som, "Som");
        botaoSom.setOnClickListener(v -> alternarSom());
        adicionar(topo, botaoSom);
        botaoFaixas = pilula(R.drawable.ic_faixas, "Faixas");
        botaoFaixas.setOnClickListener(v -> alternarFaixas());
        adicionar(topo, botaoFaixas);
        botaoMon = pilula(R.drawable.ic_monitores, "Monitores");
        botaoMon.setVisibility(View.GONE); // só aparece com monitores ligados na saída HDMI
        botaoMon.setOnClickListener(v -> alternarMonitores());
        adicionar(topo, botaoMon);
        botaoModo = pilula(R.drawable.ic_modo, estavel ? "Modo: " + nomeModo() : "Modo: Ao vivo");
        botaoModo.setOnClickListener(v -> alternarModo());
        adicionar(topo, botaoModo);
        botaoSinc = pilula(R.drawable.ic_sincronia, textoSinc());
        botaoSinc.setOnClickListener(v -> alternarSinc());
        // nos dois modos: no Estável a imagem adianta pelo relógio do player; no Ao vivo a página atrasa o som
        adicionar(topo, botaoSinc);
        botaoCtl = pilula(R.drawable.ic_controle, "Controle remoto");
        botaoCtl.setOnClickListener(v -> { if (painel == null) abrirControle(); else fecharControle(); });
        adicionar(topo, botaoCtl);
        TextView qual = pilula(R.drawable.ic_ajustes, "Qualidade");
        qual.setOnClickListener(v -> abrirQualidade());
        topo.addView(qual);
        TextView botaoMini = pilula(R.drawable.ic_miniatura, "Miniatura");
        botaoMini.setOnClickListener(v -> Miniatura.entrar(this, imgW, imgH));
        LinearLayout.LayoutParams lpMini = new LinearLayout.LayoutParams(-2, -2);
        lpMini.leftMargin = dp(8);
        topo.addView(botaoMini, lpMini);
        Miniatura.botao(this, botaoMini);
        barra = topo;
        raiz.addView(topo, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));

        estado = new TextView(this);
        estado.setTextColor(Color.WHITE);
        estado.setTextSize(17);
        estado.setGravity(Gravity.CENTER);
        estado.setPadding(dp(18), dp(12), dp(18), dp(12));
        estado.setBackgroundColor(0xaa000000);
        estado.setVisibility(View.GONE);
        raiz.addView(estado, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        // botões semitransparentes sobre a imagem (as teclas do controle desta placa)
        botoes = new BotoesNativos(this, raiz, barra, fonte, fonte, this::botoesSumiram, this::botoesSemControle);
        botoes.aoUsar = this::usouBotoes;
        setContentView(raiz);
        atualizarBotoes();
    }

    private void adicionar(LinearLayout l, View v) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(8);
        l.addView(v, lp);
    }

    private void telaCheia() {
        getWindow().setDecorFitsSystemWindows(false);
        WindowInsetsController w = getWindow().getInsetsController();
        if (w != null) { w.hide(WindowInsets.Type.systemBars()); w.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE); }
    }


    // 2.0.15: barra de cima e botões na tela andam juntos. Um toque: se algo estiver na tela (os botões, ou só a
    // barra quando não há controle para a fonte), esconde tudo; senão mostra tudo. Com os botões na tela, quem
    // esconde a barra é o relógio deles (escondeu), para os dois sumirem ao mesmo tempo.
    private boolean semControle;
    private void esconderTudo() { h.removeCallbacks(esconderBarra); barra.setVisibility(View.GONE); if (botoes != null) botoes.esconder(); }
    private void alternarTudo() {
        boolean algo = botoes != null && !semControle ? botoes.visiveis() : barra.getVisibility() == View.VISIBLE;
        if (algo) { esconderTudo(); return; }
        mostrarBarra();
        
        if (botoes != null) { semControle = false; h.removeCallbacks(esconderBarra); botoes.mostrar(); } // sem controle, a página avisa e a barra volta ao relógio dela
    }
    private void botoesSumiram() { h.removeCallbacks(esconderBarra); barra.setVisibility(View.GONE); if (painel == null && !rapidoNaTela) pararRapido(false); }
    private void botoesSemControle() { semControle = true; mostrarBarra(); if (painel == null && !rapidoNaTela) pararRapido(false); }
    private final Runnable esconderBarra = () -> barra.setVisibility(View.GONE);
    private void mostrarBarra() {
        barra.setVisibility(View.VISIBLE);
        h.removeCallbacks(esconderBarra);
        h.postDelayed(esconderBarra, 4000);
    }

    private void avisar(String t) { estado.setText(t); estado.setVisibility(t == null || t.isEmpty() ? View.GONE : View.VISIBLE); }

    /** Recados da página (estado da conexão e tamanho da imagem). */
    private final class Ponte {
        @JavascriptInterface public void estado(String m) { h.post(() -> avisar(m)); }
        /** Faixas pretas da fonte: fração cortada de cada lado. */
        @JavascriptInterface public void recorte(double fx, double fy) { if (projetor != null) projetor.recorte((float) fx, (float) fy); }
        @JavascriptInterface public void tocando(int w, int hh) { h.post(() -> NoAr.this.tocando(w, hh)); }
    }

    /** A imagem chegou (ou mudou de tamanho). */
    private void tocando(int w, int hh) {
        imgW = w; imgH = hh;
        usarTamanho(w, hh);
        if (receptor != null) return; // o título mostra os quadros que chegam à tela (contarQuadros)
        JSONObject modo = dados.optJSONObject("modo");
        titulo.setText(nome + " · No Ar · " + w + "×" + hh + (modo != null ? " · " + Math.round(modo.optDouble("fps")) + " fps" : ""));
    }

    /** WebRTC nativo: o título mostra quantos quadros por segundo chegam de fato à tela. */
    private final Runnable contarQuadros = new Runnable() {
        @Override public void run() {
            if (receptor == null || !aberto) return;
            h.postDelayed(this, 2000);
            long q = receptor.mostrados(), agora = android.os.SystemClock.uptimeMillis();
            if (medidoEm > 0 && imgW > 0) {
                long fps = Math.round((q - mostradosAntes) * 1000.0 / Math.max(1, agora - medidoEm));
                titulo.setText(nome + " · No Ar · " + imgW + "×" + imgH + " · " + fps + " q/s");
            }
            mostradosAntes = q; medidoEm = agora;
        }
    };


    /** A tela virtual fica do tamanho da imagem que chega (no máximo 1920 de largura): nada é ampliado nem perde nitidez. */
    private void usarTamanho(int w, int hh) {
        if (w <= 0 || hh <= 0 || projetor == null) return;
        projetor.video(w, hh, 1f);
        if (w > 1920) { hh = Math.round(hh * 1920f / w); w = 1920; }
        w &= ~1; hh &= ~1;
        if (virtual == null || (w == virtW && hh == virtH)) return;
        virtW = w; virtH = hh;
        final int fw = w, fh = hh;
        projetor.zerarEspera();
        projetor.tamanhoEntrada(w, hh, () -> { if (virtual != null && fw == virtW && fh == virtH) { virtual.resize(fw, fh, DPI_VIRTUAL); projetor.zerarEspera(); } });
    }

    // ---------- miniatura (picture-in-picture) ----------
    private boolean mini, parado;

    @Override
    public void onPictureInPictureModeChanged(boolean em, android.content.res.Configuration c) {
        super.onPictureInPictureModeChanged(em, c);
        mini = em;
        if (painel != null) painel.setVisibility(em ? View.GONE : View.VISIBLE);
        if (em) { h.removeCallbacks(esconderBarra); barra.setVisibility(View.GONE); }
        else if (parado) finish(); // fechou a miniatura no X
    }
    private int imgW, imgH; // tamanho da imagem que chega (proporção da miniatura)

    /** Home com a imagem chegando: vai para a miniatura, como no YouTube. */
    @Override protected void onUserLeaveHint() { super.onUserLeaveHint(); if (imgW > 0) Miniatura.entrar(this, imgW, imgH); }

    /** Aberto de novo pela miniatura, sem a lista por baixo: voltar leva ao catálogo em vez de fechar o app. */
    @Override
    public void finish() {
        if (isTaskRoot() && !mini && !parado) startActivity(new Intent(this, Inicio.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP));
        super.finish();
    }

    @Override
    protected void onStart() {
        super.onStart();
        parado = false;
        aberto = true;
        carregar();
        if (painel != null) { querRapido = true; iniciarRapido(); }
        vigiarLigacao(true);
        getSystemService(android.hardware.display.DisplayManager.class).registerDisplayListener(aoMudarTelas, h);
        abrirMonitores();
        mostrarBarra();
        h.removeCallbacks(vigia); religadas = 0; h.postDelayed(vigia, 2000);
    }

    @Override
    protected void onStop() {
        aberto = false;
        vigiarLigacao(false);
        getSystemService(android.hardware.display.DisplayManager.class).unregisterDisplayListener(aoMudarTelas);
        fecharMonitores();
        // fecha a conexão (o servidor desliga a placa quando ninguém mais está vendo)
        if (web != null) {
            web.evaluateJavascript("window.calivix && calivix.fechar()", null);
            web.loadUrl("about:blank");
        }
        h.removeCallbacks(tentarDeNovo);
        h.removeCallbacks(vigia);
        h.removeCallbacks(contarQuadros); medidoEm = 0;
        if (receptor != null) receptor.parar();
        pararRapido(false);
        if (player != null) { player.stop(); player.clearMediaItems(); }
        imgW = imgH = 0;
        super.onStop();
        parado = true;
        if (mini) finish(); // miniatura fechada
    }

    @Override
    protected void onDestroy() {
        try { unregisterReceiver(nivelTeste); } catch (Exception ignore) {}
        try { if (pagina != null) pagina.dismiss(); } catch (Exception ignore) {}
        try { if (web != null) web.destroy(); } catch (Exception ignore) {}
        try { if (painel != null) painel.destroy(); } catch (Exception ignore) {}
        if (botoes != null) botoes.liberar();
        if (virtual != null) virtual.release();
        if (rapido != null) { rapido.liberar(); rapido = null; }
        if (player != null) player.release();
        if (receptor != null) receptor.liberar();
        if (projetor != null) projetor.liberar();
        super.onDestroy();
    }


    // ---------- controle remoto (Calivix Remote) ----------
    // Teclado físico completo ligado (USB ou Bluetooth; o controle da TV não conta): a página mostra, embaixo de
    // cada botão, a tecla do teclado que o aciona.
    static String temTeclado(android.content.Context c) {
        return c.getResources().getConfiguration().keyboard == android.content.res.Configuration.KEYBOARD_QWERTY ? "&teclado=1" : "";
    }
    // A página controle.html do servidor num painel à direita; com ele aberto, a imagem fica sem a reserva de
    // 300 ms do modo automático (a TV responde aos botões na hora).
    private void abrirControle() {
        if (painel != null) return;
        painel = criarPainel(this, new PonteControle());
        raiz.addView(painel, raiz.indexOfChild(barra), new FrameLayout.LayoutParams(dp(360), -1, Gravity.END));
        painel.loadUrl(Ajustes.servidor(this) + "/app/controle.html?t=" + Uri.encode(Ajustes.token(this)) + "&placa=" + Uri.encode(fonte) + "&nome=" + Uri.encode(nome == null ? "" : nome) + temTeclado(this));
        js("window.calivix && calivix.rapido(true)");
        Icones.rotular(botaoCtl, R.drawable.ic_controle, "Controle remoto ✓");
        margemBarra(dp(360));
        margemImagem(dp(360));
        if (botoes != null) botoes.margemDireita(dp(360));
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.controle", true).apply();
        // no Estável: a imagem passa para o Ao vivo (responde na hora) assim que ele chegar, sem parar
        querRapido = true;
        iniciarRapido();
    }
    private void fecharControle() {
        if (painel == null) return;
        raiz.removeView(painel);
        try { painel.destroy(); } catch (Exception ignore) {}
        painel = null;
        js("window.calivix && calivix.rapido(false)");
        Icones.rotular(botaoCtl, R.drawable.ic_controle, "Controle remoto");
        margemBarra(0);
        margemImagem(0);
        if (botoes != null) botoes.margemDireita(0);
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.controle", false).apply();
        pararRapido(true);
    }
    /** A imagem da tela da box encolhe (mantendo a proporção) para o painel ficar ao lado, sem cobrir nada. */
    private void margemImagem(int m) {
        if (telaPrincipal == null) return;
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) telaPrincipal.getLayoutParams();
        lp.rightMargin = m; telaPrincipal.setLayoutParams(lp);
    }
    /** A barra de cima fica só sobre a imagem (o painel ocupa a direita). */
    private void margemBarra(int m) {
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) barra.getLayoutParams();
        lp.rightMargin = m; barra.setLayoutParams(lp);
    }
    private final class PonteControle {
        @JavascriptInterface public void fecharControle() { h.post(NoAr.this::fecharControle); }
        @JavascriptInterface public void teclado(boolean on) { h.post(() -> { if (painel != null) painel.teclado(on); }); }
    }

    private void js(String s) { if (web != null) web.evaluateJavascript(s, null); }

    private void atualizarBotoes() {
        boolean temSom = dados.optBoolean("temSom") && (dados.optJSONObject("ajustes") == null || dados.optJSONObject("ajustes").optBoolean("som", true));
        botaoSom.setVisibility(temSom ? View.VISIBLE : View.GONE);
        Icones.rotular(botaoSom, somLigado ? R.drawable.ic_som : R.drawable.ic_sem_som, somLigado ? "Som" : "Sem som");
        Icones.rotular(botaoFaixas, R.drawable.ic_faixas, faixas ? "Faixas: cortar" : "Faixas: manter");
    }

    // 2.0.41: ligação atendida pela box. Antes o som parado segurava o relógio do player e a imagem congelava; na volta
    // ela continuava de onde parou, atrasada. Agora a faixa de som sai durante a ligação (a imagem segue no vivo) e volta
    // no fim.
    private boolean emLigacao;
    private android.media.AudioManager.OnModeChangedListener aoMudarModo;
    private static boolean modoLigacao(int m) {
        return m == android.media.AudioManager.MODE_IN_CALL || m == android.media.AudioManager.MODE_IN_COMMUNICATION
            || m == android.media.AudioManager.MODE_RINGTONE || m == 4 /* MODE_CALL_SCREENING */;
    }
    // a central do carro faz a ligação sem avisar o Android: o que se vê é a saída de som parada. Fora da ligação, o
    // sinal é o player pronto e com reserva, mas sem andar (o relógio dele é o som); durante a ligação, um silêncio de
    // teste (SondaSom) mostra quando a saída volta. A sonda só existe na ligação: como segunda faixa de som o tempo todo,
    // ela deixava o No Ar mudo na box.
    private boolean ligacaoModo, ligacaoSaida;
    private final SondaSom sonda = new SondaSom();
    private long posAntes = -1, paradoMs;
    private final Runnable vigiaSaida = new Runnable() {
        @Override public void run() {
            if (!aberto) return;
            h.postDelayed(this, 500);
            if (!ligacaoSaida) {
                boolean tocando = player != null && player.getPlayWhenReady() && player.getPlaybackState() == androidx.media3.common.Player.STATE_READY;
                long pos = tocando ? player.getCurrentPosition() : -1;
                // 2.0.51: só com reserva. Sem ela, quem parou foi a internet, e o No Ar ficava mudo como numa ligação
                boolean comReserva = tocando && player.getTotalBufferedDuration() > 700;
                paradoMs = tocando && posAntes >= 0 && Math.abs(pos - posAntes) < 50 && comReserva ? paradoMs + 500 : 0;
                posAntes = pos;
                if (paradoMs >= 1000) { ligacaoSaida = true; paradoMs = 0; sonda.iniciar(); Log.i(TAG, "ligação: saída de som parada"); }
            } else if (sonda.andando()) { ligacaoSaida = false; sonda.parar(); posAntes = -1; }
            else sonda.insistir(); // 2.0.51: a sonda que não abriu (ou morreu) deixava o No Ar mudo até sair dele
            ligacao(ligacaoModo || ligacaoSaida);
        }
    };
    private void vigiarLigacao(boolean ligar) {
        h.removeCallbacks(vigiaSaida);
        if (!ligar) { sonda.parar(); ligacaoSaida = false; } else { posAntes = -1; paradoMs = 0; h.postDelayed(vigiaSaida, 1500); }
        if (android.os.Build.VERSION.SDK_INT < 31) return;
        android.media.AudioManager am = getSystemService(android.media.AudioManager.class);
        if (am == null) return;
        if (!ligar) { if (aoMudarModo != null) am.removeOnModeChangedListener(aoMudarModo); aoMudarModo = null; return; }
        if (aoMudarModo == null) {
            aoMudarModo = m -> h.post(() -> { ligacaoModo = modoLigacao(m); ligacao(ligacaoModo || ligacaoSaida); });
            am.addOnModeChangedListener(getMainExecutor(), aoMudarModo);
        }
        ligacaoModo = modoLigacao(am.getMode());
        ligacao(ligacaoModo);
    }
    private volatile boolean semSaidaDeSom; // lido pela saída de som do player (outra linha de execução)
    private void ligacao(boolean em) {
        if (em == emLigacao) return;
        emLigacao = em;
        semSaidaDeSom = em;
        Log.i(TAG, "ligação: " + (em ? "começou" : "acabou"));
        contarSom("ligação " + (em ? "começou" : "acabou") + (ligacaoModo ? " (Android)" : ligacaoSaida ? " (saída parada)" : ""));
        if (em && rapido != null) pararRapido(true); // o WebRTC prende o som numa ligação: volta ao Estável
        faixaSom();
        aplicarSom();
        // se mesmo assim ficou para trás (a imagem parou um tempo), volta para perto do vivo
        if (!em && player != null && player.isCurrentMediaItemLive() && player.getCurrentLiveOffset() > 12_000) player.seekToDefaultPosition();
    }
    /** Liga ou tira a faixa de som do player do Estável. A box só faz soar uma faixa de som do app: quando a do Ao vivo
     *  do controle abria e depois fechava, a do Estável continuava tocando mas ficava muda até ser recriada. Por isso
     *  ela sai enquanto o Ao vivo tem a tela (e na ligação) e volta nova depois. */
    private void faixaSom() {
        if (player == null) return;
        boolean tirar = rapidoNaTela; // na ligação a faixa fica (ver semSaidaDeSom)
        androidx.media3.common.TrackSelectionParameters t = player.getTrackSelectionParameters();
        if (t.disabledTrackTypes.contains(androidx.media3.common.C.TRACK_TYPE_AUDIO) == tirar) return;
        player.setTrackSelectionParameters(t.buildUpon().setTrackTypeDisabled(androidx.media3.common.C.TRACK_TYPE_AUDIO, tirar).build());
    }
    /** Recria a faixa de som do Estável depois que o som do Ao vivo fechou: a faixa do WebRTC, mesmo muda (o Ao vivo
     *  conectando por baixo), deixava a do Estável sem som na box até ser recriada. */
    private void renovarSomEstavel() {
        h.postDelayed(() -> {
            if (player == null || rapido != null || isDestroyed()) return;
            player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
                .setTrackTypeDisabled(androidx.media3.common.C.TRACK_TYPE_AUDIO, true).build());
            h.postDelayed(() -> { if (player != null && rapido == null) { player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
                .setTrackTypeDisabled(androidx.media3.common.C.TRACK_TYPE_AUDIO, false).build()); faixaSom(); } }, 200);
        }, 500);
    }
    private void aplicarSom() {
        boolean s = somLigado && !emLigacao;
        if (!estavel) js("window.calivix && calivix.som(" + s + ")");
        if (player != null) player.setVolume(s && !rapidoNaTela ? 1f : 0f);
        if (receptor != null) receptor.som(s);
        if (rapido != null && rapidoNaTela) rapido.som(s);
    }

    private void alternarSom() {
        somLigado = !somLigado;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.som", somLigado).apply();
        aplicarSom();
        atualizarBotoes();
        mostrarBarra();
    }

    private void alternarFaixas() {
        faixas = !faixas;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.recorte", faixas).apply();
        js("window.calivix && calivix.recorte(" + faixas + ")");
        if ((estavel || receptor != null) && projetor != null) projetor.medirFaixas(faixas);
        atualizarBotoes();
        mostrarBarra();
    }

    private void abrirQualidade() {
        // a lista de qualidades vem do servidor junto com as placas
        Api.pedir(this, "GET", "/api/aovivo", null, j -> {
            org.json.JSONArray fs = j.optJSONArray("fontes");
            for (int i = 0; fs != null && i < fs.length(); i++) {
                JSONObject f = fs.optJSONObject(i);
                if (fonte.equals(f.optString("id"))) {
                    CentralAoVivo.qualidade(this, j, f, r -> {
                        dados = r; nome = r.optString("nome", nome); atualizarBotoes();
                        // reconecta já com a qualidade nova (sem esperar a imagem antiga parar)
                        h.postDelayed(() -> { js("window.calivix && calivix.religar()"); if (receptor != null) receptor.religar(); if (player != null) { imgW = 0; tocarHls(); } }, 1500);
                    });
                    return;
                }
            }
        }, (m, st) -> android.widget.Toast.makeText(this, m, android.widget.Toast.LENGTH_LONG).show());
    }

    // ---------- monitores (saída HDMI): modo Moldura ----------
    private final android.hardware.display.DisplayManager.DisplayListener aoMudarTelas = new android.hardware.display.DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int id) { h.postDelayed(NoAr.this::abrirMonitores, 1500); }
        @Override public void onDisplayRemoved(int id) { if (monitor != null && monitor.getDisplay().getDisplayId() == id) fecharMonitores(); else atualizarBotaoMon(); }
        @Override public void onDisplayChanged(int id) {}
    };

    private void abrirMonitores() {
        atualizarBotaoMon();
        if (!aberto || monitor != null || !Ajustes.moldura(this)) return;
        android.view.Display d = Espelhos.acharMonitor(this);
        if (d == null) return;
        try {
            monitor = new Monitor(this, d);
            monitor.show();
            avisarCarro(true);
            h.postDelayed(renovar, 5000);
        } catch (Exception e) { Log.w(TAG, "monitores", e); monitor = null; }
        atualizarBotaoMon();
    }

    private void fecharMonitores() {
        h.removeCallbacks(renovar);
        if (monitor != null) { monitor.dismiss(); monitor = null; avisarCarro(false); }
        atualizarBotaoMon();
    }

    private void alternarMonitores() {
        boolean ligar = monitor == null;
        Ajustes.moldura(this, ligar);
        if (ligar) abrirMonitores(); else fecharMonitores();
        mostrarBarra();
    }

    private void atualizarBotaoMon() {
        if (botaoMon == null) return;
        botaoMon.setVisibility(Espelhos.acharMonitor(this) != null ? View.VISIBLE : View.GONE);
        Icones.rotular(botaoMon, R.drawable.ic_monitores, monitor != null ? "Monitores: ligados" : "Monitores: desligados");
    }

    private final Runnable renovar = new Runnable() {
        @Override public void run() { if (monitor != null) { avisarCarro(true); h.postDelayed(this, 5000); } }
    };

    private void avisarCarro(boolean ativa) {
        sendBroadcast(new Intent("com.calivix.play.MOLDURA").setPackage("com.calivix.carro").putExtra("ativa", ativa));
    }

    /** A tela dos monitores: a mesma imagem (o Projetor copia), do maior tamanho que couber. */
    private final class Monitor extends android.app.Presentation {
        Monitor(Context c, android.view.Display d) { super(c, d); }

        @Override
        protected void onCreate(Bundle b) {
            super.onCreate(b);
            FrameLayout r = new FrameLayout(getContext());
            r.setBackgroundColor(Color.BLACK);
            r.addView(telaDoProjetor(getContext()), new FrameLayout.LayoutParams(-1, -1));
            setContentView(r);
        }
    }
}
