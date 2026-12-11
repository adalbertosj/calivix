package com.calivix.play;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.graphics.Typeface;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;


/**
 * Aba "Ao vivo" da box, em duas partes:
 *  • Na Mão: placas de captura ligadas no USB desta box (nomes guardados só nesta box);
 *  • No Ar: placas ligadas no Umbrel, transmitidas pelo servidor (a lista, os nomes e a qualidade são os
 *    mesmos em todos os aparelhos).
 */
public class CentralAoVivo extends Activity {
    private static final String MAO = "mao", AR = "ar";
    private final Handler h = new Handler(Looper.getMainLooper());
    private String sub;
    private LinearLayout corpo;
    private TextView chipMao, chipAr;
    private JSONObject ultimaAr;
    private String assinaturaAr = "";
    private boolean visivel;
    private boolean presasAbertas; // a lista "Em uso por outros apps" aberta

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        sub = getSharedPreferences("play", MODE_PRIVATE).getString("aovivo.sub", MAO);
        montar();
    }

    @Override protected void onStart() {
        super.onStart();
        visivel = true;
        IntentFilter f = new IntentFilter();
        f.addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED);
        f.addAction(UsbManager.ACTION_USB_DEVICE_DETACHED);
        registerReceiver(usb, f, RECEIVER_NOT_EXPORTED);
        assinaturaAr = "";
        mostrar();
    }

    @Override protected void onStop() {
        visivel = false;
        h.removeCallbacks(atualizarAr);
        try { unregisterReceiver(usb); } catch (Exception ignore) {}
        super.onStop();
    }

    private final BroadcastReceiver usb = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) { if (MAO.equals(sub)) h.postDelayed(CentralAoVivo.this::mostrar, 500); }
    };

    private int dp(float v) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics())); }

    private TextView texto(String t, float tam, int cor) {
        TextView v = new TextView(this);
        v.setText(t); v.setTextSize(tam); v.setTextColor(cor);
        return v;
    }

    private TextView botao(String t, boolean principal) {
        TextView v = texto(t, 15, principal ? 0xff1a1205 : Color.WHITE);
        v.setPadding(dp(16), dp(9), dp(16), dp(9));
        if (principal) { v.setBackgroundResource(R.drawable.chip); v.setSelected(true); v.setTypeface(Typeface.DEFAULT_BOLD); }
        else v.setBackgroundResource(R.drawable.botao);
        v.setFocusable(true);
        return v;
    }

    private void montar() {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.VERTICAL);
        r.setPadding(dp(16), dp(10), dp(16), 0);

        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        TextView voltar = botao("‹ Voltar", false);
        voltar.setOnClickListener(v -> finish());
        topo.addView(voltar);
        TextView t = texto("Ao vivo", 20, Color.WHITE);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(dp(14), 0, dp(18), 0);
        topo.addView(t);
        chipMao = subAba(MAO, "Na Mão", "placa ligada nesta box");
        chipAr = subAba(AR, "No Ar", "placas ligadas no Umbrel");
        topo.addView(chipMao);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.leftMargin = dp(10);
        topo.addView(chipAr, lp);
        r.addView(topo);

        ScrollView sv = new ScrollView(this);
        corpo = new LinearLayout(this);
        corpo.setOrientation(LinearLayout.VERTICAL);
        corpo.setPadding(0, dp(14), 0, dp(24));
        sv.addView(corpo);
        r.addView(sv, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(r);
    }

    private TextView subAba(String id, String nome, String dica) {
        TextView c = texto(nome + "  ·  " + dica, 15, 0xffe2e8f0);
        c.setBackgroundResource(R.drawable.chip);
        c.setPadding(dp(16), dp(9), dp(16), dp(9));
        c.setFocusable(true);
        c.setOnClickListener(v -> {
            sub = id;
            getSharedPreferences("play", MODE_PRIVATE).edit().putString("aovivo.sub", id).apply();
            assinaturaAr = "";
            mostrar();
        });
        return c;
    }

    private void mostrar() {
        if (corpo == null) return;
        chipMao.setSelected(MAO.equals(sub)); chipMao.setTextColor(MAO.equals(sub) ? 0xff1a1205 : 0xffe2e8f0);
        chipAr.setSelected(AR.equals(sub)); chipAr.setTextColor(AR.equals(sub) ? 0xff1a1205 : 0xffe2e8f0);
        h.removeCallbacks(atualizarAr);
        if (AR.equals(sub)) carregarAr(true); else mostrarMao();
    }

    private LinearLayout cartao(String nome, String detalhe, boolean ativo) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setBackgroundResource(R.drawable.cartao);
        c.setPadding(dp(18), dp(14), dp(18), dp(14));
        TextView n = texto((ativo ? "● " : "") + nome, 18, Color.WHITE);
        if (ativo) n.setText(android.text.Html.fromHtml("<font color='#e5484d'>●</font> " + android.text.TextUtils.htmlEncode(nome), 0));
        n.setTypeface(Typeface.DEFAULT_BOLD);
        c.addView(n);
        if (detalhe != null) { TextView d = texto(detalhe, 14, 0xff94a3b8); d.setPadding(0, dp(4), 0, dp(10)); c.addView(d); }
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(12);
        corpo.addView(c, lp);
        return c;
    }

    private LinearLayout linhaBotoes(LinearLayout c) {
        LinearLayout l = new LinearLayout(this);
        c.addView(l);
        return l;
    }

    private void adicionar(LinearLayout l, View b) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(10);
        l.addView(b, lp);
    }

    private void vazio(String t, String dica) {
        corpo.removeAllViews();
        TextView a = texto(t, 17, Color.WHITE);
        a.setGravity(Gravity.CENTER);
        a.setPadding(0, dp(40), 0, dp(6));
        corpo.addView(a, new LinearLayout.LayoutParams(-1, -2));
        if (dica != null) { TextView d = texto(dica, 14, 0xff94a3b8); d.setGravity(Gravity.CENTER); corpo.addView(d, new LinearLayout.LayoutParams(-1, -2)); }
    }

    // ---------- Na Mão ----------
    private void mostrarMao() {
        UsbManager um = (UsbManager) getSystemService(USB_SERVICE);
        java.util.List<UsbDevice> placas = Uvc.todas(um);
        if (placas.isEmpty()) { vazio("Nenhuma placa de captura ligada nesta box.", "Ligue a placa no USB: ela aparece aqui sozinha. Para ver uma placa ligada no Umbrel, use No Ar."); return; }
        corpo.removeAllViews();
        for (UsbDevice d : placas) {
            String fabrica = Uvc.nome(d);
            String nome = Uvc.nomeLocal(this, d);
            LinearLayout c = cartao(nome, nome.equals(fabrica) ? "Ligada no USB desta box" : fabrica + " · ligada no USB desta box", false);
            LinearLayout l = linhaBotoes(c);
            TextView ver = botao("Assistir", true);
            ver.setOnClickListener(v -> startActivity(new Intent(this, AoVivo.class).putExtra("dispositivo", d.getDeviceName())));
            adicionar(l, ver);
            TextView ren = botao("Renomear", false);
            ren.setOnClickListener(v -> renomear(fabrica, nome, "O nome fica só nesta box.", novo -> {
                android.content.SharedPreferences.Editor e = getSharedPreferences("play", MODE_PRIVATE).edit();
                if (novo.isEmpty() || novo.equals(fabrica)) e.remove("aovivo.nome." + Uvc.chave(d)); else e.putString("aovivo.nome." + Uvc.chave(d), novo);
                e.apply();
                mostrar();
            }));
            adicionar(l, ren);
        }
        if (placas.size() == 1) ((View) corpo.getChildAt(0)).requestFocus();
    }

    interface AoNomear { void nome(String n); }

    private void renomear(String fabrica, String atual, String nota, AoNomear ok) {
        EditText e = new EditText(this);
        e.setText(atual); e.setSelectAllOnFocus(true); e.setSingleLine(true);
        e.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN);
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(20), dp(8), dp(20), 0);
        c.addView(e);
        TextView n = new TextView(this);
        n.setText(nota + " Nome de fábrica: " + fabrica + ".");
        n.setPadding(0, dp(6), 0, 0);
        c.addView(n);
        new AlertDialog.Builder(this)
            .setTitle("Nome da placa")
            .setView(c)
            .setPositiveButton("Salvar", (d, i) -> ok.nome(e.getText().toString().trim()))
            .setNeutralButton("Usar o de fábrica", (d, i) -> ok.nome(""))
            .setNegativeButton("Cancelar", null)
            .show();
    }

    // ---------- No Ar ----------
    private final Runnable atualizarAr = () -> { if (visivel && AR.equals(sub)) carregarAr(false); };

    private void carregarAr(boolean primeira) {
        if (primeira) vazio("Procurando placas ligadas no Umbrel…", null);
        Api.pedir(this, "GET", "/api/aovivo", null, j -> {
            if (!AR.equals(sub) || !visivel) return;
            ultimaAr = j;
            String a = j.toString();
            if (!a.equals(assinaturaAr)) { assinaturaAr = a; mostrarAr(j); }
            h.postDelayed(atualizarAr, 5000);
        }, (msg, st) -> {
            if (!AR.equals(sub) || !visivel) return;
            if (primeira || assinaturaAr.isEmpty()) vazio("Não deu para falar com o Umbrel.", msg);
            h.postDelayed(atualizarAr, 5000);
        });
    }

    private static String nomeQualidade(JSONObject j, String id) {
        JSONArray q = j.optJSONArray("qualidades");
        for (int i = 0; q != null && i < q.length(); i++) if (id.equals(q.optJSONObject(i).optString("id"))) return q.optJSONObject(i).optString("nome").replaceAll(" \\(.*\\)", "");
        return id;
    }

    private void mostrarAr(JSONObject j) {
        if (!j.optBoolean("disponivel")) { vazio("A transmissão pelo Umbrel não está funcionando.", j.optString("motivo", "")); return; }
        JSONArray fs = j.optJSONArray("fontes");
        if (fs == null || fs.length() == 0) { vazio("Nenhuma placa de captura ligada no Umbrel.", "Ligue a placa numa porta USB do servidor: ela aparece aqui sozinha, para todos os seus aparelhos."); return; }
        View focado = getCurrentFocus();
        String focadoTag = focado != null && focado.getTag() != null ? focado.getTag().toString() : null;
        corpo.removeAllViews();
        // 2.0.20: as placas abertas por outro app do Umbrel ficam numa lista recolhida no fim ("Em uso por outros
        // apps"), como no app do Mac, do iPhone e do iPad
        int livres = 0, presas = 0;
        for (int i = 0; i < fs.length(); i++) if (fs.optJSONObject(i).optBoolean("ocupada")) presas++; else livres++;
        if (livres == 0) { TextView t = texto("Nenhuma placa livre agora.", 16, 0xff94a3b8); t.setPadding(0, dp(6), 0, dp(14)); corpo.addView(t); }
        for (int i = 0; i < fs.length(); i++) if (!fs.optJSONObject(i).optBoolean("ocupada")) cartaoAr(j, fs.optJSONObject(i));
        if (presas > 0) {
            TextView alt = texto((presasAbertas ? "▾  " : "▸  ") + "Em uso por outros apps  (" + presas + ")", 15, 0xff94a3b8);
            alt.setPadding(dp(8), dp(8), dp(8), dp(8));
            alt.setBackgroundResource(R.drawable.botao);
            alt.setFocusable(true);
            alt.setTag("presas");
            alt.setOnClickListener(v -> { presasAbertas = !presasAbertas; mostrarAr(j); View x = corpo.findViewWithTag("presas"); if (x != null) x.requestFocus(); });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.bottomMargin = dp(12);
            corpo.addView(alt, lp);
            if (presasAbertas) for (int i = 0; i < fs.length(); i++) if (fs.optJSONObject(i).optBoolean("ocupada")) cartaoAr(j, fs.optJSONObject(i));
        }
        if (focadoTag != null) { View v = corpo.findViewWithTag(focadoTag); if (v != null) v.requestFocus(); }
    }

    private void cartaoAr(JSONObject j, JSONObject f) {
        {
            String id = f.optString("id");
            boolean presa = f.optBoolean("ocupada");
            JSONObject aj = f.optJSONObject("ajustes");
            JSONObject modo = f.optJSONObject("modo");
            StringBuilder d = new StringBuilder();
            if (modo != null) d.append(modo.optInt("saidaAltura")).append("p · ").append(Math.round(modo.optDouble("fps"))).append(" fps · ");
            if (aj != null) d.append(nomeQualidade(j, aj.optString("qualidade"))).append(" · ");
            d.append(f.optBoolean("temSom") ? (aj != null && aj.optBoolean("som", true) ? "com som" : "som desligado") : "sem som");
            int n = f.optInt("assistindo");
            if (n > 0) d.append(" · ").append(n).append(n == 1 ? " assistindo" : " assistindo");
            LinearLayout c = cartao(f.optString("nome"), presa ? "Aberta por outro app do Umbrel. Fica livre quando ele soltar a câmera." : d.toString(), n > 0);
            if (presa) c.setAlpha(0.7f);
            LinearLayout l = linhaBotoes(c);
            if (!presa) {
                TextView ver = botao("Assistir", true);
                ver.setTag("ver:" + id);
                ver.setOnClickListener(v -> startActivity(new Intent(this, NoAr.class).putExtra("fonte", id).putExtra("nome", f.optString("nome")).putExtra("json", f.toString())));
                adicionar(l, ver);
            }
            TextView ren = botao("Renomear", false);
            ren.setTag("nome:" + id);
            ren.setOnClickListener(v -> renomear(f.optString("nomeOriginal"), f.optString("nome"), "O nome vale para todos os seus aparelhos.", novo -> {
                try { Api.pedir(this, "PATCH", "/api/aovivo/" + id, new JSONObject().put("nome", novo), r -> { assinaturaAr = ""; carregarAr(false); }, this::falhou); } catch (Exception ignore) {}
            }));
            adicionar(l, ren);
            if (presa) return;
            TextView q = botao("Qualidade", false);
            q.setTag("qual:" + id);
            q.setOnClickListener(v -> qualidade(this, j, f, r -> { assinaturaAr = ""; carregarAr(false); }));
            adicionar(l, q);
        }
    }

    private void falhou(String m, int st) { Toast.makeText(this, m, Toast.LENGTH_LONG).show(); }

    interface AoSalvar { void ok(JSONObject r); }

    /** Janela de qualidade de uma placa do Umbrel (vale para todos os aparelhos). Usada aqui e no player No Ar. */
    static void qualidade(Activity a, JSONObject lista, JSONObject f, AoSalvar depois) {
        float dens = a.getResources().getDisplayMetrics().density;
        int p = Math.round(8 * dens);
        JSONObject aj0 = f.optJSONObject("ajustes");
        final String[] qual = { aj0 != null ? aj0.optString("qualidade", "alta") : "alta" };
        final int[] fps = { aj0 != null ? aj0.optInt("fps", 30) : 30 };
        final boolean[] som = { aj0 == null || aj0.optBoolean("som", true) };
        LinearLayout c = new LinearLayout(a);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(p * 3, p, p * 3, 0);
        Runnable[] redesenhar = new Runnable[1];
        redesenhar[0] = () -> {
            c.removeAllViews();
            c.addView(rotulo(a, "Imagem"));
            LinearLayout l1 = new LinearLayout(a);
            JSONArray qs = lista != null ? lista.optJSONArray("qualidades") : null;
            for (int i = 0; qs != null && i < qs.length(); i++) {
                JSONObject q = qs.optJSONObject(i);
                String id = q.optString("id");
                l1.addView(chip(a, q.optString("nome"), id.equals(qual[0]), v -> { qual[0] = id; redesenhar[0].run(); }), margem(p));
            }
            c.addView(rolar(a, l1));
            c.addView(rotulo(a, "Quadros por segundo"));
            LinearLayout l2 = new LinearLayout(a);
            l2.addView(chip(a, "30", fps[0] == 30, v -> { fps[0] = 30; redesenhar[0].run(); }), margem(p));
            if (f.optDouble("maxF", 30) >= 50) l2.addView(chip(a, "60", fps[0] == 60, v -> { fps[0] = 60; redesenhar[0].run(); }), margem(p));
            c.addView(l2);
            if (f.optBoolean("temSom")) {
                c.addView(rotulo(a, "Som"));
                LinearLayout l3 = new LinearLayout(a);
                l3.addView(chip(a, "Ligado", som[0], v -> { som[0] = true; redesenhar[0].run(); }), margem(p));
                l3.addView(chip(a, "Desligado", !som[0], v -> { som[0] = false; redesenhar[0].run(); }), margem(p));
                c.addView(l3);
            }
            TextView n = new TextView(a);
            n.setText("Vale para todos os seus aparelhos; quem estiver assistindo reconecta sozinho. Na internet do celular, a Leve ou a Média travam menos.");
            n.setTextColor(0xff94a3b8);
            n.setPadding(0, p * 2, 0, 0);
            c.addView(n);
        };
        redesenhar[0].run();
        new AlertDialog.Builder(a)
            .setTitle("Qualidade · " + f.optString("nome"))
            .setView(c)
            .setPositiveButton("Salvar", (d, i) -> {
                try {
                    JSONObject b = new JSONObject().put("qualidade", qual[0]).put("fps", fps[0]).put("som", som[0]);
                    Api.pedir(a, "PATCH", "/api/aovivo/" + f.optString("id"), b, r -> { if (depois != null) depois.ok(r); }, (m, st) -> Toast.makeText(a, m, Toast.LENGTH_LONG).show());
                } catch (Exception ignore) {}
            })
            .setNegativeButton("Cancelar", null)
            .show();
    }

    private static TextView rotulo(Context a, String t) {
        TextView v = new TextView(a);
        v.setText(t);
        v.setTextColor(0xff94a3b8);
        float d = a.getResources().getDisplayMetrics().density;
        v.setPadding(0, Math.round(12 * d), 0, Math.round(6 * d));
        return v;
    }

    private static View rolar(Context a, View v) {
        android.widget.HorizontalScrollView s = new android.widget.HorizontalScrollView(a);
        s.addView(v);
        return s;
    }

    private static LinearLayout.LayoutParams margem(int p) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = p;
        return lp;
    }

    private static TextView chip(Context a, String t, boolean on, View.OnClickListener ao) {
        TextView v = new TextView(a);
        float d = a.getResources().getDisplayMetrics().density;
        v.setText((on ? "✓ " : "") + t);
        v.setTextSize(15);
        v.setTextColor(on ? 0xff1a1205 : 0xffe2e8f0);
        v.setBackgroundResource(R.drawable.chip);
        v.setSelected(on);
        v.setPadding(Math.round(14 * d), Math.round(8 * d), Math.round(14 * d), Math.round(8 * d));
        v.setFocusable(true);
        v.setOnClickListener(ao);
        return v;
    }

}
