package com.calivix.play;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Aba "Ao vivo" da box: a imagem da placa de captura USB em tela cheia, com o menor atraso possível
 * (os quadros vão da placa direto para a tela). Os quadros MJPEG são decodificados por dois fios ao
 * mesmo tempo e sempre fica o mais novo: se a box atrasar, ela pula quadros em vez de acumular atraso.
 */
public class AoVivo extends Activity {
    private static final String TAG = "PlayAoVivo";
    // a box tem 4 núcleos rápidos: 4 decodificações de JPEG ao mesmo tempo
    private static final int DECODIFICADORES = 4;
    // chave nova: a escolha antiga (50 quadros) não vale mais como padrão
    private static final String CHAVE_MODO = "aovivo.modo2";
    private static final String ACAO_PERMISSAO = "com.calivix.play.PERMISSAO_USB";

    private final Handler h = new Handler(Looper.getMainLooper());
    private UsbManager um;
    private Uvc uvc;
    // telas onde a imagem aparece: 0 = a da box (Haval), 1 = monitores (saída HDMI, modo Moldura)
    private final android.view.Surface[] janelas = new android.view.Surface[TelaGl.TELAS];
    private final int[] janW = new int[TelaGl.TELAS], janH = new int[TelaGl.TELAS];
    private final boolean[] trocar = new boolean[TelaGl.TELAS];
    private final Recorte recorte = new Recorte();
    private Monitor monitor;
    private TextView botaoMon;
    private TextView titulo, estado, botaoRes, botaoSom;
    private SomUsb som;
    private boolean somLigado = true;
    private View barra;
    private boolean aberto;
    // 2.0.10: controle remoto ao lado da imagem, como no No Ar (com o controle padrão desta placa)
    private FrameLayout raiz;
    private NoAr.Web painel;
    private TextView botaoCtl;
    private String nomePlaca = "";
    private BotoesNaTela botoes;

