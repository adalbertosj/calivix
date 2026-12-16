package com.calivix.play;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Presentation;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.hardware.display.DisplayManager;
import android.media.MediaCodecList;
import android.media.MediaFormat;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.TypedValue;
import android.view.Display;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;

import androidx.annotation.NonNull;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player.Listener;
import androidx.media3.common.VideoSize;
import androidx.media3.common.text.Cue;
import androidx.media3.common.text.CueGroup;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;

import org.json.JSONObject;

import java.util.Collections;
import java.util.Locale;

/**
 * Tela do vídeo. O ExoPlayer decodifica e o Projetor copia cada quadro para a tela do aparelho e, no modo
 * Moldura, para os monitores da saída HDMI. Qualidade automática: começa no original e, se a conexão engasgar,
 * desce para uma versão mais leve feita pelo servidor, do mesmo ponto.
 */
@UnstableApi
public class Player extends Activity {
    static final String VIDEO = "video", TITULO = "titulo";
    private static final String[] ESCADA = {Ajustes.ORIGINAL, "1080", "720", "480", "360"};
    /** Banda mínima (kbit/s) para cada versão do servidor, com folga para as oscilações do celular. */
    private static final int[][] NECESSARIO = {{1080, 9000}, {720, 4500}, {480, 2000}, {360, 0}};

    private final Handler h = new Handler(Looper.getMainLooper());
    private ExoPlayer player;
    private Projetor projetor;
    private Surface0 telaPrincipal;
    private Tela2 tela2;
    private Api.Video video;
    private String videoId, titulo;
    private String qualidadeAtual;      // "original", "1080"...
    private boolean automatica;
    private int legenda = -1;           // índice da legenda escolhida (-1 = sem)
    private long inicioMs;
    private TextView txtLegenda, txtTitulo, txtTempo, txtDuracao, btPlay, btQualidade, btLegenda, btMoldura, aviso;
    private SeekBar barra;
    private View controles;
    private boolean arrastando;
    private final java.util.ArrayDeque<Long> engasgos = new java.util.ArrayDeque<>();
    private long carregandoDesde;
    private boolean jaTocou;

