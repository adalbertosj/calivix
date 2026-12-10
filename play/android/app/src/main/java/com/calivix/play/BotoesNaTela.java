package com.calivix.play;

import android.app.Activity;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

/**
 * Botões na tela (2.0.10), como os do YouTube: um toque na imagem (No Ar ou placa ligada na box) mostra, por cima
 * dela, botões semitransparentes com as teclas principais do controle escolhido para a fonte. A página botoes.html
 * do servidor desenha os botões numa camada transparente; some sozinha depois de uns segundos ou com outro toque,
 * e então avisa (escondeu) e a camada sai do caminho dos toques.
 * 2.0.15: a barra de cima anda junto — quem usa passa aoEsconder (esconde a barra quando os botões somem sozinhos)
 * e aoSemControle (sem controle para a fonte, a barra volta ao relógio dela).
 */
final class BotoesNaTela {
    private final WebView web;
    private final Handler h = new Handler(Looper.getMainLooper());
    private boolean pronto, pendente;
    private final Runnable aoEsconder, aoSemControle;

    BotoesNaTela(Activity a, FrameLayout raiz, View acima, String url, Runnable aoEsconder, Runnable aoSemControle) {
        this.aoEsconder = aoEsconder; this.aoSemControle = aoSemControle;
        web = NoAr.criarWeb(a, new Ponte());
        web.setBackgroundColor(Color.TRANSPARENT);
        web.setWebViewClient(new WebViewClient() {
            @Override public void onPageFinished(WebView v, String u) {
                pronto = true;
                if (pendente) { pendente = false; v.evaluateJavascript("CalivixBotoes.mostrar()", null); }
            }
        });
        web.setVisibility(View.GONE);
        raiz.addView(web, acima == null ? -1 : raiz.indexOfChild(acima), new FrameLayout.LayoutParams(-1, -1));
        web.loadUrl(url);
    }

    boolean visiveis() { return web.getVisibility() == View.VISIBLE; }
    void mostrar() {
        if (visiveis()) return;
        web.setVisibility(View.VISIBLE);
        if (pronto) web.evaluateJavascript("CalivixBotoes.mostrar()", null); else pendente = true;
    }
    void esconder() {
        pendente = false;
        if (!visiveis()) return;
        web.evaluateJavascript("CalivixBotoes.esconder()", null); web.setVisibility(View.GONE);
    }

    /** O painel do controle ocupa a direita: os botões ficam só sobre a imagem. */
    void margemDireita(int px) {
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) web.getLayoutParams();
        lp.rightMargin = px; web.setLayoutParams(lp);
    }

    void liberar() { try { web.destroy(); } catch (Exception ignore) {} }

    private final class Ponte {
        @JavascriptInterface public void escondeu() { h.post(() -> { boolean era = visiveis(); web.setVisibility(View.GONE); if (era && aoEsconder != null) aoEsconder.run(); }); }
        @JavascriptInterface public void semControle() { h.post(() -> { web.setVisibility(View.GONE); if (aoSemControle != null) aoSemControle.run(); }); }
    }
}
