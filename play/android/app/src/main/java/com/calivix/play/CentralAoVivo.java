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
        chipAr = subAba(AR, "No Ar", "placas e câmeras do servidor");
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
        if (placas.isEmpty()) { vazio("Nenhuma placa de captura ligada nesta box.", "Ligue a placa no USB: ela aparece aqui sozinha. Para ver uma placa ligada no servidor, use No Ar."); return; }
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

    private void renomear(String fabrica, String atual, String nota, AoNomear ok) { renomear(fabrica, atual, nota, null, ok); }
    /** origem: o aplicativo que compartilha a câmera (o nome de lá não muda), ou nulo nas placas */
    private void renomear(String fabrica, String atual, String nota, String origem, AoNomear ok) {
        EditText e = new EditText(this);
        e.setText(atual); e.setSelectAllOnFocus(true); e.setSingleLine(true);
        e.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN);
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(20), dp(8), dp(20), 0);
        c.addView(e);
        TextView n = new TextView(this);
        n.setText(nota + (origem != null ? " Em " + origem + ", ela continua como “" + fabrica + "”." : " Nome de fábrica: " + fabrica + "."));
        n.setPadding(0, dp(6), 0, 0);
        c.addView(n);
        new AlertDialog.Builder(this)
            .setTitle(origem != null ? "Nome da câmera" : "Nome da placa")
            .setView(c)
            .setPositiveButton("Salvar", (d, i) -> ok.nome(e.getText().toString().trim()))
            .setNeutralButton(origem != null ? "Usar o original" : "Usar o de fábrica", (d, i) -> ok.nome(""))
            .setNegativeButton("Cancelar", null)
            .show();
    }

    // ---------- No Ar ----------
    private final Runnable atualizarAr = () -> { if (visivel && AR.equals(sub)) carregarAr(false); };

    private void carregarAr(boolean primeira) {
        if (primeira) vazio("Procurando placas e câmeras…", null);
        Api.pedir(this, "GET", "/api/aovivo", null, j -> {
            if (!AR.equals(sub) || !visivel) return;
            ultimaAr = j;
            String a = j.toString();
            if (!a.equals(assinaturaAr)) { assinaturaAr = a; mostrarAr(j); }
            else for (String id : vistasQuadro.keySet()) baixarQuadro(id);
            h.postDelayed(atualizarAr, 5000);
        }, (msg, st) -> {
            if (!AR.equals(sub) || !visivel) return;
            if (primeira || assinaturaAr.isEmpty()) vazio("Não deu para falar com o servidor.", msg);
            h.postDelayed(atualizarAr, 5000);
        });
    }

    private static String nomeQualidade(JSONObject j, String id) {
        JSONArray q = j.optJSONArray("qualidades");
        for (int i = 0; q != null && i < q.length(); i++) if (id.equals(q.optJSONObject(i).optString("id"))) return q.optJSONObject(i).optString("nome").replaceAll(" \\(.*\\)", "");
        return id;
    }

    private void mostrarAr(JSONObject j) {
        if (!j.optBoolean("disponivel")) { vazio("A transmissão pelo servidor não está funcionando.", j.optString("motivo", "")); return; }
        JSONArray fs = j.optJSONArray("fontes");
        if (fs == null) fs = new JSONArray();
        View focado = getCurrentFocus();
        String focadoTag = focado != null && focado.getTag() != null ? focado.getTag().toString() : null;
        corpo.removeAllViews();
        // 2.0.24: cada aparelho tem a sua lista de placas. No começo ela vem vazia; "Adicionar placa" mostra as placas
        // do Umbrel e só deixa adicionar as que nenhum outro app está usando (igual em todos os apps)
        java.util.Set<String> minhas = escolhidas();
        int naLista = 0, fora = 0;
        for (int i = 0; i < fs.length(); i++) if (minhas.contains(fs.optJSONObject(i).optString("id"))) naLista++; else fora++;
        if (naLista == 0) {
            TextView t = texto("Nada na sua lista ainda.", 17, Color.WHITE); t.setPadding(0, dp(10), 0, dp(4)); corpo.addView(t);
            TextView d = texto("Use Adicionar para escolher entre as placas ligadas no servidor e as câmeras de outros aplicativos.", 14, 0xff94a3b8); d.setPadding(0, 0, 0, dp(14)); corpo.addView(d);
        }
        // 2.0.35: cartões com a miniatura do que está passando em cada placa, como no app do iPhone
        // 2.0.65: em grupos, na ordem deles; no fim, as que não estão em nenhum
        vistasQuadro.clear();
        java.util.List<JSONObject> soltas = minhasFontes();
        JSONArray gs = gruposAr();
        int nGrupo = 0;
        for (int g = 0; g < gs.length(); g++) {
            String gid = gs.optJSONObject(g).optString("id"), gnome = gs.optJSONObject(g).optString("nome");
            java.util.List<JSONObject> dele = new java.util.ArrayList<>();
            for (JSONObject f : soltas) if (gid.equals(f.optString("grupo"))) dele.add(f);
            if (dele.isEmpty()) continue;
            soltas.removeAll(dele);
            comecarGrade(painelGrupo(gnome, dele.size(), nGrupo++, v -> editarGrupo(gid, gnome), "grupo:" + gid));
            for (JSONObject f : dele) naGrade(cartaoAr(j, f));
            fecharGrade();
        }
        if (!soltas.isEmpty()) {
            comecarGrade(nGrupo > 0 ? painelGrupo("Sem grupo", soltas.size(), -1, null, null) : corpo);
            for (JSONObject f : soltas) naGrade(cartaoAr(j, f));
            fecharGrade();
        }
        {
            TextView ad = botao("＋  Adicionar placa ou câmera" + (fora > 0 ? "  (" + fora + ")" : ""), naLista == 0);
            ad.setTag("adicionar");
            ad.setOnClickListener(v -> abrirAdicionar());
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.bottomMargin = dp(12);
            corpo.addView(ad, lp);
        }
        if (j.has("grupos") && naLista > 1) {
            TextView ng = botao("Novo grupo…", false);
            ng.setTag("novogrupo");
            ng.setOnClickListener(v -> editarGrupo(null, ""));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.bottomMargin = dp(12);
            corpo.addView(ng, lp);
        }
        TextView nota = texto("A lista é só desta box. Os nomes, os grupos e a qualidade valem para todos os seus aparelhos.", 13, 0xff94a3b8);
        corpo.addView(nota);
        if (focadoTag != null) { View v = corpo.findViewWithTag(focadoTag); if (v != null) v.requestFocus(); }
        else if (naLista == 0) { View v = corpo.findViewWithTag("adicionar"); if (v != null) v.requestFocus(); }
        if (dialogoAd != null && dialogoAd.isShowing()) encherAdicionar();
    }

    // ---------- grupos (2.0.65): guardados no servidor, iguais em todos os aparelhos ----------
    private JSONArray gruposAr() { JSONArray g = ultimaAr != null ? ultimaAr.optJSONArray("grupos") : null; return g != null ? g : new JSONArray(); }
    /** As transmissões da lista desta box, na ordem do servidor. */
    private java.util.List<JSONObject> minhasFontes() {
        java.util.List<JSONObject> l = new java.util.ArrayList<>();
        JSONArray fs = ultimaAr != null ? ultimaAr.optJSONArray("fontes") : null;
        java.util.Set<String> minhas = escolhidas();
        for (int i = 0; fs != null && i < fs.length(); i++) if (minhas.contains(fs.optJSONObject(i).optString("id"))) l.add(fs.optJSONObject(i));
        return l;
    }
    private void mandarGrupo(String metodo, String caminho, JSONObject b) { Api.pedir(this, metodo, caminho, b, r -> relerAr(), this::falhou); }

    private void escolherGrupo(JSONObject f) {
        JSONArray gs = gruposAr();
        String[] nomes = new String[gs.length() + 2];
        int atual = 0;
        nomes[0] = "Sem grupo";
        for (int i = 0; i < gs.length(); i++) {
            nomes[i + 1] = gs.optJSONObject(i).optString("nome");
            if (gs.optJSONObject(i).optString("id").equals(f.optString("grupo"))) atual = i + 1;
        }
        nomes[gs.length() + 1] = "Novo grupo…";
        new AlertDialog.Builder(this).setTitle("Grupo · " + f.optString("nome"))
            .setSingleChoiceItems(nomes, atual, (d, i) -> {
                d.dismiss();
                if (i == gs.length() + 1) editarGrupo(null, f.optString("id"));
                else mandarGrupo("PATCH", "/api/aovivo/" + f.optString("id"), corpoJson("grupo", i == 0 ? "" : gs.optJSONObject(i - 1).optString("id")));
            })
            .setNegativeButton("Cancelar", null).show();
    }

    /** Criar (id nulo; texto = a transmissão já marcada) ou editar um grupo (texto = o nome dele). */
    private void editarGrupo(String id, String texto) {
        java.util.List<JSONObject> fontes = minhasFontes();
        EditText e = new EditText(this);
        e.setText(id != null ? texto : ""); e.setHint("Nome, ex.: Casa"); e.setSingleLine(true);
        e.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN);
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(20), dp(8), dp(20), 0);
        c.addView(e);
        java.util.List<android.widget.CheckBox> caixas = new java.util.ArrayList<>();
        for (JSONObject f : fontes) {
            android.widget.CheckBox k = new android.widget.CheckBox(this);
            k.setText(f.optString("nome"));
            k.setChecked(id != null ? id.equals(f.optString("grupo")) : texto.equals(f.optString("id")));
            caixas.add(k);
            c.addView(k);
        }
        // trocar de lugar com o grupo vizinho desta tela; os que não aparecem aqui ficam onde estão
        java.util.List<String> todos = new java.util.ArrayList<>(), visiveis = new java.util.ArrayList<>();
        JSONArray gs = gruposAr();
        for (int i = 0; i < gs.length(); i++) {
            String g = gs.optJSONObject(i).optString("id");
            todos.add(g);
            for (JSONObject f : fontes) if (g.equals(f.optString("grupo"))) { visiveis.add(g); break; }
        }
        ScrollView sv = new ScrollView(this);
        sv.addView(c);
        AlertDialog.Builder b = new AlertDialog.Builder(this)
            .setTitle(id == null ? "Novo grupo" : "Editar grupo")
            .setView(sv)
            .setPositiveButton("Salvar", null)
            .setNegativeButton("Cancelar", null);
        if (id != null) b.setNeutralButton("Desfazer grupo", (d, i) -> mandarGrupo("DELETE", "/api/aovivo/grupos/" + id, null));
        AlertDialog dlg = b.create();
        int onde = id == null ? -1 : visiveis.indexOf(id);
        if (onde >= 0) for (int passo = -1; passo <= 1; passo += 2) {
            int alvo = onde + passo;
            if (alvo < 0 || alvo >= visiveis.size()) continue;
            TextView m = botao(passo < 0 ? "Subir na tela" : "Descer na tela", false);
            m.setOnClickListener(v -> {
                java.util.Collections.swap(todos, todos.indexOf(id), todos.indexOf(visiveis.get(alvo)));
                dlg.dismiss();
                try { mandarGrupo("PATCH", "/api/aovivo/grupos/" + id, new JSONObject().put("ordem", new JSONArray(todos))); } catch (org.json.JSONException ignore) {}
            });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.topMargin = dp(8);
            c.addView(m, lp);
        }
        dlg.show();
        // fica aberta se faltar o nome ou a transmissão
        dlg.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            JSONArray por = new JSONArray(), tirar = new JSONArray();
            for (int i = 0; i < caixas.size(); i++) (caixas.get(i).isChecked() ? por : tirar).put(fontes.get(i).optString("id"));
            String nome = e.getText().toString().trim();
            if (nome.isEmpty()) { e.requestFocus(); Toast.makeText(this, "Dê um nome ao grupo", Toast.LENGTH_LONG).show(); return; }
            if (id == null && por.length() == 0) { Toast.makeText(this, "Escolha pelo menos uma transmissão", Toast.LENGTH_LONG).show(); return; }
            dlg.dismiss();
            try { mandarGrupo(id == null ? "POST" : "PATCH", "/api/aovivo/grupos" + (id == null ? "" : "/" + id), new JSONObject().put("nome", nome).put("por", por).put("tirar", tirar)); } catch (org.json.JSONException ignore) {}
        });
    }

    // ---------- lista desta box ----------
    private java.util.Set<String> escolhidas() {
        return new java.util.HashSet<>(getSharedPreferences("play", MODE_PRIVATE).getStringSet("aovivo.lista", new java.util.HashSet<>()));
    }
    private void guardarEscolhidas(java.util.Set<String> v) {
        getSharedPreferences("play", MODE_PRIVATE).edit().putStringSet("aovivo.lista", new java.util.HashSet<>(v)).apply();
    }

    private AlertDialog dialogoAd;
    private LinearLayout listaAd;

    private void abrirAdicionar() {
        listaAd = new LinearLayout(this);
        listaAd.setOrientation(LinearLayout.VERTICAL);
        listaAd.setPadding(dp(20), dp(6), dp(20), dp(6));
        ScrollView sv = new ScrollView(this);
        sv.addView(listaAd);
        dialogoAd = new AlertDialog.Builder(this)
            .setTitle("Adicionar placa ou câmera")
            .setView(sv)
            .setNeutralButton("Outro servidor…", (d, i) -> outroServidor())
            .setPositiveButton("Pronto", null)
            .create();
        dialogoAd.setOnDismissListener(d -> { dialogoAd = null; assinaturaAr = ""; if (ultimaAr != null) mostrarAr(ultimaAr); });
        aplicativosAd = null;
        encherAdicionar();
        dialogoAd.show();
        procurarAplicativos("", l -> { aplicativosAd = l; encherAdicionar(); });
    }

    // ---------- câmeras compartilhadas por outros aplicativos (docs/cameras-compartilhadas.md) ----------
    private JSONArray aplicativosAd; // deste servidor; null enquanto procura
    private interface Achados { void ok(JSONArray l); }

    private static JSONObject corpoJson(String k, String v) {
        JSONObject o = new JSONObject();
        try { o.put(k, v); } catch (org.json.JSONException e) { throw new IllegalStateException(e); }
        return o;
    }
    private void procurarAplicativos(String endereco, Achados a) {
        Api.pedir(this, "POST", "/api/aovivo/procurar", corpoJson("endereco", endereco), j -> {
            JSONArray l = j.optJSONArray("aplicativos");
            a.ok(l != null ? l : new JSONArray());
        }, (msg, st) -> {
            a.ok(new JSONArray());
            if (!endereco.isEmpty()) Toast.makeText(this, msg, Toast.LENGTH_LONG).show();
        });
    }
    private void pedirAcesso(String id) {
        Api.pedir(this, "POST", "/api/aovivo/conexoes", corpoJson("id", id), j -> relerAr(), (msg, st) -> Toast.makeText(this, msg, Toast.LENGTH_LONG).show());
    }
    private void relerAr() { h.removeCallbacks(atualizarAr); assinaturaAr = ""; carregarAr(false); }

    private void outroServidor() {
        EditText e = new EditText(this);
        e.setSingleLine(true);
        e.setHint("192.168.0.10");
        e.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_URI);
        new AlertDialog.Builder(this).setTitle("Endereço do servidor").setView(e)
            .setPositiveButton("Procurar", (d, i) -> {
                if (e.getText().toString().trim().isEmpty()) return;
                Toast.makeText(this, "Procurando…", Toast.LENGTH_SHORT).show();
                procurarAplicativos(e.getText().toString().trim(), this::escolherAplicativo);
            })
            .setNegativeButton("Cancelar", null).show();
    }
    private void escolherAplicativo(JSONArray l) {
        if (isFinishing()) return;
        if (l.length() == 0) { Toast.makeText(this, "Nenhum aplicativo desse servidor está compartilhando câmeras.", Toast.LENGTH_LONG).show(); return; }
        String[] nomes = new String[l.length()];
        for (int i = 0; i < nomes.length; i++) nomes[i] = nomeAplicativo(l.optJSONObject(i));
        new AlertDialog.Builder(this).setTitle("Pedir acesso a")
            .setItems(nomes, (d, i) -> { pedirAcesso(l.optJSONObject(i).optString("id")); abrirAdicionar(); })
            .setNegativeButton("Cancelar", null).show();
    }
    private static String nomeAplicativo(JSONObject a) {
        String s = a.optString("servidor");
        return a.optString("app") + (s.isEmpty() ? "" : " · " + s);
    }
    /** Os pedidos e os aplicativos deste servidor, no fim da janela Adicionar. */
    private void encherAplicativos() {
        JSONArray cs = ultimaAr.optJSONArray("conexoes");
        if (cs == null) return; // servidor antigo
        java.util.Set<String> vistos = new java.util.HashSet<>();
        for (int i = 0; i < cs.length(); i++) {
            JSONObject c = cs.optJSONObject(i);
            vistos.add(c.optString("id"));
            String est = c.optString("estado"), erro = c.optString("erro");
            int n = c.optInt("cameras");
            String d = "pendente".equals(est) ? "Aprove o pedido em " + c.optString("app") + ". Confira o código " + c.optString("codigo") + "."
                : !erro.isEmpty() ? erro : n == 1 ? "1 câmera no No Ar" : n + " câmeras no No Ar";
            TextView t = texto(nomeAplicativo(c) + "\n" + d, 14, 0xff64748b);
            t.setPadding(0, dp(8), 0, dp(8));
            listaAd.addView(t);
            if (!"pendente".equals(est) && !"ligada".equals(est)) botaoAcesso("Pedir de novo", c.optString("id"));
        }
        for (int i = 0; aplicativosAd != null && i < aplicativosAd.length(); i++) {
            JSONObject a = aplicativosAd.optJSONObject(i);
            if (!vistos.contains(a.optString("id"))) botaoAcesso("Pedir acesso às câmeras de " + nomeAplicativo(a), a.optString("id"));
        }
    }
    private void botaoAcesso(String rotulo, String id) {
        TextView b = botao(rotulo, true);
        b.setTag("app:" + id);
        b.setOnClickListener(v -> pedirAcesso(id));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(8);
        listaAd.addView(b, lp);
    }

    private void encherAdicionar() {
        if (listaAd == null || ultimaAr == null) return;
        View focado = dialogoAd != null && dialogoAd.getWindow() != null ? dialogoAd.getWindow().getCurrentFocus() : null;
        String focadoTag = focado != null && focado.getTag() != null ? focado.getTag().toString() : null;
        listaAd.removeAllViews();
        TextView exp = texto("Placas ligadas no servidor e câmeras de outros aplicativos. Câmeras de rede são cadastradas no navegador, no Mac ou no iPhone.", 14, 0xff64748b);
        exp.setPadding(0, 0, 0, dp(10));
        listaAd.addView(exp);
        JSONArray fs = ultimaAr.optJSONArray("fontes");
        java.util.Set<String> minhas = escolhidas();
        int n = 0;
        for (int i = 0; fs != null && i < fs.length(); i++) {
            JSONObject f = fs.optJSONObject(i);
            String id = f.optString("id");
            if (minhas.contains(id)) continue;
            n++;
            boolean presa = f.optBoolean("ocupada");
            TextView b = botao(presa ? f.optString("nome") + "  ·  em uso por outro app" : "＋  " + f.optString("nome"), !presa);
            b.setTag("ad:" + id);
            if (presa) { b.setAlpha(0.5f); b.setFocusable(false); b.setTextColor(0xff64748b); b.setBackgroundResource(0); }
            else b.setOnClickListener(v -> {
                java.util.Set<String> m = escolhidas(); m.add(id); guardarEscolhidas(m);
                assinaturaAr = ""; mostrarAr(ultimaAr);
                View r = listaAd.findViewWithTag("ad:" + id);
                if (r == null && listaAd.getChildCount() > 1) listaAd.getChildAt(1).requestFocus();
            });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
            lp.bottomMargin = dp(8);
            listaAd.addView(b, lp);
        }
        if (n == 0) listaAd.addView(texto(fs == null || fs.length() == 0 ? "Nenhuma placa ou câmera ligada no servidor." : "Todas as placas e câmeras já estão na sua lista.", 15, 0xff64748b));
        encherAplicativos();
        if (focadoTag != null) { View v = listaAd.findViewWithTag(focadoTag); if (v != null && v.isFocusable()) v.requestFocus(); }
    }

    // ---------- cartões das placas (No Ar) ----------
    // A miniatura de cada placa é um quadro da imagem dela (GET /api/aovivo/<id>/quadro.jpg), renovado a cada minuto;
    // fica guardada entre uma montagem e outra da lista, para a imagem não piscar.
    private static final java.util.Map<String, android.graphics.Bitmap> QUADROS = new java.util.HashMap<>();
    private static final java.util.Map<String, Long> QUADRO_EM = new java.util.HashMap<>();
    private final java.util.Map<String, android.widget.ImageView> vistasQuadro = new java.util.HashMap<>();
    private LinearLayout grade, linhaGrade;
    private int colunas, coluna;

    /** Caixa na proporção 16:9 (a largura vem da coluna da grade). */
    private static final class Caixa169 extends android.widget.FrameLayout {
        Caixa169(Context c) { super(c); }
        @Override protected void onMeasure(int w, int hh) {
            int largura = MeasureSpec.getSize(w);
            super.onMeasure(w, MeasureSpec.makeMeasureSpec(largura * 9 / 16, MeasureSpec.EXACTLY));
        }
    }

    // 2.0.66: cada grupo num painel, com uma das cores da marca (rosa, âmbar, ciano, na ordem da tela)
    private static final int[] CORES_GRUPO = { 0xfff43f5e, 0xfff59e0b, 0xff22d3ee };
    /** posicao -1: as transmissões sem grupo, num painel neutro. */
    private LinearLayout painelGrupo(String nome, int quantas, int posicao, View.OnClickListener editar, String tag) {
        int cor = posicao < 0 ? 0xff64748b : CORES_GRUPO[posicao % 3], cor2 = posicao < 0 ? 0xffcbd5e1 : CORES_GRUPO[(posicao + 1) % 3];
        LinearLayout p = new LinearLayout(this);
        p.setOrientation(LinearLayout.VERTICAL);
        p.setPadding(dp(16), dp(16), dp(16), 0);
        int rgb = cor & 0xffffff;
        android.graphics.drawable.GradientDrawable f = new android.graphics.drawable.GradientDrawable(
            android.graphics.drawable.GradientDrawable.Orientation.TL_BR, new int[] { 0x38000000 | rgb, 0x0c000000 | rgb, 0x0c000000 | rgb });
        f.setCornerRadius(dp(22));
        f.setStroke(Math.max(1, dp(1)), 0x73000000 | rgb);
        p.setBackground(f);
        LinearLayout cab = new LinearLayout(this);
        cab.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout nomes = new LinearLayout(this);
        nomes.setOrientation(LinearLayout.VERTICAL);
        // o nome em letra forte e degradê, como o nome do Calivix
        TextView t = texto(nome, posicao < 0 ? 21 : 27, cor);
        t.setTypeface(Typeface.create("sans-serif-black", Typeface.NORMAL));
        t.setSingleLine(true); t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.getPaint().setShader(new android.graphics.LinearGradient(0, 0, Math.max(1, t.getPaint().measureText(nome)), 0, cor, cor2, android.graphics.Shader.TileMode.CLAMP));
        nomes.addView(t);
        nomes.addView(texto(quantas == 1 ? "1 transmissão" : quantas + " transmissões", 13, 0xff94a3b8));
        cab.addView(nomes, new LinearLayout.LayoutParams(0, -2, 1));
        if (editar != null) {
            TextView ed = botao("Editar", false);
            ed.setTag(tag);
            ed.setContentDescription("Editar o grupo " + nome);
            ed.setOnClickListener(editar);
            cab.addView(ed);
        }
        LinearLayout.LayoutParams lc = new LinearLayout.LayoutParams(-1, -2);
        lc.bottomMargin = dp(14);
        p.addView(cab, lc);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(6); lp.bottomMargin = dp(26);
        corpo.addView(p, lp);
        return p;
    }

    private void comecarGrade(LinearLayout onde) {
        int largura = getResources().getDisplayMetrics().widthPixels - dp(onde == corpo ? 32 : 64);
        colunas = Math.max(1, largura / dp(300));
        grade = new LinearLayout(this);
        grade.setOrientation(LinearLayout.VERTICAL);
        onde.addView(grade, new LinearLayout.LayoutParams(-1, -2));
        linhaGrade = null; coluna = 0;
    }

    private void naGrade(View v) {
        if (linhaGrade == null || coluna == colunas) {
            linhaGrade = new LinearLayout(this);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
            lp.bottomMargin = dp(18);
            grade.addView(linhaGrade, lp);
            coluna = 0;
        }
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -2, 1);
        if (coluna > 0) lp.leftMargin = dp(14);
        linhaGrade.addView(v, lp);
        coluna++;
    }

    /** Completa a última linha com espaços vazios: os cartões ficam todos da mesma largura. */
    private void fecharGrade() { while (linhaGrade != null && coluna < colunas) naGrade(new View(this)); }

    private TextView selo(String t, int fundo) {
        TextView v = texto(t, 11, Color.WHITE);
        v.setTypeface(Typeface.DEFAULT_BOLD);
        v.setPadding(dp(7), dp(3), dp(7), dp(3));
        v.setBackgroundResource(fundo);
        v.setGravity(Gravity.CENTER_VERTICAL);
        return v;
    }

    private View cartaoAr(JSONObject j, JSONObject f) {
        String id = f.optString("id"), nome = f.optString("nome");
        boolean presa = f.optBoolean("ocupada");
        JSONObject aj = f.optJSONObject("ajustes");
        JSONObject modo = f.optJSONObject("modo");
        StringBuilder d = new StringBuilder();
        boolean omni = f.has("origem");
        if (omni) d.append(f.optString("origem")).append(" · ");
        if (modo != null) d.append(modo.optInt("saidaAltura")).append("p · ").append(Math.round(modo.optDouble("fps"))).append(" fps · ");
        if (aj != null) d.append(omni && "maxima".equals(aj.optString("qualidade")) ? "Original" : nomeQualidade(j, aj.optString("qualidade"))).append(" · ");
        d.append(f.optBoolean("temSom") ? (aj != null && aj.optBoolean("som", true) ? "com som" : "som desligado") : "sem som");
        int n = f.optInt("assistindo");

        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setFocusable(true);
        c.setClickable(true);
        c.setTag("ver:" + id);

        // a imagem: miniatura, selos, botão de tocar e o "…"
        Caixa169 img = new Caixa169(this);
        android.graphics.drawable.GradientDrawable fundo = new android.graphics.drawable.GradientDrawable();
        fundo.setColor(0xff141a33);
        fundo.setCornerRadius(dp(12));
        img.setBackground(fundo);
        img.setOutlineProvider(android.view.ViewOutlineProvider.BACKGROUND);
        img.setClipToOutline(true);
        img.setDuplicateParentStateEnabled(true);
        img.setForeground(getDrawable(R.drawable.moldura_foco));
        android.widget.ImageView sinal = new android.widget.ImageView(this);
        sinal.setImageResource(R.drawable.ic_sinal);
        img.addView(sinal, new android.widget.FrameLayout.LayoutParams(dp(40), dp(40), Gravity.CENTER));
        android.widget.ImageView quadro = new android.widget.ImageView(this);
        quadro.setScaleType(android.widget.ImageView.ScaleType.CENTER_CROP);
        android.graphics.Bitmap b = QUADROS.get(id);
        if (b != null) quadro.setImageBitmap(b);
        img.addView(quadro, new android.widget.FrameLayout.LayoutParams(-1, -1));
        vistasQuadro.put(id, quadro);

        LinearLayout selos = new LinearLayout(this);
        selos.setPadding(dp(8), dp(8), dp(8), dp(8));
        selos.addView(selo(presa ? "EM USO" : "AO VIVO", presa ? R.drawable.selo_escuro : R.drawable.selo));
        if (n > 0) {
            TextView olho = selo(String.valueOf(n), R.drawable.selo_escuro);
            android.graphics.drawable.Drawable o = getDrawable(R.drawable.ic_olho);
            if (o != null) { o.setBounds(0, 0, dp(13), dp(13)); olho.setCompoundDrawables(o, null, null, null); olho.setCompoundDrawablePadding(dp(4)); }
            LinearLayout.LayoutParams lo = new LinearLayout.LayoutParams(-2, -2);
            lo.leftMargin = dp(6);
            selos.addView(olho, lo);
        }
        img.addView(selos, new android.widget.FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.START));
        if (!presa) {
            android.widget.ImageView tocar = new android.widget.ImageView(this);
            tocar.setImageResource(R.drawable.ic_tocar);
            tocar.setBackgroundResource(R.drawable.circulo_tocar);
            tocar.setPadding(dp(15), dp(15), dp(13), dp(15));
            img.addView(tocar, new android.widget.FrameLayout.LayoutParams(dp(52), dp(52), Gravity.CENTER));
        }
        TextView mais = texto("•••", 13, Color.WHITE);
        mais.setTypeface(Typeface.DEFAULT_BOLD);
        mais.setGravity(Gravity.CENTER);
        android.graphics.drawable.GradientDrawable capsula = new android.graphics.drawable.GradientDrawable();
        capsula.setColor(0x8c000000);
        capsula.setCornerRadius(dp(15));
        mais.setBackground(capsula);
        android.widget.FrameLayout.LayoutParams lm = new android.widget.FrameLayout.LayoutParams(dp(40), dp(30), Gravity.TOP | Gravity.END);
        lm.setMargins(0, dp(6), dp(6), 0);
        img.addView(mais, lm);
        mais.setOnClickListener(v -> menuPlaca(j, f, mais));
        c.addView(img, new LinearLayout.LayoutParams(-1, -2));

        TextView t = texto(nome, 16, Color.WHITE);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setPadding(dp(2), dp(8), dp(2), 0);
        c.addView(t);
        TextView ds = texto(presa ? "Aberta por outro app do Umbrel. Fica livre quando ele soltar a câmera." : d.toString(), 13, 0xff94a3b8);
        ds.setMaxLines(2);
        ds.setPadding(dp(2), dp(2), dp(2), 0);
        c.addView(ds);

        if (presa) c.setAlpha(0.6f);
        // tocar (ou OK no controle) assiste; segurar (ou a tecla de menu) abre o "…"
        c.setOnClickListener(v -> {
            if (presa) { menuPlaca(j, f, mais); return; }
            startActivity(new Intent(this, NoAr.class).putExtra("fonte", id).putExtra("nome", nome).putExtra("json", f.toString()));
        });
        c.setOnLongClickListener(v -> { menuPlaca(j, f, mais); return true; });
        c.setOnKeyListener((v, k, e) -> {
            if (k == android.view.KeyEvent.KEYCODE_MENU && e.getAction() == android.view.KeyEvent.ACTION_UP) { menuPlaca(j, f, mais); return true; }
            return false;
        });
        baixarQuadro(id);
        return c;
    }

    /** O "…" de uma placa: Renomear, Qualidade e Tirar da lista. */
    private void menuPlaca(JSONObject j, JSONObject f, View ancora) {
        String id = f.optString("id");
        boolean presa = f.optBoolean("ocupada");
        android.widget.PopupMenu m = new android.widget.PopupMenu(this, ancora);
        m.getMenu().add(0, 1, 0, "Renomear");
        if (!presa) m.getMenu().add(0, 2, 1, "Qualidade");
        if (j.has("grupos")) m.getMenu().add(0, 4, 2, "Grupo");
        m.getMenu().add(0, 3, 3, "Tirar da lista");
        m.setOnMenuItemClickListener(it -> {
            if (it.getItemId() == 1) renomear(f.optString("nomeOriginal"), f.optString("nome"), "O nome vale para todos os seus aparelhos.", f.has("origem") && !"Câmera de rede".equals(f.optString("origem")) ? f.optString("origem") : null, novo -> {
                try { Api.pedir(this, "PATCH", "/api/aovivo/" + id, new JSONObject().put("nome", novo), r -> { assinaturaAr = ""; carregarAr(false); }, this::falhou); } catch (Exception ignore) {}
            });
            else if (it.getItemId() == 2) qualidade(this, j, f, r -> { assinaturaAr = ""; carregarAr(false); });
            else if (it.getItemId() == 4) escolherGrupo(f);
            else { java.util.Set<String> s = escolhidas(); s.remove(id); guardarEscolhidas(s); assinaturaAr = ""; mostrarAr(j); }
            return true;
        });
        m.show();
    }

    /** Baixa o quadro novo de uma placa (no máximo um por minuto); a imagem anterior fica até ele chegar. */
    private void baixarQuadro(String id) {
        Long em = QUADRO_EM.get(id);
        long agora = System.currentTimeMillis();
        if (em != null && agora - em < 60000) return;
        QUADRO_EM.put(id, agora);
        final String url = Api.url(this, "/api/aovivo/" + android.net.Uri.encode(id) + "/quadro.jpg");
        Api.FILA.execute(() -> {
            android.graphics.Bitmap bmp = null;
            try {
                java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
                c.setConnectTimeout(8000); c.setReadTimeout(15000);
                if (c.getResponseCode() == 200) try (java.io.InputStream in = c.getInputStream()) { bmp = android.graphics.BitmapFactory.decodeStream(in); }
            } catch (Exception ignore) {}
            if (bmp == null) { h.post(() -> QUADRO_EM.remove(id)); return; } // tenta de novo na próxima volta
            final android.graphics.Bitmap fim = bmp;
            h.post(() -> {
                QUADROS.put(id, fim);
                android.widget.ImageView v = vistasQuadro.get(id);
                if (v != null) v.setImageBitmap(fim);
            });
        });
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
