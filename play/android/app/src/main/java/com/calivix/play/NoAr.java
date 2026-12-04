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
    private TextView titulo, estado, botaoSom, botaoFaixas, botaoMon;
    private View barra;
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
        montarTela();
        telaCheia();
        projetor = new Projetor(this::entradaPronta, h);
    }

    /** O Projetor está pronto: cria a tela virtual que desenha nele e abre a página nela. */
    private void entradaPronta(android.view.Surface entrada) {
        if (isDestroyed() || entrada == null) return;
        try {
            projetor.tamanhoEntrada(virtW, virtH);
            virtual = getSystemService(android.hardware.display.DisplayManager.class)
                .createVirtualDisplay("calivix-noar", virtW, virtH, DPI_VIRTUAL, entrada, 0);
            pagina = new Pagina(this, virtual.getDisplay());
            pagina.show();
        } catch (Exception e) { Log.e(TAG, "tela virtual", e); avisar("Não deu para abrir a imagem nesta box."); }
    }

    private void carregar() {
        if (web != null && aberto) web.loadUrl(endereco(this, fonte, !somLigado, faixas) + "&gl=1&auto=1");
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

    private TextView pilula(String t) {
        TextView v = new TextView(this);
        v.setText(t);
        v.setTextColor(Color.WHITE);
        v.setTextSize(15);
        v.setPadding(dp(14), dp(8), dp(14), dp(8));
        v.setBackgroundResource(R.drawable.chip);
        v.setFocusable(true);
        return v;
    }

    /** O endereço da página que mostra a placa (a sessão da box vai junto, para o servidor deixar entrar). */
    static String endereco(Context c, String fonte, boolean mudo, boolean recorte) {
        return Ajustes.servidor(c) + "/app/noar.html?fonte=" + Uri.encode(fonte) + "&t=" + Uri.encode(Ajustes.token(c))
            + "&mudo=" + (mudo ? 1 : 0) + "&recorte=" + (recorte ? 1 : 0);
    }

    static WebView criarWeb(Context c, Object ponte) {
        WebView w = new WebView(c);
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
        FrameLayout raiz = new FrameLayout(this);
        raiz.setBackgroundColor(Color.BLACK);
        raiz.addView(telaDoProjetor(this), new FrameLayout.LayoutParams(-1, -1));
        // um toque na imagem mostra os botões
        View toque = new View(this);
        toque.setOnClickListener(v -> mostrarBarra());
        raiz.addView(toque, new FrameLayout.LayoutParams(-1, -1));

        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        topo.setPadding(dp(12), dp(10), dp(12), dp(24));
        topo.setBackground(new android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM, new int[] {0xcc000000, 0x00000000}));
        TextView voltar = pilula("‹ Voltar");
        voltar.setOnClickListener(v -> finish());
        topo.addView(voltar);
        titulo = new TextView(this);
        titulo.setTextColor(Color.WHITE);
        titulo.setTextSize(16);
        titulo.setSingleLine(true);
        titulo.setPadding(dp(14), 0, dp(14), 0);
        titulo.setText(nome + " · No Ar");
        topo.addView(titulo, new LinearLayout.LayoutParams(0, -2, 1));
        botaoSom = pilula("");
        botaoSom.setOnClickListener(v -> alternarSom());
        adicionar(topo, botaoSom);
        botaoFaixas = pilula("");
        botaoFaixas.setOnClickListener(v -> alternarFaixas());
        adicionar(topo, botaoFaixas);
        botaoMon = pilula("Monitores");
        botaoMon.setVisibility(View.GONE); // só aparece com monitores ligados na saída HDMI
        botaoMon.setOnClickListener(v -> alternarMonitores());
        adicionar(topo, botaoMon);
        TextView qual = pilula("Qualidade");
        qual.setOnClickListener(v -> abrirQualidade());
        topo.addView(qual);
        TextView botaoMini = pilula("Miniatura");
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
        @JavascriptInterface public void tocando(int w, int hh) {
            h.post(() -> {
                imgW = w; imgH = hh;
                usarTamanho(w, hh);
                JSONObject modo = dados.optJSONObject("modo");
                titulo.setText(nome + " · No Ar · " + w + "×" + hh + (modo != null ? " · " + Math.round(modo.optDouble("fps")) + " fps" : ""));
            });
        }
    }


    /** A tela virtual fica do tamanho da imagem que chega (no máximo 1920 de largura): nada é ampliado nem perde nitidez. */
    private void usarTamanho(int w, int hh) {
        if (w <= 0 || hh <= 0 || projetor == null) return;
        projetor.video(w, hh, 1f);
        if (w > 1920) { hh = Math.round(hh * 1920f / w); w = 1920; }
        w &= ~1; hh &= ~1;
        if (virtual == null || (w == virtW && hh == virtH)) return;
        virtW = w; virtH = hh;
        projetor.tamanhoEntrada(w, hh);
        virtual.resize(w, hh, DPI_VIRTUAL);
    }

    // ---------- miniatura (picture-in-picture) ----------
    private boolean mini, parado;

    @Override
    public void onPictureInPictureModeChanged(boolean em, android.content.res.Configuration c) {
        super.onPictureInPictureModeChanged(em, c);
        mini = em;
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
        imgW = imgH = 0;
        super.onStop();
        parado = true;
        if (mini) finish(); // miniatura fechada
    }

    @Override
    protected void onDestroy() {
        try { if (pagina != null) pagina.dismiss(); } catch (Exception ignore) {}
        try { if (web != null) web.destroy(); } catch (Exception ignore) {}
        if (virtual != null) virtual.release();
        if (projetor != null) projetor.liberar();
        super.onDestroy();
    }

    private void js(String s) { if (web != null) web.evaluateJavascript(s, null); }

    private void atualizarBotoes() {
        boolean temSom = dados.optBoolean("temSom") && (dados.optJSONObject("ajustes") == null || dados.optJSONObject("ajustes").optBoolean("som", true));
        botaoSom.setVisibility(temSom ? View.VISIBLE : View.GONE);
        botaoSom.setText(somLigado ? "Som: ligado" : "Som: mudo");
        botaoFaixas.setText(faixas ? "Faixas: cortar" : "Faixas: manter");
    }

    private void alternarSom() {
        somLigado = !somLigado;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.som", somLigado).apply();
        js("window.calivix && calivix.som(" + somLigado + ")");
        atualizarBotoes();
        mostrarBarra();
    }

    private void alternarFaixas() {
        faixas = !faixas;
        getSharedPreferences("play", MODE_PRIVATE).edit().putBoolean("aovivo.recorte", faixas).apply();
        js("window.calivix && calivix.recorte(" + faixas + ")");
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
                        h.postDelayed(() -> js("window.calivix && calivix.religar()"), 1500);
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
        botaoMon.setText(monitor != null ? "Monitores: ligados" : "Monitores: desligados");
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
