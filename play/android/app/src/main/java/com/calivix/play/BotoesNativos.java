package com.calivix.play;

import android.app.Activity;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * 2.0.41: botões semitransparentes sobre a imagem (No Ar e Na Mão), feitos com views do próprio app. Antes eram uma
 * página web por cima do vídeo (botoes.html): na box do carro, que já trabalha perto do limite espelhando a tela para
 * a central, o toque demorava a responder e abrir os botões engasgava a imagem. Mesmo desenho da página
 * (botoestela.js): infravermelho (receptor) com Canal + e −, setas, OK, Guia, Sair e 123; Android com Voltar, Início,
 * Menu, setas e OK. Somem sozinhos 4 s depois do último toque.
 */
final class BotoesNativos {
    private static final String TAG = "PlayBotoes";
    private static final int ESPERA = 4000;
    private static final java.util.regex.Pattern REPETE = java.util.regex.Pattern.compile("^(UP|DOWN|LEFT|RIGHT|CH_UP|CH_DOWN)$");

    private final Activity a;
    private final FrameLayout camada;
    private final Handler h = new Handler(Looper.getMainLooper());
    private final String placa, fonte, base, token;
    private final Runnable aoEsconder, aoSemControle;
    /** Uma tecla foi apertada (o No Ar no Estável passa para o Ao vivo, que responde na hora). */
    Runnable aoUsar;
    // as teclas saem em ordem, uma de cada vez, sem segurar a tela
    private final ExecutorService envio = Executors.newSingleThreadExecutor();
    private JSONObject aparelho; // o aparelho do controle escolhido para esta fonte
    private long buscadoEm;
    private boolean numeros, buscando;
    private final float d;

    BotoesNativos(Activity a, FrameLayout raiz, View acima, String placa, String fonte, Runnable aoEsconder, Runnable aoSemControle) {
        this.a = a; this.placa = placa; this.fonte = fonte != null ? fonte : placa;
        this.aoEsconder = aoEsconder; this.aoSemControle = aoSemControle;
        base = Ajustes.servidor(a); token = Ajustes.token(a);
        d = a.getResources().getDisplayMetrics().density;
        camada = new FrameLayout(a);
        camada.setVisibility(View.GONE);
        int i = acima == null ? -1 : raiz.indexOfChild(acima);
        raiz.addView(camada, i, new FrameLayout.LayoutParams(-1, -1));
        if (placa != null) Api.FILA.execute(() -> { try { Api.chamar(base, token, "POST", "/api/controle/detectar/" + android.net.Uri.encode(placa), null); } catch (Exception ignore) {} });
        buscar(false);
    }

    boolean visiveis() { return camada.getVisibility() == View.VISIBLE; }

    void mostrar() {
        if (visiveis()) { adiar(); return; }
        if (aparelho != null) { desenhar(); camada.setVisibility(View.VISIBLE); adiar(); }
        if (aparelho == null || System.currentTimeMillis() - buscadoEm > 30000) buscar(true);
    }

    void esconder() {
        h.removeCallbacks(esconderSozinho);
        pararRep();
        numeros = false;
        if (!visiveis()) return;
        camada.setVisibility(View.GONE);
        camada.removeAllViews();
    }

    private final Runnable esconderSozinho = () -> {
        boolean era = visiveis();
        esconder();
        if (era && BotoesNativos.this.aoEsconder != null) BotoesNativos.this.aoEsconder.run();
    };
    private void adiar() { h.removeCallbacks(esconderSozinho); h.postDelayed(esconderSozinho, ESPERA); }