    // quadro mais novo esperando decodificação
    private final Object trava = new Object();
    private byte[] pendente = new byte[0];
    private int pendenteTam;
    private long pendenteSeq, seqPego, seqDesenhado;
    private final Object travaDesenho = new Object();
    private final List<Thread> decodificadores = new ArrayList<>();
    private volatile boolean decodificando;
    private volatile int quadrosNoSegundo, fpsMostrado, recebidos;
    private volatile long tDec, tDes; private volatile int nDec;
    private long inicioSegundo;
    private Uvc.Modo modoAtual;
    private int intervaloAtual;


    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        um = (UsbManager) getSystemService(USB_SERVICE);
        montarTela();
        telaCheia();
    }

    private int dp(float v) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics())); }

    private void abrirControle() {
        if (painel != null || raiz == null) return;
        painel = NoAr.criarPainel(this, new PonteControle());
        raiz.addView(painel, raiz.indexOfChild(barra), new FrameLayout.LayoutParams(dp(360), -1, Gravity.END));
        String n = nomePlaca.isEmpty() ? "Na Mão" : nomePlaca;
        painel.loadUrl(Ajustes.servidor(this) + "/app/controle.html?t=" + android.net.Uri.encode(Ajustes.token(this))
                + "&fonte=" + android.net.Uri.encode("local:" + n) + "&nome=" + android.net.Uri.encode(n));
        Icones.rotular(botaoCtl, R.drawable.ic_controle, "Controle remoto ✓");
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) barra.getLayoutParams();
        lp.rightMargin = dp(360); barra.setLayoutParams(lp);
        if (botoes != null) botoes.margemDireita(dp(360));
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.controle", true).apply();
    }
    private void fecharControle() {
        if (painel == null) return;
        raiz.removeView(painel);
        try { painel.destroy(); } catch (Exception ignore) {}
        painel = null;
        Icones.rotular(botaoCtl, R.drawable.ic_controle, "Controle remoto");
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) barra.getLayoutParams();
        lp.rightMargin = 0; barra.setLayoutParams(lp);
        if (botoes != null) botoes.margemDireita(0);
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.controle", false).apply();
    }
    /** Botões semitransparentes sobre a imagem (as teclas do controle desta placa); criados no primeiro toque,
     *  quando o nome da placa já é conhecido. */
    private void criarBotoes() {
        if (botoes == null) {
            String n = nomePlaca.isEmpty() ? "Na Mão" : nomePlaca;
            botoes = new BotoesNaTela(this, raiz, barra, Ajustes.servidor(this) + "/app/botoes.html?t=" + android.net.Uri.encode(Ajustes.token(this)) + "&fonte=" + android.net.Uri.encode("local:" + n), this::botoesSumiram, this::botoesSemControle);
            if (painel != null) botoes.margemDireita(dp(360));
        }
    }
    private final class PonteControle {
        @android.webkit.JavascriptInterface public void fecharControle() { h.post(AoVivo.this::fecharControle); }
        @android.webkit.JavascriptInterface public void teclado(boolean on) { h.post(() -> { if (painel != null) painel.teclado(on); }); }
    }

    private TextView pilula(int icone, String t) { return Icones.pilula(this, icone, t); }

    private void montarTela() {
        raiz = new FrameLayout(this);
        raiz.setBackgroundColor(Color.BLACK);
        SurfaceView sv = new SurfaceView(this);
        raiz.addView(sv, new FrameLayout.LayoutParams(-1, -1));
        sv.getHolder().addCallback(new SurfaceHolder.Callback() {
            @Override public void surfaceCreated(SurfaceHolder s) {}
            @Override public void surfaceChanged(SurfaceHolder s, int f, int w, int hh) { usarJanela(0, s.getSurface(), w, hh); }
            @Override public void surfaceDestroyed(SurfaceHolder s) { usarJanela(0, null, 0, 0); }
        });
        sv.setOnClickListener(v -> alternarTudo());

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
        topo.addView(titulo, new LinearLayout.LayoutParams(0, -2, 1));
        somLigado = getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.som", true);
        botaoSom = pilula(somLigado ? R.drawable.ic_som : R.drawable.ic_sem_som, somLigado ? "Som" : "Sem som");
        botaoSom.setVisibility(View.GONE); // só aparece se a placa tiver som
        botaoSom.setOnClickListener(v -> alternarSom());
        LinearLayout.LayoutParams lpSom = new LinearLayout.LayoutParams(-2, -2);
        lpSom.rightMargin = dp(8);
        topo.addView(botaoSom, lpSom);
        botaoMon = pilula(R.drawable.ic_monitores, "Monitores");
        botaoMon.setVisibility(View.GONE); // só aparece com monitores ligados na saída HDMI
        botaoMon.setOnClickListener(v -> alternarMonitores());
        LinearLayout.LayoutParams lpMon = new LinearLayout.LayoutParams(-2, -2);
        lpMon.rightMargin = dp(8);
        topo.addView(botaoMon, lpMon);
        botaoCtl = pilula(R.drawable.ic_controle, "Controle remoto");
        botaoCtl.setOnClickListener(v -> { if (painel == null) abrirControle(); else fecharControle(); });
        LinearLayout.LayoutParams lpCtl = new LinearLayout.LayoutParams(-2, -2);
        lpCtl.rightMargin = dp(8);
        topo.addView(botaoCtl, lpCtl);
        botaoRes = pilula(R.drawable.ic_ajustes, "Resolução");
        botaoRes.setOnClickListener(v -> menuResolucao());
        topo.addView(botaoRes);
        TextView botaoMini = pilula(R.drawable.ic_miniatura, "Miniatura");
        botaoMini.setOnClickListener(v -> Miniatura.entrar(this, 0, 0));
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
        raiz.addView(estado, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));

        setContentView(raiz);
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
        criarBotoes(); // criados no primeiro toque, com o nome da placa já conhecido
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

    private void avisar(String t) { estado.setText(t); estado.setVisibility(t == null ? View.GONE : View.VISIBLE); }

    // ---------- placa: achar, pedir permissão, abrir ----------
    private final BroadcastReceiver usb = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            String a = i.getAction();
            if (UsbManager.ACTION_USB_DEVICE_DETACHED.equals(a)) {
                if (uvc != null) { fechar(); avisar("A placa de captura foi desligada.\nLigue-a de novo no USB."); }
            } else if (UsbManager.ACTION_USB_DEVICE_ATTACHED.equals(a) || ACAO_PERMISSAO.equals(a)) {
                h.postDelayed(AoVivo.this::abrir, 400);
            }
        }
    };


    // ---------- miniatura (picture-in-picture) ----------
    private boolean mini, parado;

    @Override
    public void onPictureInPictureModeChanged(boolean em, android.content.res.Configuration c) {
        super.onPictureInPictureModeChanged(em, c);
        mini = em;
        if (em) { h.removeCallbacks(esconderBarra); barra.setVisibility(View.GONE); }
        else if (parado) finish(); // fechou a miniatura no X
    }

    /** Home com a placa aberta: vai para a miniatura, como no YouTube. */
    @Override protected void onDestroy() { if (botoes != null) botoes.liberar(); super.onDestroy(); }
    @Override protected void onUserLeaveHint() { super.onUserLeaveHint(); if (uvc != null) Miniatura.entrar(this, 0, 0); }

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
        IntentFilter f = new IntentFilter();
        f.addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED);
        f.addAction(UsbManager.ACTION_USB_DEVICE_DETACHED);
        f.addAction(ACAO_PERMISSAO);
        registerReceiver(usb, f, RECEIVER_NOT_EXPORTED);
        getSystemService(android.hardware.display.DisplayManager.class).registerDisplayListener(aoMudarTelas, h);
        aberto = true;
        abrir();
        abrirMonitores();
    }

    @Override
    protected void onStop() {
        aberto = false;
        try { unregisterReceiver(usb); } catch (Exception ignore) {}
        getSystemService(android.hardware.display.DisplayManager.class).unregisterDisplayListener(aoMudarTelas);
        fecharMonitores();
        fechar();
        super.onStop();
        parado = true;
        if (mini) finish(); // miniatura fechada
    }

    private void abrir() {
        if (!aberto || uvc != null) return;
        // a placa escolhida em Ao vivo › Na Mão (ou a primeira, se ela não estiver mais ligada)
        UsbDevice d = null;
        String escolhida = getIntent().getStringExtra("dispositivo");
        for (UsbDevice x : Uvc.todas(um)) if (x.getDeviceName().equals(escolhida)) d = x;
        if (d == null) d = Uvc.procurar(um);
        if (d == null) { titulo.setText("Na Mão"); avisar("Ligue a placa de captura no USB da box."); mostrarBarra(); return; }
        titulo.setText(Uvc.nomeLocal(this, d));
        nomePlaca = Uvc.nomeLocal(this, d);
        if (getSharedPreferences("play", MODE_PRIVATE).getBoolean("aovivo.controle", false) && painel == null) abrirControle();
        if (checkSelfPermission(android.Manifest.permission.CAMERA) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            avisar("Permita o uso da câmera na mensagem do Android: é assim que ele chama a placa de captura.");
            requestPermissions(new String[] { android.Manifest.permission.CAMERA }, 1);
            return;
        }
        final UsbDevice placa = d;
        if (!um.hasPermission(d)) {
            avisar("Permita o uso da placa de captura na mensagem do Android.");
            Intent i = new Intent(ACAO_PERMISSAO).setPackage(getPackageName());
            um.requestPermission(d, PendingIntent.getBroadcast(this, 0, i, PendingIntent.FLAG_MUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
            return;
        }
        avisar("Abrindo a placa de captura…");
        new Thread(() -> {
            try {
                Uvc u = Uvc.abrir(um, placa);
                h.post(() -> {
                    if (!aberto) { u.fechar(); return; }
                    uvc = u;
                    escolherModoInicial();
                    ligar();
                });
            } catch (Exception e) {
                Log.e(TAG, "abrir", e);
                h.post(() -> avisar("Não deu para abrir a placa: " + e.getMessage()));
            }
        }, "uvc-abrir").start();
    }

    @Override
    public void onRequestPermissionsResult(int pedido, String[] perms, int[] res) {
        super.onRequestPermissionsResult(pedido, perms, res);
        if (res.length > 0 && res[0] == android.content.pm.PackageManager.PERMISSION_GRANTED) abrir();
        else avisar("Sem a permissão de câmera o Android não deixa o app usar a placa de captura.");
    }

    private boolean automatico;

    private void escolherModoInicial() {
        String salvo = getSharedPreferences("play", MODE_PRIVATE).getString(CHAVE_MODO, "");
        modoAtual = null;
        for (Uvc.Modo m : uvc.modos)
            for (int iv : m.intervalos)
                if (salvo.equals(chave(m, iv))) { modoAtual = m; intervaloAtual = iv; }
        automatico = modoAtual == null;
        if (automatico) escolherAutomatico();
    }

    /**
     * Escolha automática pela tela do carro: quantos quadros por segundo ela mostra (o Haval mostra 30; outras
     * centrais, 60) e quantos pixels de altura tem. Vale o modo cujo número de quadros a tela mostra por igual
     * (30 numa tela de 30; 60 numa de 60, que mostra cada quadro uma vez); entre esses, o mais nítido até 1080p.
     * 60 quadros só se a resolução ainda for boa para a tela (720p ou mais, ou a altura da própria tela).
     */
    private void escolherAutomatico() {
        android.view.Display tela0 = getSystemService(android.hardware.display.DisplayManager.class).getDisplay(android.view.Display.DEFAULT_DISPLAY);
        int hz = tela0 != null ? Math.round(tela0.getRefreshRate()) : 60;
        int altTela = tela0 != null ? tela0.getMode().getPhysicalHeight() : 1080;
        int alturaMin = Math.min(720, altTela);
        Uvc.Modo melhor = null; int melhorIv = 0; float melhorMostra = -1; long melhorPx = -1;
        for (Uvc.Modo m : uvc.modos) {
            if (m.h > 1080 || (long) m.w * m.h > 1920L * 1080) continue;
            for (int iv : m.intervalos) {
                int fps = Math.round(1e7f / iv);
                if (fps < 20) continue;
                // a tela mostra por igual se um número divide o outro (60 → 30: um sim, um não)
                boolean igual = fps <= hz ? hz % fps == 0 : fps % hz == 0;
                if (!igual) continue;
                float mostra = Math.min(fps, hz);
                if (m.h < alturaMin && mostra > 30) continue;
                long px = (long) m.w * m.h;
                // primeiro o que a tela mostra; depois a nitidez; empate: menos quadros (menos trabalho, mesmo resultado)
                if (mostra > melhorMostra || (mostra == melhorMostra && (px > melhorPx || (px == melhorPx && fps < Math.round(1e7f / melhorIv))))) {
                    melhor = m; melhorIv = iv; melhorMostra = mostra; melhorPx = px;
                }
            }
        }
        if (melhor == null) {
            for (Uvc.Modo m : uvc.modos) if ((long) m.w * m.h <= 1920L * 1080 && m.h <= 1080) { melhor = m; break; }
            if (melhor == null) melhor = uvc.modos.get(uvc.modos.size() - 1);
            melhorIv = melhor.intervalos[0];
        }
        modoAtual = melhor; intervaloAtual = melhorIv;
        Log.i(TAG, "automático: tela de " + hz + " Hz e " + altTela + " px de altura → " + nomeModo(melhor, melhorIv));
    }

    private static String chave(Uvc.Modo m, int iv) { return m.w + "x" + m.h + "@" + iv; }
    private static String nomeModo(Uvc.Modo m, int iv) { return m.nome() + " · " + Math.round(1e7f / iv) + " fps"; }

    private void ligar() {
        if (uvc == null) return;
        avisar("Esperando a imagem…");
        pararDecodificadores();
        iniciarDecodificadores();
        try {
            uvc.comecar(modoAtual, intervaloAtual, new Uvc.Quadros() {
                @Override public void quadro(byte[] jpeg, int n) {
                    synchronized (trava) {
                        if (pendente.length < n) pendente = new byte[n + n / 4];
                        System.arraycopy(jpeg, 0, pendente, 0, n);
                        pendenteTam = n;
                        pendenteSeq++; recebidos++;
                        trava.notifyAll();
                    }
                }
                @Override public void fim(String motivo) {
                    h.post(() -> { if (uvc != null) { fechar(); avisar("A imagem parou: " + motivo + ".\nVolte e abra o Ao vivo de novo."); } });
                }
            });
            Icones.rotular(botaoRes, R.drawable.ic_ajustes, (automatico ? "Auto · " : "") + nomeModo(modoAtual, intervaloAtual));
            mostrarBarra();
            ligarSom();
        } catch (Exception e) {
            Log.e(TAG, "ligar", e);
            avisar("A placa não aceitou " + nomeModo(modoAtual, intervaloAtual) + ": " + e.getMessage());
        }
    }

    /** Som da placa: começa junto com a imagem e continua quando a resolução muda. */
    private void ligarSom() {
        if (som != null || uvc == null) return;
        final Uvc u = uvc;
        new Thread(() -> {
            SomUsb s = null;
            try {
                s = SomUsb.procurar(u.dispositivo, u.descritores);
                if (s == null) { Log.i(TAG, "a placa não tem som que o app leia"); return; }
                s.volume(somLigado ? 1f : 0f);
                s.comecar(this, um, u.dispositivo);
                final SomUsb pronto = s;
                h.post(() -> {
                    if (uvc != u) { pronto.parar(); return; }
                    som = pronto;
                    botaoSom.setVisibility(View.VISIBLE);
                });
            } catch (Throwable e) {
                Log.e(TAG, "som", e);
                if (s != null) try { s.parar(); } catch (Throwable ignore) {}
                h.post(() -> Toast.makeText(this, "Sem o som da placa: " + e.getMessage(), Toast.LENGTH_LONG).show());
            }
        }, "som-abrir").start();
    }

    private void alternarSom() {
        somLigado = !somLigado;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.som", somLigado).apply();
        Icones.rotular(botaoSom, somLigado ? R.drawable.ic_som : R.drawable.ic_sem_som, somLigado ? "Som" : "Sem som");
        if (som != null) som.volume(somLigado ? 1f : 0f);
    }

    private void fechar() {
        SomUsb s = som; som = null;
        if (s != null) s.parar();
        if (botaoSom != null) botaoSom.setVisibility(View.GONE);
        pararDecodificadores();
        Uvc u = uvc; uvc = null;
        if (u != null) u.fechar();
    }

    // ---------- decodificação e desenho ----------
    // Os fios de decodificação pegam um Bitmap livre, decodificam o JPEG nele e o deixam como "pronto";
    // o fio de desenho (OpenGL) pega sempre o pronto mais novo, desenha e devolve o Bitmap aos livres.
    private final java.util.concurrent.LinkedBlockingQueue<Bitmap> livres = new java.util.concurrent.LinkedBlockingQueue<>();
    private int criados;
    private Bitmap pronto;
    private long prontoSeq;
    private Thread fioDesenho;

    private void iniciarDecodificadores() {
        decodificando = true;
        synchronized (trava) { seqPego = pendenteSeq; }
        synchronized (travaDesenho) { seqDesenhado = 0; prontoSeq = 0; if (pronto != null) { livres.offer(pronto); pronto = null; } }
        inicioSegundo = System.currentTimeMillis();
        quadrosNoSegundo = 0;
        for (int i = 0; i < DECODIFICADORES; i++) {
            Thread t = new Thread(this::decodificar, "uvc-jpeg-" + i);
            t.setPriority(Thread.MAX_PRIORITY - 1);
            decodificadores.add(t);
            t.start();
        }
        fioDesenho = new Thread(this::laçoDeDesenho, "uvc-gl");
        fioDesenho.setPriority(Thread.MAX_PRIORITY);
        fioDesenho.start();
    }

    private void pararDecodificadores() {
        decodificando = false;
        synchronized (trava) { trava.notifyAll(); }
        synchronized (travaDesenho) { travaDesenho.notifyAll(); }
        for (Thread t : decodificadores) { try { t.join(1000); } catch (InterruptedException ignore) {} }
        decodificadores.clear();
        if (fioDesenho != null) { try { fioDesenho.join(1500); } catch (InterruptedException ignore) {} fioDesenho = null; }
    }

    private Bitmap pegarLivre(int w, int hh) throws InterruptedException {
        while (decodificando) {
            Bitmap b = livres.poll();
            if (b == null) {
                synchronized (livres) { if (criados < DECODIFICADORES + 3) { criados++; return Bitmap.createBitmap(w, hh, Bitmap.Config.RGB_565); } }
                b = livres.poll(200, java.util.concurrent.TimeUnit.MILLISECONDS);
                if (b == null) continue;
            }
            if (b.getWidth() == w && b.getHeight() == hh) return b;
            b.recycle(); // tamanho mudou (outra resolução)
            synchronized (livres) { criados--; }
        }
        return null;
    }

    private void decodificar() {
        byte[] meu = new byte[0];
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inMutable = true;
        o.inPreferredConfig = Bitmap.Config.RGB_565; // metade da memória por quadro
        BitmapFactory.Options so = new BitmapFactory.Options();
        so.inJustDecodeBounds = true;
        while (decodificando) {
            int n; long seq;
            synchronized (trava) {
                while (decodificando && pendenteSeq == seqPego) { try { trava.wait(500); } catch (InterruptedException e) { return; } }
                if (!decodificando) return;
                n = pendenteTam; seq = pendenteSeq; seqPego = seq;
                if (meu.length < n) meu = new byte[n + n / 4];
                System.arraycopy(pendente, 0, meu, 0, n);
            }
            try {
                BitmapFactory.decodeByteArray(meu, 0, n, so);
                if (so.outWidth <= 0) continue;
                Bitmap alvo = pegarLivre(so.outWidth, so.outHeight);
                if (alvo == null) return;
                long t0 = System.nanoTime();
                o.inBitmap = alvo;
                Bitmap bm = BitmapFactory.decodeByteArray(meu, 0, n, o);
                tDec += System.nanoTime() - t0; nDec++;
                if (bm == null) { livres.offer(alvo); continue; }
                synchronized (travaDesenho) {
                    if (seq > prontoSeq && seq > seqDesenhado) {
                        if (pronto != null) livres.offer(pronto);
                        pronto = bm; prontoSeq = seq;
                        travaDesenho.notifyAll();
                    } else livres.offer(bm); // um quadro mais novo já passou na frente
                }
            } catch (InterruptedException e) { return; }
            catch (Exception e) { Log.w(TAG, "jpeg", e); }
        }
    }

    /** Uma tela ganhou (ou perdeu, com null) a janela. Ao perder, só volta quando o OpenGL largou a janela. */
    private void usarJanela(int i, android.view.Surface s, int w, int hh) {
        synchronized (travaDesenho) {
            janelas[i] = s; janW[i] = w; janH[i] = hh; trocar[i] = true;
            travaDesenho.notifyAll();
            if (s != null) return;
            long fim = System.currentTimeMillis() + 1000;
            while (trocar[i] && fioDesenho != null && fioDesenho.isAlive() && System.currentTimeMillis() < fim) {
                try { travaDesenho.wait(50); } catch (InterruptedException e) { break; }
            }
        }
    }

    private boolean trocaPendente() { for (boolean t : trocar) if (t) return true; return false; }

    private void laçoDeDesenho() {
        TelaGl gl = new TelaGl();
        if (!gl.iniciar()) { Log.e(TAG, "OpenGL não iniciou"); gl.encerrar(); return; }
        boolean primeiro = true;
        int n = 0;
        final int[] w = new int[TelaGl.TELAS], hh = new int[TelaGl.TELAS];
        try {
            synchronized (travaDesenho) { java.util.Arrays.fill(trocar, true); }
            while (decodificando) {
                Bitmap bm; long seq;
                synchronized (travaDesenho) {
                    while (decodificando && pronto == null && !trocaPendente()) { try { travaDesenho.wait(500); } catch (InterruptedException e) { return; } }
                    if (!decodificando) break;
                    for (int i = 0; i < TelaGl.TELAS; i++) {
                        if (trocar[i]) { gl.tela(i, janelas[i]); trocar[i] = false; }
                        w[i] = janW[i]; hh[i] = janH[i];
                    }
                    travaDesenho.notifyAll();
                    if (pronto == null) continue;
                    bm = pronto; seq = prontoSeq; pronto = null;
                    seqDesenhado = seq;
                }
                long t1 = System.nanoTime();
                gl.enviar(bm);
                // a cada ~1/5 s mede as faixas pretas da fonte
                if (n++ % 6 == 0) recorte.medir(bm);
                for (int i = 0; i < TelaGl.TELAS; i++) gl.desenhar(i, w[i], hh[i], recorte.x(), recorte.y(), recorte.w(), recorte.h());
                tDes += System.nanoTime() - t1;
                final int bw = bm.getWidth(), bh = bm.getHeight();
                livres.offer(bm);
                if (primeiro) { primeiro = false; h.post(() -> avisar(null)); }
                quadrosNoSegundo++;
                long agora = System.currentTimeMillis();
                if (agora - inicioSegundo >= 1000) {
                    fpsMostrado = Math.round(quadrosNoSegundo * 1000f / (agora - inicioSegundo));
                    if (Log.isLoggable(TAG, Log.DEBUG) || n < 400)
                        Log.i(TAG, "recebidos da placa: " + Math.round(recebidos * 1000f / (agora - inicioSegundo)) + " fps, desenhados " + fpsMostrado
                            + ", decodificação " + (nDec > 0 ? tDec / nDec / 1000000 : 0) + " ms, desenho " + (quadrosNoSegundo > 0 ? tDes / quadrosNoSegundo / 1000000 : 0)
                            + " ms, recorte " + recorte.x() + "," + recorte.y() + " " + recorte.w() + "x" + recorte.h() + (gl.temTela(1) ? ", com monitores" : ""));
                    recebidos = 0; tDec = 0; nDec = 0; tDes = 0;
                    quadrosNoSegundo = 0; inicioSegundo = agora;
                    final String t = (uvc != null ? Uvc.nome(uvc.dispositivo) : "Ao vivo") + String.format(Locale.ROOT, "  ·  %d×%d  ·  %d fps", bw, bh, fpsMostrado);
                    h.post(() -> titulo.setText(t));
                }
            }
        } finally {
            gl.encerrar();
            synchronized (travaDesenho) { java.util.Arrays.fill(trocar, false); travaDesenho.notifyAll(); }
        }
    }

    // ---------- monitores (saída HDMI): modo Moldura ----------
    private final android.hardware.display.DisplayManager.DisplayListener aoMudarTelas = new android.hardware.display.DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int id) { h.postDelayed(AoVivo.this::abrirMonitores, 1500); }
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

    /** Avisa o Calivix Carro para tirar o espelho da frente dos monitores enquanto o Ao vivo está neles (ou devolver). */
    private void avisarCarro(boolean ativa) {
        sendBroadcast(new Intent("com.calivix.play.MOLDURA").setPackage("com.calivix.carro").putExtra("ativa", ativa));
    }

    /** A tela dos monitores: só a imagem da placa, do maior tamanho que couber. */
    private final class Monitor extends android.app.Presentation {
        Monitor(Context c, android.view.Display d) { super(c, d); }

        @Override
        protected void onCreate(Bundle b) {
            super.onCreate(b);
            FrameLayout r = new FrameLayout(getContext());
            r.setBackgroundColor(Color.BLACK);
            SurfaceView sv = new SurfaceView(getContext());
            r.addView(sv, new FrameLayout.LayoutParams(-1, -1));
            setContentView(r);
            sv.getHolder().addCallback(new SurfaceHolder.Callback() {
                @Override public void surfaceCreated(SurfaceHolder s) {}
                @Override public void surfaceChanged(SurfaceHolder s, int f, int w, int hh) { usarJanela(1, s.getSurface(), w, hh); }
                @Override public void surfaceDestroyed(SurfaceHolder s) { usarJanela(1, null, 0, 0); }
            });
        }
    }

    // ---------- resolução ----------
    private void menuResolucao() {
        if (uvc == null) return;
        android.view.Display tela0 = getSystemService(android.hardware.display.DisplayManager.class).getDisplay(android.view.Display.DEFAULT_DISPLAY);
        int hz = tela0 != null ? Math.round(tela0.getRefreshRate()) : 60;
        List<String> nomes = new ArrayList<>();
        List<Uvc.Modo> ms = new ArrayList<>();
        List<Integer> ivs = new ArrayList<>();
        nomes.add((automatico ? "✓ " : "    ") + "Automática (pela tela do carro: " + hz + " quadros por segundo)");
        ms.add(null); ivs.add(0);
        for (Uvc.Modo m : uvc.modos)
            for (int iv : m.intervalos) {
                int fps = Math.round(1e7f / iv);
                if (fps < 20) continue; // menos de 20 fps não serve para ver ao vivo
                boolean atual = !automatico && m == modoAtual && iv == intervaloAtual;
                boolean igual = fps <= hz ? hz % fps == 0 : fps % hz == 0;
                nomes.add((atual ? "✓ " : "    ") + nomeModo(m, iv) + (igual ? "" : "  (trancos nesta tela)"));
                ms.add(m); ivs.add(iv);
            }
        new AlertDialog.Builder(this)
            .setTitle("Resolução da placa")
            .setItems(nomes.toArray(new String[0]), (d, i) -> {
                if (ms.get(i) == null) {
                    getSharedPreferences("play", MODE_PRIVATE).edit().remove(CHAVE_MODO).apply();
                    automatico = true;
                    escolherAutomatico();
                } else {
                    automatico = false;
                    modoAtual = ms.get(i); intervaloAtual = ivs.get(i);
                    getSharedPreferences("play", MODE_PRIVATE).edit().putString(CHAVE_MODO, chave(modoAtual, intervaloAtual)).apply();
                }
                recorte.zerar();
                if (uvc != null) { uvc.parar(); ligar(); }
            })
            .show();
    }
}
