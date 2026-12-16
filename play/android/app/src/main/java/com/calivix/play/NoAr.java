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
    private TextView titulo, estado, botaoSom, botaoFaixas, botaoMon;
    private View barra;
    private FrameLayout raiz;
    // 2.0.34: WebRTC nativo (o decodificador entrega direto ao Projetor); a página noar.html fica só de reserva,
    // se a biblioteca não carregar nesta box (ou com a preferência aovivo.web ligada, para comparar)
    private ReceptorAoVivo receptor;
    private boolean nativo;
    private long mostradosAntes, medidoEm;
    private Web painel; // controle remoto (Calivix Remote), ao lado da imagem
    private BotoesNaTela botoes; // botões semitransparentes sobre a imagem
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
        somLigado = getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.som", true);
        faixas = getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.recorte", true);
        // 2.0.4: o Ao vivo passa a ser o padrão na box (som e imagem juntos, controle quase na hora); quem estava
        // no Estável passa uma vez para o Ao vivo. Depois disso vale a escolha do usuário no botão de modo.
        android.content.SharedPreferences pr0 = getSharedPreferences("play", MODE_PRIVATE);
        if (!pr0.getBoolean("aovivo.padraoAoVivo", false))
            pr0.edit().putBoolean("aovivo.padraoAoVivo", true).putBoolean("aovivo.estavel", false).remove("aovivo.estavelAntes").remove("aovivo.manterEstavel").apply();
        estavel = pr0.getBoolean("aovivo.estavel", false);
        // 0,7 s por padrão: na box o som chega antes da imagem (o usuário mediu esse valor)
        adiantoUs = getSharedPreferences("play", MODE_PRIVATE).getInt("aovivo.sincronia", 700) * 1000L;
        android.content.SharedPreferences pr = getSharedPreferences("play", MODE_PRIVATE);
        if (estavel && pr.getBoolean("aovivo.controle", false) && !pr.getBoolean("aovivo.manterEstavel", false)) {
            // abre com o controle: já começa no Ao vivo (volta ao Estável quando o controle fechar)
            estavel = false;
            pr.edit().putBoolean("aovivo.estavel", false).putBoolean("aovivo.estavelAntes", true).apply();
        }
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
        @Override public void onReceive(Context c, Intent i) { if (receptor != null) receptor.nivel(i.getIntExtra("n", 0)); }
    };

    /** O Projetor está pronto: cria a tela virtual que desenha nele e abre a página nela. */
    private void entradaPronta(android.view.Surface entrada) {
        if (isDestroyed() || entrada == null) return;
        if (estavel) { criarPlayer(entrada); carregar(); return; }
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
            .setBufferDurationsMs(4_000, 30_000, 1_500, 2_500)
            .build();
        player = new androidx.media3.exoplayer.ExoPlayer.Builder(this)
            .setMediaSourceFactory(new androidx.media3.exoplayer.source.DefaultMediaSourceFactory(http))
            .setLoadControl(carga)
            .setRenderersFactory(new androidx.media3.exoplayer.DefaultRenderersFactory(this) {
                // o relógio do player é o do som: somar o adianto faz cada quadro aparecer antes, junto do som
                @Override protected androidx.media3.exoplayer.audio.AudioSink buildAudioSink(Context c, boolean f, boolean p) {
                    androidx.media3.exoplayer.audio.AudioSink s = super.buildAudioSink(c, f, p);
                    if (s == null) return null;
                    return new androidx.media3.exoplayer.audio.ForwardingAudioSink(s) {
                        @Override public long getCurrentPositionUs(boolean fim) {
                            long t = super.getCurrentPositionUs(fim);
                            return t == CURRENT_POSITION_NOT_SET ? t : t + adiantoUs;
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
                projetor.video(v.width, v.height, v.pixelWidthHeightRatio);
                imgW = v.width; imgH = v.height;
                titulo.setText(nome + " · No Ar · Estável · " + v.width + "×" + v.height);
            }
            @Override public void onPlaybackStateChanged(int st) {
                if (st == androidx.media3.common.Player.STATE_READY) avisar(null);
                else if (st == androidx.media3.common.Player.STATE_BUFFERING && imgW == 0) avisar("Preparando a transmissão estável…");
            }
            @Override public void onPlayerError(@androidx.annotation.NonNull androidx.media3.common.PlaybackException e) {
                Log.w(TAG, "estável", e);
                if (e.errorCode == androidx.media3.common.PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
                    // ficou para trás do vivo (a internet parou por muito tempo): volta para perto do vivo
                    player.seekToDefaultPosition(); player.prepare(); return;
                }
                avisar("Sem conexão com o Umbrel.\nTentando de novo…");
                h.removeCallbacks(tentarDeNovo);
                h.postDelayed(tentarDeNovo, 3000);
            }
        });
        player.setPlayWhenReady(true);
    }

    private void tocarHls() {
        if (player == null || !aberto) return;
        h.removeCallbacks(tentarDeNovo);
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
        android.widget.Toast.makeText(this, prox == 0 ? "Imagem e som como chegam do Umbrel." : "Som " + textoSinc().substring(11) + " depois, para ficar junto da imagem.", android.widget.Toast.LENGTH_SHORT).show();
    }

    private void alternarModo() {
        // escolha do usuário: com o controle aberto, o Estável fica até fechar o controle
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.estavel", !estavel)
            .remove("aovivo.estavelAntes").putBoolean("aovivo.manterEstavel", painel != null && !estavel).apply();
        recreate();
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
        botaoModo = pilula(R.drawable.ic_modo, estavel ? "Modo: Estável" : "Modo: Ao vivo");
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
        botoes = new BotoesNaTela(this, raiz, barra, Ajustes.servidor(this) + "/app/botoes.html?t=" + Uri.encode(Ajustes.token(this)) + "&placa=" + Uri.encode(fonte), this::botoesSumiram, this::botoesSemControle);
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
    private void botoesSumiram() { h.removeCallbacks(esconderBarra); barra.setVisibility(View.GONE); }
    private void botoesSemControle() { semControle = true; mostrarBarra(); }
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
        getSystemService(android.hardware.display.DisplayManager.class).registerDisplayListener(aoMudarTelas, h);
        abrirMonitores();
        mostrarBarra();
        h.removeCallbacks(vigia); religadas = 0; h.postDelayed(vigia, 2000);
    }

    @Override
    protected void onStop() {
        aberto = false;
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
        if (player != null) player.release();
        if (receptor != null) receptor.liberar();
        if (projetor != null) projetor.liberar();
        super.onDestroy();
    }


    // ---------- controle remoto (Calivix Remote) ----------
    // A página controle.html do servidor num painel à direita; com ele aberto, a imagem fica sem a reserva de
    // 300 ms do modo automático (a TV responde aos botões na hora).
    private void abrirControle() {
        if (painel != null) return;
        android.content.SharedPreferences pr = getSharedPreferences("play", MODE_PRIVATE);
        // No modo Estável a imagem chega uns segundos depois: com o controle aberto, passa para o Ao vivo
        // (responde na hora) e volta para o Estável quando o controle fecha.
        if (estavel && !pr.getBoolean("aovivo.manterEstavel", false)) {
            pr.edit().putBoolean("aovivo.estavel", false).putBoolean("aovivo.estavelAntes", true).putBoolean("aovivo.controle", true).apply();
            android.widget.Toast.makeText(this, "Com o controle aberto, a imagem vai pelo modo Ao vivo, que responde na hora. Ao fechar o controle, volta para o Estável.", android.widget.Toast.LENGTH_LONG).show();
            recreate();
            return;
        }
        painel = criarPainel(this, new PonteControle());
        raiz.addView(painel, raiz.indexOfChild(barra), new FrameLayout.LayoutParams(dp(360), -1, Gravity.END));
        painel.loadUrl(Ajustes.servidor(this) + "/app/controle.html?t=" + Uri.encode(Ajustes.token(this)) + "&placa=" + Uri.encode(fonte) + "&nome=" + Uri.encode(nome == null ? "" : nome));
        js("window.calivix && calivix.rapido(true)");
        Icones.rotular(botaoCtl, R.drawable.ic_controle, "Controle remoto ✓");
        margemBarra(dp(360));
        margemImagem(dp(360));
        if (botoes != null) botoes.margemDireita(dp(360));
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.controle", true).apply();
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
        android.content.SharedPreferences pr = getSharedPreferences("play", MODE_PRIVATE);
        boolean volta = pr.getBoolean("aovivo.estavelAntes", false);
        pr.edit().putBoolean("aovivo.controle", false).remove("aovivo.manterEstavel").remove("aovivo.estavelAntes").apply();
        if (volta) { pr.edit().putBoolean("aovivo.estavel", true).apply(); recreate(); }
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

    private void alternarSom() {
        somLigado = !somLigado;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.som", somLigado).apply();
        js("window.calivix && calivix.som(" + somLigado + ")");
        if (player != null) player.setVolume(somLigado ? 1f : 0f);
        if (receptor != null) receptor.som(somLigado);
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