    /** O painel do controle ocupa a direita: os botões ficam só sobre a imagem. */
    void margemDireita(int px) {
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) camada.getLayoutParams();
        lp.rightMargin = px; camada.setLayoutParams(lp);
    }

    void liberar() { esconder(); envio.shutdownNow(); }

    // ---------- aparelho do controle (como Controle.alvo na página) ----------
    private void buscar(boolean mostrarDepois) {
        if (buscando) return;
        buscando = true;
        Api.FILA.execute(() -> {
            JSONObject escolhido = null;
            boolean falhou = false;
            try { escolhido = escolher(Api.chamar(base, token, "GET", "/api/controle", null)); }
            catch (Exception e) { falhou = true; Log.w(TAG, "controle: " + e.getMessage()); }
            final JSONObject ap = escolhido; final boolean erro = falhou;
            h.post(() -> {
                buscando = false;
                if (!erro) buscadoEm = System.currentTimeMillis();
                if (ap == null) {
                    if (erro && aparelho != null) return; // sem internet: fica com o último conhecido
                    aparelho = null;
                    if (mostrarDepois) { esconder(); if (aoSemControle != null) aoSemControle.run(); }
                    return;
                }
                boolean mudou = aparelho == null || !aparelho.optString("id").equals(ap.optString("id")) || ehIr(aparelho) != ehIr(ap);
                aparelho = ap;
                if (mostrarDepois && (!visiveis() || mudou)) { desenhar(); camada.setVisibility(View.VISIBLE); adiar(); }
            });
        });
    }

    private JSONObject escolher(JSONObject sit) {
        JSONArray l = sit.optJSONArray("aparelhos");
        if (l == null) return null;
        java.util.List<JSONObject> vis = new java.util.ArrayList<>();
        for (int i = 0; i < l.length(); i++) { JSONObject x = l.optJSONObject(i); if (x != null && !x.optBoolean("oculto")) vis.add(x); }
        String id = null;
        JSONObject pad = sit.optJSONObject("padroes");
        if (fonte != null && pad != null && pad.optJSONObject(fonte) != null) id = pad.optJSONObject(fonte).optString("aparelho", null);
        if (!existe(vis, id) && placa != null) {
            JSONArray na = sit.optJSONArray("noAr");
            for (int i = 0; na != null && i < na.length(); i++) { JSONObject x = na.optJSONObject(i); if (x != null && placa.equals(x.optString("placa"))) { id = x.optString("aparelho", null); break; } }
        }
        if (!existe(vis, id)) {
            String ultimo = a.getSharedPreferences("play", Context.MODE_PRIVATE).getString("controle.aparelho", null);
            id = existe(vis, ultimo) ? ultimo : null;
        }
        if (!existe(vis, id)) {
            for (JSONObject x : vis) if (pronto(x)) { id = x.optString("id"); break; }
            if (id == null && !vis.isEmpty()) id = vis.get(0).optString("id");
        }
        for (JSONObject x : vis) if (x.optString("id").equals(id) && pronto(x)) return x;
        return null;
    }
    private static boolean existe(java.util.List<JSONObject> l, String id) { if (id == null || id.isEmpty()) return false; for (JSONObject x : l) if (id.equals(x.optString("id"))) return true; return false; }
    private static boolean presente(JSONObject x, String k) { return x.has(k) && !x.isNull(k) && !Boolean.FALSE.equals(x.opt(k)) && !"".equals(x.opt(k)); }
    private static boolean pronto(JSONObject x) { return "adb".equals(x.optString("metodo")) || presente(x, "pareadoEm"); }
    private static boolean ehIr(JSONObject x) { return x != null && presente(x, "ir"); }

    // ---------- teclas ----------
    private void teclar(String t) {
        final JSONObject ap = aparelho;
        if (ap == null) return;
        final String id = ap.optString("id");
        try {
            envio.execute(() -> {
                try { Api.chamar(base, token, "POST", "/api/controle/" + id + "/tecla", new JSONObject().put("tecla", t)); }
                catch (Exception e) { h.post(() -> Toast.makeText(a, e.getMessage(), Toast.LENGTH_SHORT).show()); }
            });
        } catch (Exception ignore) {}
    }

    private Runnable rep;
    private void pararRep() { if (rep != null) h.removeCallbacks(rep); rep = null; }

    // ---------- desenho ----------
    private int dp(float v) { return Math.round(v * d); }

    private void desenhar() {
        pararRep();
        camada.removeAllViews();
        boolean ir = ehIr(aparelho);
        View raiz = (View) camada.getParent();
        int alt = camada.getHeight() > 0 ? camada.getHeight() : raiz != null ? raiz.getHeight() : 0;
        int larg = camada.getWidth() > 0 ? camada.getWidth() : raiz != null ? raiz.getWidth() : 0;
        boolean pequeno = alt > 0 && alt < dp(420) || larg > 0 && larg < dp(640);
        int t = pequeno ? 46 : 58, g = pequeno ? 4 : 6, margem = pequeno ? 10 : 18, vert = pequeno ? 8 : 14;

        // nome do aparelho, em cima no meio
        TextView nome = new TextView(a);
        nome.setText(aparelho != null ? aparelho.optString("nome", "") : "");
        nome.setTextColor(0xccffffff); nome.setTextSize(12); nome.setTypeface(Typeface.DEFAULT_BOLD);
        nome.setShadowLayer(2, 0, 1, Color.BLACK);
        nome.setPadding(dp(10), dp(3), dp(10), dp(3));
        android.graphics.drawable.GradientDrawable fn = new android.graphics.drawable.GradientDrawable();
        fn.setColor(0x66000000); fn.setCornerRadius(dp(99)); nome.setBackground(fn);
        FrameLayout.LayoutParams ln = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        ln.topMargin = dp(vert);
        camada.addView(nome, ln);

        // coluna da esquerda
        LinearLayout col = new LinearLayout(a);
        col.setOrientation(LinearLayout.VERTICAL);
        String[][] lado = ir ? new String[][]{{"CH_UP", "CH+"}, {"CH_DOWN", "CH−"}} : new String[][]{{"BACK", null}, {"HOME", null}, {"MENU", null}};
        for (int i = 0; i < lado.length; i++) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(t), dp(t));
            if (i > 0) lp.topMargin = dp(pequeno ? 8 : 14);
            col.addView(botao(lado[i][0], lado[i][1], false), lp);
        }
        FrameLayout.LayoutParams lc = new FrameLayout.LayoutParams(-2, -2, Gravity.START | Gravity.CENTER_VERTICAL);
        lc.leftMargin = dp(margem);
        camada.addView(col, lc);

        // cruz à direita
        GridLayout cruz = new GridLayout(a);
        cruz.setColumnCount(3); cruz.setRowCount(3);
        String[][] pos = {{null, "UP", null}, {"LEFT", "OK", "RIGHT"}, {null, "DOWN", null}};
        for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) {
            View v = pos[r][c] == null ? new View(a) : botao(pos[r][c], "OK".equals(pos[r][c]) ? "OK" : null, false);
            GridLayout.LayoutParams gp = new GridLayout.LayoutParams(GridLayout.spec(r), GridLayout.spec(c));
            gp.width = dp(t); gp.height = dp(t);
            gp.setMargins(dp(g / 2f), dp(g / 2f), dp(g / 2f), dp(g / 2f));
            cruz.addView(v, gp);
        }
        FrameLayout.LayoutParams lz = new FrameLayout.LayoutParams(-2, -2, Gravity.END | Gravity.CENTER_VERTICAL);
        lz.rightMargin = dp(margem);
        camada.addView(cruz, lz);

        if (!ir) return;
        // embaixo: Guia, Sair e 123
        LinearLayout linha = new LinearLayout(a);
        linha.setOrientation(LinearLayout.HORIZONTAL);
        int altB = pequeno ? 36 : 44;
        String[][] baixo = {{"GUIDE", "Guia"}, {"EXIT", "Sair"}, {null, "123"}};
        for (int i = 0; i < baixo.length; i++) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, dp(altB));
            if (i > 0) lp.leftMargin = dp(12);
            View b = baixo[i][0] == null ? botaoNumeros() : botao(baixo[i][0], baixo[i][1], true);
            b.setMinimumWidth(dp(pequeno ? 58 : 72));
            linha.addView(b, lp);
        }
        FrameLayout.LayoutParams lb = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        lb.bottomMargin = dp(vert);
        camada.addView(linha, lb);

        if (numeros) {
            GridLayout num = new GridLayout(a);
            num.setColumnCount(3);
            int tn = pequeno ? 40 : 52, gn = pequeno ? 5 : 8;
            String[] ns = {"1", "2", "3", "4", "5", "6", "7", "8", "9", null, "0", null};
            for (String n : ns) {
                View v = n == null ? new View(a) : botao("NUM_" + n, n, false);
                GridLayout.LayoutParams gp = new GridLayout.LayoutParams();
                gp.width = dp(tn); gp.height = dp(tn);
                gp.setMargins(dp(gn / 2f), dp(gn / 2f), dp(gn / 2f), dp(gn / 2f));
                num.addView(v, gp);
            }
            camada.addView(num, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        }
    }

    private View botaoNumeros() {
        Botao b = new Botao(a, null, "123", true);
        b.ligado = numeros;
        b.setContentDescription("Números");
        b.setOnTouchListener((v, e) -> {
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN: b.apertado = true; b.invalidate(); adiar(); return true;
                case MotionEvent.ACTION_UP: b.apertado = false; numeros = !numeros; desenhar(); adiar(); return true;
                case MotionEvent.ACTION_CANCEL: b.apertado = false; b.invalidate(); return true;
            }
            return true;
        });
        return b;
    }

    private View botao(String tecla, String texto, boolean largo) {
        Botao b = new Botao(a, tecla, texto, largo);
        b.setContentDescription(texto != null ? texto : tecla);
        b.setOnTouchListener((v, e) -> {
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    b.apertado = true; b.invalidate();
                    adiar();
                    pararRep();
                    teclar(tecla);
                    if (aoUsar != null) aoUsar.run();
                    if (REPETE.matcher(tecla).matches()) {
                        rep = new Runnable() {
                            @Override public void run() {
                                if (!b.isAttachedToWindow() || !b.apertado) { pararRep(); return; }
                                adiar(); teclar(tecla);
                                h.postDelayed(this, 150);
                            }
                        };
                        h.postDelayed(rep, 450);
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    b.apertado = false; b.invalidate(); pararRep();
                    return true;
            }
            return true;
        });
        return b;
    }

    /** Um botão redondo (ou em pílula) semitransparente, com ícone ou texto, desenhado direto (sem desfoque). */
    private static final class Botao extends View {
        final String tecla, texto; final boolean largo;
        boolean apertado, ligado;
        private final Paint fundo = new Paint(Paint.ANTI_ALIAS_FLAG), borda = new Paint(Paint.ANTI_ALIAS_FLAG),
            traco = new Paint(Paint.ANTI_ALIAS_FLAG), letra = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF r = new RectF(), arco = new RectF();
        private final Path p = new Path();
        private final float d;

        Botao(Context c, String tecla, String texto, boolean largo) {
            super(c);
            this.tecla = tecla; this.texto = texto; this.largo = largo;
            d = c.getResources().getDisplayMetrics().density;
            borda.setStyle(Paint.Style.STROKE); borda.setStrokeWidth(1.5f * d);
            traco.setStyle(Paint.Style.STROKE); traco.setColor(Color.WHITE); traco.setStrokeWidth(2.4f * d);
            traco.setStrokeCap(Paint.Cap.ROUND); traco.setStrokeJoin(Paint.Join.ROUND);
            letra.setColor(Color.WHITE); letra.setTypeface(Typeface.DEFAULT_BOLD); letra.setTextAlign(Paint.Align.CENTER);
            letra.setShadowLayer(2 * d, 0, d, 0x80000000);
            if (largo) setPadding(Math.round(16 * d), 0, Math.round(16 * d), 0);
        }

        @Override protected void onMeasure(int wm, int hm) {
            if (largo && texto != null) {
                letra.setTextSize(14 * d);
                int w = Math.round(letra.measureText(texto)) + getPaddingLeft() + getPaddingRight();
                setMeasuredDimension(Math.max(w, getSuggestedMinimumWidth()), MeasureSpec.getSize(hm));
            } else super.onMeasure(wm, hm);
        }

        @Override protected void onDraw(Canvas c) {
            float w = getWidth(), hh = getHeight(), m = 1.5f * d;
            boolean laranja = "OK".equals(tecla) || ligado;
            if (apertado) { c.save(); c.scale(0.9f, 0.9f, w / 2, hh / 2); }
            fundo.setColor(apertado ? 0x40ffffff : laranja ? 0x55f59e0b : 0x4d000000);
            borda.setColor(laranja ? (ligado ? 0xfff59e0b : 0xbbf59e0b) : 0x55ffffff);
            r.set(m, m, w - m, hh - m);
            float raio = Math.min(w, hh) / 2;
            c.drawRoundRect(r, raio, raio, fundo);
            c.drawRoundRect(r, raio, raio, borda);
            if (texto != null) {
                letra.setTextSize((largo ? 14 : texto.length() == 1 ? 19 : 16) * d * Math.min(1f, Math.min(w, hh) / (52 * d) + 0.15f));
                Paint.FontMetrics fm = letra.getFontMetrics();
                c.drawText(texto, w / 2, hh / 2 - (fm.ascent + fm.descent) / 2, letra);
            } else icone(c, w, hh);
            if (apertado) c.restore();
        }

        /** Os mesmos ícones da página (viewBox 24, traço 2,4), num quadrado de 26 dp no meio. */
        private void icone(Canvas c, float w, float hh) {
            float s = 26 * d * Math.min(1f, Math.min(w, hh) / (58 * d)) / 24f, x0 = w / 2 - 12 * s, y0 = hh / 2 - 12 * s;
            p.reset();
            switch (tecla) {
                case "UP": l(6, 15, 12, 9, 18, 15, s, x0, y0); break;
                case "DOWN": l(6, 9, 12, 15, 18, 9, s, x0, y0); break;
                case "LEFT": l(15, 6, 9, 12, 15, 18, s, x0, y0); break;
                case "RIGHT": l(9, 6, 15, 12, 9, 18, s, x0, y0); break;
                case "MENU":
                    for (int y : new int[]{6, 12, 18}) { p.moveTo(x0 + 4 * s, y0 + y * s); p.lineTo(x0 + 20 * s, y0 + y * s); }
                    break;
                case "HOME":
                    l(4, 11, 12, 4, 20, 11, s, x0, y0);
                    p.moveTo(x0 + 6 * s, y0 + 10 * s); p.lineTo(x0 + 6 * s, y0 + 20 * s); p.lineTo(x0 + 18 * s, y0 + 20 * s); p.lineTo(x0 + 18 * s, y0 + 10 * s);
                    break;
                case "BACK":
                    l(9, 14, 4, 9, 9, 4, s, x0, y0);
                    p.moveTo(x0 + 4 * s, y0 + 9 * s); p.lineTo(x0 + 14 * s, y0 + 9 * s);
                    arco.set(x0 + 8 * s, y0 + 9 * s, x0 + 20 * s, y0 + 21 * s);
                    p.arcTo(arco, -90, 180);
                    p.lineTo(x0 + 11 * s, y0 + 21 * s);
                    break;
                default: return;
            }
            c.drawPath(p, traco);
        }
        private void l(float ax, float ay, float bx, float by, float cx, float cy, float s, float x0, float y0) {
            p.moveTo(x0 + ax * s, y0 + ay * s); p.lineTo(x0 + bx * s, y0 + by * s); p.lineTo(x0 + cx * s, y0 + cy * s);
        }
    }
}