    /** Superfície da tela principal (SurfaceView da atividade). */
    private static final class Surface0 { android.view.Surface s; int w, h; }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        videoId = getIntent().getStringExtra(VIDEO);
        titulo = getIntent().getStringExtra(TITULO);
        montarTela();
        telaCheia();
        projetor = new Projetor(this::comecar, h);
        Api.pedir(this, "GET", "/api/videos/" + videoId, null, j -> {
            video = Api.lerVideo(j);
            titulo = video.titulo; txtTitulo.setText(titulo);
            Api.Progresso p = Api.lerProgresso(j.optJSONObject("progresso"));
            if (p != null && !p.concluido && p.posicao > 15) {
                inicioMs = (long) ((p.posicao - 3) * 1000);
                avisar("Continuando de " + Api.tempo(p.posicao) + (p.aparelho.isEmpty() ? "" : " (assistido no " + p.aparelho + ")"));
            }
            escolherLegendaInicial();
            comecar(null);
        }, (m, st) -> { Toast.makeText(this, m, Toast.LENGTH_LONG).show(); finish(); });
    }

    /**
     * O Android pode reabrir o app direto no player (a última tela aberta), sem o catálogo por baixo.
     * Ao sair do player nesse caso (voltar, fim do vídeo ou vídeo que não existe mais), abre o catálogo
     * em vez de fechar o app.
     */
    @Override
    public void finish() {
        if (isTaskRoot() && !mini && !parado) startActivity(new Intent(this, Inicio.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP));
        super.finish();
    }

    // ---------- tela ----------

    private int dp(float v) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics())); }


    private void montarTela() {
        FrameLayout raiz = new FrameLayout(this);
        raiz.setBackgroundColor(Color.BLACK);
        SurfaceView sv = new SurfaceView(this);
        raiz.addView(sv, new FrameLayout.LayoutParams(-1, -1));
        telaPrincipal = new Surface0();
        sv.getHolder().addCallback(new SurfaceHolder.Callback() {
            @Override public void surfaceCreated(@NonNull SurfaceHolder s) {}
            @Override public void surfaceChanged(@NonNull SurfaceHolder s, int f, int w, int hh) {
                telaPrincipal.s = s.getSurface(); telaPrincipal.w = w; telaPrincipal.h = hh;
                if (projetor != null) projetor.adicionar(s.getSurface(), w, hh);
            }
            @Override public void surfaceDestroyed(@NonNull SurfaceHolder s) {
                if (projetor != null) projetor.remover(s.getSurface());
                telaPrincipal.s = null;
            }
        });

        txtLegenda = legendaView(this);
        FrameLayout.LayoutParams lpL = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        lpL.bottomMargin = dp(18);
        raiz.addView(txtLegenda, lpL);

        // controles (aparecem ao tocar; somem sozinhos)
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setBackgroundColor(0x99000000);
        c.setPadding(dp(16), dp(10), dp(16), dp(12));
        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        TextView voltar = Icones.pilula(this, R.drawable.ic_voltar, "Voltar");
        voltar.setOnClickListener(v -> finish());
        topo.addView(voltar);
        txtTitulo = new TextView(this);
        txtTitulo.setText(titulo); txtTitulo.setTextColor(Color.WHITE); txtTitulo.setTextSize(18);
        txtTitulo.setTypeface(Typeface.DEFAULT_BOLD); txtTitulo.setSingleLine(true);
        txtTitulo.setPadding(dp(14), 0, dp(14), 0);
        topo.addView(txtTitulo, new LinearLayout.LayoutParams(0, -2, 1));
        btQualidade = Icones.pilula(this, R.drawable.ic_ajustes, "Qualidade"); btQualidade.setOnClickListener(v -> menuQualidade());
        btLegenda = Icones.pilula(this, R.drawable.ic_legenda, "Legendas"); btLegenda.setOnClickListener(v -> menuLegendas());
        btMoldura = Icones.pilula(this, R.drawable.ic_monitores, "Moldura"); btMoldura.setOnClickListener(v -> alternarMoldura());
        TextView btMini = Icones.pilula(this, R.drawable.ic_miniatura, "Miniatura"); btMini.setOnClickListener(v -> entrarMini()); Miniatura.botao(this, btMini);
        topo.addView(btQualidade); topo.addView(espaco()); topo.addView(btLegenda); topo.addView(espaco()); topo.addView(btMoldura);
        if (btMini.getVisibility() == View.VISIBLE) { topo.addView(espaco()); topo.addView(btMini); }
        c.addView(topo);

        View meio = new View(this);
        c.addView(meio, new LinearLayout.LayoutParams(-1, 0, 1));
        meio.setOnClickListener(v -> mostrarControles(false));

        LinearLayout centro = new LinearLayout(this);
        centro.setGravity(Gravity.CENTER);
        TextView menos = Icones.pilula(this, R.drawable.ic_recuar, "10 s"); menos.setOnClickListener(v -> pular(-10000));
        btPlay = Icones.pilula(this, R.drawable.ic_pausar, "Pausar"); btPlay.setMinWidth(dp(120)); btPlay.setOnClickListener(v -> alternar());
        TextView mais = Icones.pilula(this, R.drawable.ic_avancar, "30 s"); mais.setOnClickListener(v -> pular(30000));
        centro.addView(menos); centro.addView(espaco()); centro.addView(btPlay); centro.addView(espaco()); centro.addView(mais);
        c.addView(centro);

        LinearLayout baixo = new LinearLayout(this);
        baixo.setGravity(Gravity.CENTER_VERTICAL);
        baixo.setPadding(0, dp(10), 0, 0);
        txtTempo = new TextView(this); txtTempo.setTextColor(Color.WHITE); txtTempo.setText("0:00");
        txtDuracao = new TextView(this); txtDuracao.setTextColor(Color.WHITE); txtDuracao.setText("0:00");
        barra = new SeekBar(this);
        barra.setMax(1000);
        barra.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar s, int p, boolean u) { if (u && player != null) txtTempo.setText(Api.tempo(p / 1000.0 * duracao())); }
            @Override public void onStartTrackingTouch(SeekBar s) { arrastando = true; h.removeCallbacks(esconder); }
            @Override public void onStopTrackingTouch(SeekBar s) {
                arrastando = false;
                if (player != null) player.seekTo((long) (s.getProgress() / 1000.0 * duracao() * 1000));
                mostrarControles(true);
            }
        });
        baixo.addView(txtTempo);
        baixo.addView(barra, new LinearLayout.LayoutParams(0, dp(40), 1));
        baixo.addView(txtDuracao);
        c.addView(baixo);
        controles = c;
        raiz.addView(c, new FrameLayout.LayoutParams(-1, -1));

        aviso = new TextView(this);
        aviso.setTextColor(Color.WHITE); aviso.setTextSize(15);
        aviso.setBackgroundResource(R.drawable.botao);
        aviso.setPadding(dp(16), dp(10), dp(16), dp(10));
        aviso.setVisibility(View.GONE);
        raiz.addView(aviso, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL));

        sv.setOnClickListener(v -> mostrarControles(true));
        raiz.setOnClickListener(v -> mostrarControles(true));
        setContentView(raiz);
        mostrarControles(true);
    }

    private View espaco() { View v = new View(this); v.setLayoutParams(new LinearLayout.LayoutParams(dp(8), 1)); return v; }

    static TextView legendaView(Context c) {
        TextView t = new TextView(c);
        t.setTextColor(Color.WHITE);
        t.setGravity(Gravity.CENTER);
        t.setShadowLayer(6, 0, 0, Color.BLACK);
        t.setBackgroundColor(0x66000000);
        t.setPadding(16, 4, 16, 4);
        t.setVisibility(View.GONE);
        return t;
    }

    private void telaCheia() {
        getWindow().setDecorFitsSystemWindows(false);
        WindowInsetsController w = getWindow().getInsetsController();
        if (w != null) {
            w.hide(WindowInsets.Type.systemBars());
            w.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        }
    }

    private final Runnable esconder = () -> controles.setVisibility(View.GONE);

    private void mostrarControles(boolean sim) {
        h.removeCallbacks(esconder);
        if (sim && controles.getVisibility() == View.VISIBLE && player != null && player.isPlaying()) sim = false;
        controles.setVisibility(sim ? View.VISIBLE : View.GONE);
        if (sim && player != null && player.isPlaying()) h.postDelayed(esconder, 4000);
        atualizarBotoes();
    }

    private void avisar(String t) {
        aviso.setText(t); aviso.setVisibility(View.VISIBLE);
        h.removeCallbacks(tirarAviso); h.postDelayed(tirarAviso, 4500);
    }
    private final Runnable tirarAviso = () -> aviso.setVisibility(View.GONE);

    // ---------- reprodução ----------

    private android.view.Surface entrada;

    /** Chamado quando o projetor está pronto (entrada != null) e quando os dados do vídeo chegam. */
    private void comecar(android.view.Surface e) {
        if (e != null) entrada = e;
        if (entrada == null || video == null || player != null) return;
        String q = Ajustes.qualidade(this);
        automatica = Ajustes.AUTO.equals(q);
        if (automatica && qualidadeAtual == null) {
            // mede a conexão antes de escolher (o hotspot do celular na estrada pode ter bem menos que o vídeo pede)
            qualidadeAtual = "medindo";
            final String url = Ajustes.servidor(this) + "/api/videos/" + videoId + "/arquivo", tok = Ajustes.token(this);
            Api.FILA.execute(() -> { int kbps = medirBanda(url, tok); h.post(() -> { qualidadeAtual = escolher(kbps); comecar(null); }); });
            return;
        }
        if ("medindo".equals(qualidadeAtual)) return;
        if (!automatica) qualidadeAtual = q;
        if (Ajustes.ORIGINAL.equals(qualidadeAtual) && !tocaDireto()) {
            qualidadeAtual = "1080";
            avisar("Este arquivo não toca direto neste aparelho: usando a versão 1080p do servidor");
        }
        criarPlayer();
        tocar(inicioMs);
        abrirMoldura();
        h.post(relogio);
        h.postDelayed(salvar, 10000);
    }

    private void criarPlayer() {
        DefaultHttpDataSource.Factory http = new DefaultHttpDataSource.Factory()
                .setDefaultRequestProperties(Collections.singletonMap("Authorization", "Bearer " + Ajustes.token(this)))
                .setConnectTimeoutMs(10000).setReadTimeoutMs(30000).setAllowCrossProtocolRedirects(true);
        // buffer grande: aguenta as quedas do 4G no carro
        DefaultLoadControl carga = new DefaultLoadControl.Builder()
                .setBufferDurationsMs(30_000, 180_000, 2_000, 4_000)
                .setPrioritizeTimeOverSizeThresholds(true)
                .build();
        player = new ExoPlayer.Builder(this)
                .setMediaSourceFactory(new DefaultMediaSourceFactory(http))
                .setLoadControl(carga)
                .setSeekBackIncrementMs(10000).setSeekForwardIncrementMs(30000)
                .build();
        player.setVideoSurface(entrada);
        player.addListener(new Listener() {
            @Override public void onVideoSizeChanged(@NonNull VideoSize v) { projetor.video(v.width, v.height, v.pixelWidthHeightRatio); }
            @Override public void onCues(@NonNull CueGroup g) { mostrarLegenda(g); }
            @Override public void onIsPlayingChanged(boolean tocando) { atualizarBotoes(); if (!tocando) salvarProgresso(); else mostrarControles(false); }
            @Override public void onPlaybackStateChanged(int s) { aoMudarEstado(s); }
            @Override public void onPlayerError(@NonNull PlaybackException e) { aoErro(e); }
        });
        player.setPlayWhenReady(true);
    }

    private void tocar(long posMs) {
        String base = "/api/videos/" + videoId;
        MediaItem.Builder m = new MediaItem.Builder();
        if (Ajustes.ORIGINAL.equals(qualidadeAtual)) m.setUri(Uri.parse(Ajustes.servidor(this) + base + "/arquivo"));
        else m.setUri(Uri.parse(Ajustes.servidor(this) + base + "/hls/" + qualidadeAtual + "/index.m3u8")).setMimeType(MimeTypes.APPLICATION_M3U8);
        if (legenda >= 0) {
            Api.Legenda l = video.legendas.get(legenda);
            m.setSubtitleConfigurations(Collections.singletonList(
                    new MediaItem.SubtitleConfiguration.Builder(Uri.parse(Ajustes.servidor(this) + base + "/legendas/" + l.i + ".vtt"))
                            .setMimeType(MimeTypes.TEXT_VTT).setLanguage(l.idioma.isEmpty() ? null : l.idioma)
                            .setSelectionFlags(C.SELECTION_FLAG_DEFAULT).build()));
        }
        player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, legenda < 0).setPreferredTextLanguage(null).setSelectUndeterminedTextLanguage(true).build());
        player.setMediaItem(m.build(), Math.max(0, posMs));
        player.prepare();
        jaTocou = false;
        engasgos.clear();
        atualizarBotoes();
    }

    /** Baixa um pedaço do original por até ~4 s e devolve a velocidade em kbit/s (0 se falhar). */
    private static int medirBanda(String url, String token) {
        try {
            java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
            c.setRequestProperty("Authorization", "Bearer " + token);
            c.setRequestProperty("Range", "bytes=0-3999999");
            c.setConnectTimeout(6000); c.setReadTimeout(6000);
            java.io.InputStream in = c.getInputStream();
            byte[] buf = new byte[65536];
            long t0 = SystemClock.elapsedRealtime(), lido = 0; int n;
            // o primeiro pedaço inclui o tempo de resposta; conta a partir dele
            if ((n = in.read(buf)) > 0) t0 = SystemClock.elapsedRealtime();
            while (SystemClock.elapsedRealtime() - t0 < 4000 && (n = in.read(buf)) > 0) lido += n;
            in.close(); c.disconnect();
            long ms = Math.max(1, SystemClock.elapsedRealtime() - t0);
            return (int) (lido * 8 / ms);
        } catch (Exception e) { return 0; }
    }

    private String escolher(int kbps) {
        int taxa = video.duracao > 0 ? (int) (video.tamanho * 8 / video.duracao / 1000) : 99999;
        String q;
        if (tocaDireto() && kbps > taxa * 1.6) q = Ajustes.ORIGINAL;
        else {
            q = "360";
            for (int[] n : NECESSARIO) if ((n[0] <= video.altura + 8 || n[0] == 360) && kbps >= n[1]) { q = String.valueOf(n[0]); break; }
        }
        if (!Ajustes.ORIGINAL.equals(q)) avisar("Conexão de " + (kbps >= 1000 ? (kbps / 1000) + " Mbit/s" : kbps + " kbit/s") + ": tocando em " + Ajustes.nomeQualidade(q));
        return q;
    }

    private void trocarQualidade(String q, String porque) {
        if (player == null) return;
        long pos = player.getCurrentPosition();
        qualidadeAtual = q;
        tocar(pos);
        if (porque != null) avisar(porque);
    }

    private void aoMudarEstado(int s) {
        if (s == androidx.media3.common.Player.STATE_READY) { jaTocou = true; carregandoDesde = 0; }
        if (s == androidx.media3.common.Player.STATE_BUFFERING && !jaTocou && carregandoDesde == 0) carregandoDesde = SystemClock.elapsedRealtime();
        if (s == androidx.media3.common.Player.STATE_BUFFERING && jaTocou) {
            carregandoDesde = SystemClock.elapsedRealtime();
            long agora = carregandoDesde;
            engasgos.addLast(agora);
            while (!engasgos.isEmpty() && agora - engasgos.peekFirst() > 90_000) engasgos.removeFirst();
            if (automatica && engasgos.size() >= 3) descer();
        }
        if (s == androidx.media3.common.Player.STATE_ENDED) {
            salvarProgresso();
            finish();
        }
    }

    /** Qualidade automática: a conexão não está dando conta, desce um degrau. */
    private void descer() {
        for (int i = 0; i < ESCADA.length - 1; i++) {
            if (ESCADA[i].equals(qualidadeAtual)) {
                trocarQualidade(ESCADA[i + 1], "Conexão lenta: mudando para " + Ajustes.nomeQualidade(ESCADA[i + 1]));
                return;
            }
        }
    }

    private void aoErro(PlaybackException e) {
        // o original não tocou neste aparelho (formato) ou a conexão caiu: tenta a versão do servidor
        if (Ajustes.ORIGINAL.equals(qualidadeAtual)) { trocarQualidade("1080", "Não deu para tocar o original: usando 1080p"); return; }
        avisar("Falha ao tocar: " + e.getErrorCodeName() + ". Tentando de novo…");
        long pos = player.getCurrentPosition();
        h.postDelayed(() -> { if (player != null) tocar(pos); }, 3000);
    }

    private final Runnable relogio = new Runnable() {
        @Override public void run() {
            if (player == null) return;
            double d = duracao();
            if (!arrastando && d > 0) {
                barra.setProgress((int) (player.getCurrentPosition() / 10.0 / d));
                barra.setSecondaryProgress((int) (player.getBufferedPosition() / 10.0 / d));
                txtTempo.setText(Api.tempo(player.getCurrentPosition() / 1000.0));
                txtDuracao.setText(Api.tempo(d));
            }
            // engasgo longo (>8 s parado carregando): desce a qualidade sem esperar outros
            if (automatica && carregandoDesde > 0 && SystemClock.elapsedRealtime() - carregandoDesde > (jaTocou ? 8000 : 12000)) { carregandoDesde = 0; descer(); }
            h.postDelayed(this, 500);
        }
    };

    private double duracao() {
        if (player != null && player.getDuration() > 0) return player.getDuration() / 1000.0;
        return video != null ? video.duracao : 0;
    }

    private void alternar() {
        if (player == null) return;
        if (player.isPlaying()) player.pause(); else player.play();
        mostrarControles(true);
    }

    private void pular(long ms) {
        if (player == null) return;
        player.seekTo(Math.max(0, player.getCurrentPosition() + ms));
        mostrarControles(true);
    }

    private void atualizarBotoes() {
        if (btPlay == null) return;
        boolean tocando = player != null && player.isPlaying();
        Icones.rotular(btPlay, tocando ? R.drawable.ic_pausar : R.drawable.ic_tocar, tocando ? "Pausar" : "Tocar");
        Icones.rotular(btQualidade, R.drawable.ic_ajustes, qualidadeAtual == null ? "Qualidade" : (automatica ? "Auto · " : "") + Ajustes.nomeQualidade(qualidadeAtual));
        Icones.rotular(btLegenda, R.drawable.ic_legenda, legenda < 0 ? "Sem legenda" : nomeLegenda(video.legendas.get(legenda)));
        btMoldura.setVisibility(Espelhos.acharMonitor(this) != null ? View.VISIBLE : View.GONE);
        Icones.rotular(btMoldura, R.drawable.ic_monitores, tela2 != null ? "Moldura: ligada" : "Moldura: desligada");
    }

    // ---------- legendas ----------

    private static String nomeLegenda(Api.Legenda l) {
        String i = l.idioma.toLowerCase(Locale.ROOT);
        String n = i.startsWith("pt") || i.equals("por") ? "Português" : i.startsWith("en") || i.equals("eng") ? "Inglês" : i.startsWith("es") || i.equals("spa") ? "Espanhol" : l.idioma.isEmpty() ? "Legenda" : l.idioma;
        return n + (l.tipo.equals("embutida") ? "" : " (arquivo)");
    }

    private void escolherLegendaInicial() {
        legenda = -1;
        if (!Ajustes.legendas(this) || video.legendas.isEmpty()) return;
        for (int i = 0; i < video.legendas.size(); i++) {
            String id = video.legendas.get(i).idioma.toLowerCase(Locale.ROOT);
            if (id.startsWith("pt") || id.equals("por")) { legenda = i; return; }
        }
        legenda = 0;
    }

    private void mostrarLegenda(CueGroup g) {
        StringBuilder sb = new StringBuilder();
        for (Cue c : g.cues) if (c.text != null) { if (sb.length() > 0) sb.append('\n'); sb.append(c.text); }
        String t = sb.toString();
        aplicarLegenda(txtLegenda, t, telaPrincipal.h);
        if (tela2 != null) aplicarLegenda(tela2.legenda, t, tela2.altura());
    }

    private void aplicarLegenda(TextView v, String t, int alturaTela) {
        if (v == null) return;
        v.setVisibility(t.isEmpty() ? View.GONE : View.VISIBLE);
        v.setText(t);
        if (alturaTela > 0) v.setTextSize(TypedValue.COMPLEX_UNIT_PX, alturaTela * Ajustes.tamanhoLegenda(this));
    }

    private void menuLegendas() {
        if (video == null) return;
        String[] itens = new String[video.legendas.size() + 3];
        itens[0] = "Sem legendas";
        for (int i = 0; i < video.legendas.size(); i++) itens[i + 1] = nomeLegenda(video.legendas.get(i));
        itens[itens.length - 2] = "Legenda maior";
        itens[itens.length - 1] = "Legenda menor";
        new AlertDialog.Builder(this).setTitle("Legendas").setItems(itens, (d, w) -> {
            if (w == itens.length - 2 || w == itens.length - 1) {
                float t = Ajustes.tamanhoLegenda(this) * (w == itens.length - 2 ? 1.15f : 0.87f);
                Ajustes.tamanhoLegenda(this, Math.max(0.025f, Math.min(0.12f, t)));
                return;
            }
            legenda = w - 1;
            Ajustes.legendas(this, legenda >= 0);
            if (player != null) tocar(player.getCurrentPosition());
            txtLegenda.setVisibility(View.GONE);
            if (tela2 != null) tela2.legenda.setVisibility(View.GONE);
        }).show();
    }

    private void menuQualidade() {
        new AlertDialog.Builder(this).setTitle("Qualidade").setItems(Ajustes.NOMES_QUALIDADE, (d, w) -> {
            String q = Ajustes.QUALIDADES[w];
            Ajustes.qualidade(this, q);
            automatica = Ajustes.AUTO.equals(q);
            String alvo = automatica ? qualidadeAtual : q;
            if (Ajustes.ORIGINAL.equals(alvo) && !tocaDireto()) { alvo = "1080"; avisar("Este arquivo não toca direto neste aparelho: usando 1080p"); }
            trocarQualidade(alvo, null);
        }).show();
    }

    // ---------- formato do arquivo original ----------

    /** O aparelho toca o arquivo original direto (sem conversão)? Confere se há decodificador para vídeo e áudio. */
    private boolean tocaDireto() {
        if (video == null) return false;
        String v = mimeVideo(video.vcodec), a = mimeAudio(video.acodec);
        if (v == null || (a == null && !video.acodec.isEmpty())) return false;
        return temDecodificador(v, video.largura, video.altura) && (a == null || temDecodificador(a, 0, 0));
    }

    private static String mimeVideo(String c) {
        switch (c) {
            case "h264": return MediaFormat.MIMETYPE_VIDEO_AVC;
            case "hevc": return MediaFormat.MIMETYPE_VIDEO_HEVC;
            case "vp9": return MediaFormat.MIMETYPE_VIDEO_VP9;
            case "vp8": return MediaFormat.MIMETYPE_VIDEO_VP8;
            case "av1": return MediaFormat.MIMETYPE_VIDEO_AV1;
            case "mpeg4": return MediaFormat.MIMETYPE_VIDEO_MPEG4;
            default: return null;
        }
    }

    private static String mimeAudio(String c) {
        switch (c) {
            case "aac": return MediaFormat.MIMETYPE_AUDIO_AAC;
            case "mp3": return MediaFormat.MIMETYPE_AUDIO_MPEG;
            case "opus": return MediaFormat.MIMETYPE_AUDIO_OPUS;
            case "vorbis": return MediaFormat.MIMETYPE_AUDIO_VORBIS;
            case "flac": return MediaFormat.MIMETYPE_AUDIO_FLAC;
            case "ac3": return MediaFormat.MIMETYPE_AUDIO_AC3;
            case "eac3": return MediaFormat.MIMETYPE_AUDIO_EAC3;
            default: return null;
        }
    }

    private static boolean temDecodificador(String mime, int w, int hh) {
        MediaFormat f = mime.startsWith("video/") ? MediaFormat.createVideoFormat(mime, Math.max(w, 16), Math.max(hh, 16))
                : MediaFormat.createAudioFormat(mime, 48000, 2);
        try { return new MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(f) != null; }
        catch (Exception e) { return false; }
    }

    // ---------- Moldura (monitores) ----------

    private void abrirMoldura() {
        if (!Ajustes.moldura(this)) return;
        Display d = Espelhos.acharMonitor(this);
        if (d == null || tela2 != null) return;
        try {
            tela2 = new Tela2(this, d);
            tela2.show();
            avisarCarro(true);
            h.postDelayed(renovar, 5000);
        } catch (Exception e) { tela2 = null; }
        atualizarBotoes();
    }

    private void fecharMoldura() {
        h.removeCallbacks(renovar);
        if (tela2 != null) { tela2.dismiss(); tela2 = null; avisarCarro(false); }
        atualizarBotoes();
    }

    private void alternarMoldura() {
        boolean ligar = tela2 == null;
        Ajustes.moldura(this, ligar);
        if (ligar) abrirMoldura(); else fecharMoldura();
    }

    private final Runnable renovar = new Runnable() {
        @Override public void run() { if (tela2 != null) { avisarCarro(true); h.postDelayed(this, 5000); } }
    };

    /** Avisa o Calivix Carro para tirar a janela do espelho da frente dos monitores (ou devolver). */
    private void avisarCarro(boolean ativa) {
        Intent i = new Intent("com.calivix.play.MOLDURA").setPackage("com.calivix.carro").putExtra("ativa", ativa);
        // quem exige a permissão é o receptor do Carro (o Play a tem); aqui não se exige nada de quem recebe
        sendBroadcast(i);
    }

    private final DisplayManager.DisplayListener aoMudarTelas = new DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int id) { h.postDelayed(Player.this::abrirMoldura, 1500); }
        @Override public void onDisplayRemoved(int id) { if (tela2 != null && tela2.getDisplay().getDisplayId() == id) fecharMoldura(); else atualizarBotoes(); }
        @Override public void onDisplayChanged(int id) {}
    };

    /** A tela dos monitores: só o vídeo (e a legenda), do maior tamanho que couber na proporção certa. */
    private final class Tela2 extends Presentation {
        TextView legenda;
        private SurfaceView sv;
        private int alt;

        Tela2(Context c, Display d) { super(c, d); }

        int altura() { return alt; }

        @Override
        protected void onCreate(Bundle b) {
            super.onCreate(b);
            FrameLayout r = new FrameLayout(getContext());
            r.setBackgroundColor(Color.BLACK);
            sv = new SurfaceView(getContext());
            r.addView(sv, new FrameLayout.LayoutParams(-1, -1));
            legenda = legendaView(getContext());
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
            lp.bottomMargin = 40;
            r.addView(legenda, lp);
            setContentView(r);
            sv.getHolder().addCallback(new SurfaceHolder.Callback() {
                @Override public void surfaceCreated(@NonNull SurfaceHolder s) {}
                @Override public void surfaceChanged(@NonNull SurfaceHolder s, int f, int w, int hh) { alt = hh; projetor.adicionar(s.getSurface(), w, hh); }
                @Override public void surfaceDestroyed(@NonNull SurfaceHolder s) { projetor.remover(s.getSurface()); }
            });
        }
    }

    // ---------- progresso (continuar em outro aparelho) ----------

    private final Runnable salvar = new Runnable() {
        @Override public void run() { if (player != null && player.isPlaying()) salvarProgresso(); h.postDelayed(this, 10000); }
    };

    private void salvarProgresso() {
        if (player == null || video == null || !jaTocou) return;
        try {
            JSONObject j = new JSONObject().put("posicao", player.getCurrentPosition() / 1000.0).put("duracao", duracao());
            Api.pedir(this, "PUT", "/api/progresso/" + videoId, j, null, null);
        } catch (Exception ignored) {}
    }

    // ---------- ciclo de vida ----------


    // ---------- miniatura (picture-in-picture) ----------
    private boolean mini, parado;

    @Override
    public void onPictureInPictureModeChanged(boolean em, android.content.res.Configuration c) {
        super.onPictureInPictureModeChanged(em, c);
        mini = em;
        if (em) { h.removeCallbacks(esconder); controles.setVisibility(View.GONE); aviso.setVisibility(View.GONE); }
        else if (parado) finish(); // fechou a miniatura no X
        // a legenda acompanha o tamanho novo da imagem (pequena na miniatura)
        h.postDelayed(() -> { if (txtLegenda.getVisibility() == View.VISIBLE) aplicarLegenda(txtLegenda, txtLegenda.getText().toString(), telaPrincipal.h); }, 400);
    }

    private void entrarMini() {
        VideoSize s = player != null ? player.getVideoSize() : null;
        if (s != null && s.width > 0) Miniatura.entrar(this, Math.round(s.width * s.pixelWidthHeightRatio), s.height);
        else Miniatura.entrar(this, 0, 0);
    }

    /** Home com o vídeo tocando: vai para a miniatura, como no YouTube. */
    @Override protected void onUserLeaveHint() { super.onUserLeaveHint(); if (player != null && player.isPlaying()) entrarMini(); }

    @Override protected void onStart() { super.onStart(); parado = false; getSystemService(DisplayManager.class).registerDisplayListener(aoMudarTelas, h); }

    @Override protected void onStop() {
        super.onStop();
        getSystemService(DisplayManager.class).unregisterDisplayListener(aoMudarTelas);
        salvarProgresso();
        if (player != null) player.pause();
        parado = true;
        if (mini) finish(); // miniatura fechada
    }

    @Override protected void onDestroy() {
        h.removeCallbacksAndMessages(null);
        fecharMoldura();
        if (player != null) { player.release(); player = null; }
        if (projetor != null) projetor.liberar();
        super.onDestroy();
    }

    @Override
    public boolean onKeyDown(int k, KeyEvent e) {
        switch (k) {
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE: case KeyEvent.KEYCODE_SPACE: case KeyEvent.KEYCODE_HEADSETHOOK: alternar(); return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY: if (player != null) player.play(); return true;
            case KeyEvent.KEYCODE_MEDIA_PAUSE: if (player != null) player.pause(); return true;
            case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD: case KeyEvent.KEYCODE_MEDIA_NEXT: pular(30000); return true;
            case KeyEvent.KEYCODE_MEDIA_REWIND: case KeyEvent.KEYCODE_MEDIA_PREVIOUS: pular(-10000); return true;
            case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER: if (controles.getVisibility() != View.VISIBLE) { mostrarControles(true); return true; } break;
        }
        return super.onKeyDown(k, e);
    }
}
