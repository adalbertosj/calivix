package com.calivix.play;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.text.Editable;
import android.text.InputType;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.GridLayoutManager;
import androidx.recyclerview.widget.RecyclerView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.TreeMap;

/** Tela inicial: entrar no servidor e navegar pelos vídeos (continuar, todos, pastas e categorias). */
public class Inicio extends Activity {
    private static final String CONTINUAR = "continuar", TODOS = "todos", PASTAS = "pastas", AO_VIVO = "aovivo";

    private Api.Catalogo cat;
    private String aba = "";
    private String busca = "";
    private String pastaBib = null, pastaCaminho = "";
    private LinearLayout chips;
    private RecyclerView lista;
    private GridLayoutManager grade;
    private Adaptador adaptador;
    private TextView vazio;
    private EditText campoBusca;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        aba = Ajustes.aba(this);
        if (Ajustes.token(this).isEmpty()) telaEntrar(null);
        else montar();
    }

    @Override
    protected void onResume() {
        super.onResume();
        aberto = true;
        Tailscale.religar(this);
        if (lista != null) carregar();
    }

    @Override
    protected void onPause() {
        super.onPause();
        aberto = false;
        if (lista != null) lista.removeCallbacks(tentarDeNovo);
    }

    // 2.0.40: sem conexão (Tailscale religando, rede do chip voltando), tenta de novo sozinho a cada 4 s
    private boolean aberto;
    private final Runnable tentarDeNovo = () -> { if (aberto && cat == null) carregar(); };

    private int dp(float v) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics())); }

    private TextView texto(String t, float tam, int cor) {
        TextView v = new TextView(this);
        v.setText(t); v.setTextSize(tam); v.setTextColor(cor);
        return v;
    }

    private EditText campo(String dica) {
        EditText e = new EditText(this);
        e.setHint(dica); e.setHintTextColor(0xff64748b); e.setTextColor(Color.WHITE); e.setSingleLine(true);
        e.setBackgroundResource(R.drawable.campo);
        e.setPadding(dp(12), dp(10), dp(12), dp(10));
        e.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN);
        return e;
    }

    // ---------- entrar ----------

    private void telaEntrar(String erro) {
        lista = null;
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.VERTICAL);
        r.setGravity(Gravity.CENTER_HORIZONTAL);
        r.setPadding(dp(24), dp(24), dp(24), dp(24));
        LinearLayout caixa = new LinearLayout(this);
        caixa.setOrientation(LinearLayout.VERTICAL);
        ImageView ic = new ImageView(this);
        ic.setImageResource(R.mipmap.ic_launcher);
        caixa.addView(ic, new LinearLayout.LayoutParams(dp(64), dp(64)));
        TextView t = texto("Calivix", 24, Color.WHITE);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, dp(8), 0, dp(4));
        caixa.addView(t);
        caixa.addView(texto("Endereço do servidor e a senha criada na página do Calivix no Umbrel.", 14, 0xff94a3b8));
        EditText srv = campo("Servidor (ex.: http://100.67.135.90:8798)");
        String s = Ajustes.servidor(this);
        srv.setText(s.isEmpty() ? Ajustes.SERVIDOR_PADRAO : s);
        srv.setInputType(InputType.TYPE_TEXT_VARIATION_URI);
        EditText senha = campo("Senha");
        senha.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        // sem o teclado de tela cheia da box: o campo e as mensagens continuam visíveis enquanto se digita
        int semTelaCheia = EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN;
        senha.setImeOptions(EditorInfo.IME_ACTION_GO | semTelaCheia);
        srv.setImeOptions(EditorInfo.IME_ACTION_NEXT | semTelaCheia);
        EditText confirma = campo("Repita a senha");
        confirma.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        confirma.setImeOptions(EditorInfo.IME_ACTION_GO | semTelaCheia);
        confirma.setVisibility(View.GONE);
        TextView msg = texto(erro == null ? "" : erro, 13, 0xfff43f5e);
        TextView entrar = texto("Entrar", 16, 0xff1a1205);
        entrar.setBackgroundColor(0xfff59e0b);
        entrar.setGravity(Gravity.CENTER);
        entrar.setPadding(dp(12), dp(12), dp(12), dp(12));
        entrar.setFocusable(true);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(12);
        caixa.addView(srv, lp);
        caixa.addView(senha, new LinearLayout.LayoutParams(lp));
        caixa.addView(confirma, new LinearLayout.LayoutParams(lp));
        caixa.addView(msg, new LinearLayout.LayoutParams(lp));
        caixa.addView(entrar, new LinearLayout.LayoutParams(lp));
        r.addView(caixa, new LinearLayout.LayoutParams(Math.min(dp(420), getResources().getDisplayMetrics().widthPixels - dp(48)), -2));
        android.widget.ScrollView sv = new android.widget.ScrollView(this);
        sv.addView(r);
        setContentView(sv);
        final boolean[] criar = {false};
        // servidor ainda sem senha: a primeira senha pode ser criada aqui mesmo
        Runnable sondar = () -> {
            String fb = baseDe(srv);
            Api.FILA.execute(() -> {
                try {
                    JSONObject j = Api.chamar(fb, null, "GET", "/api/situacao", null);
                    boolean sem = !j.optBoolean("configurado", true);
                    runOnUiThread(() -> {
                        criar[0] = sem;
                        confirma.setVisibility(sem ? View.VISIBLE : View.GONE);
                        senha.setHint(sem ? "Crie uma senha (6 ou mais caracteres)" : "Senha");
                        entrar.setText(sem ? "Criar senha e entrar" : "Entrar");
                        senha.setImeOptions((sem ? EditorInfo.IME_ACTION_NEXT : EditorInfo.IME_ACTION_GO) | semTelaCheia);
                    });
                } catch (Exception ignored) {}
            });
        };
        sondar.run();
        srv.setOnFocusChangeListener((v, f) -> { if (!f) sondar.run(); });
        Runnable ir = () -> {
            final String fb = baseDe(srv);
            String s1 = senha.getText().toString();
            if (criar[0] && !s1.equals(confirma.getText().toString())) { msg.setText("As duas senhas não são iguais."); return; }
            if (s1.isEmpty()) { msg.setText("Digite a senha."); senha.requestFocus(); return; }
            esconderTeclado(senha);
            msg.setTextColor(0xff94a3b8);
            msg.setText(criar[0] ? "Criando a senha…" : "Entrando…");
            Api.FILA.execute(() -> {
                try {
                    JSONObject j = Api.chamar(fb, null, "POST", criar[0] ? "/api/configurar" : "/api/entrar",
                            new JSONObject().put("senha", s1).put("aparelho", Ajustes.nomeAparelho(this)));
                    runOnUiThread(() -> { Ajustes.sessao(this, fb, j.optString("token")); montar(); });
                } catch (Api.ErroApi e) {
                    runOnUiThread(() -> { msg.setTextColor(0xfff43f5e); msg.setText(e.getMessage()); Toast.makeText(this, e.getMessage(), Toast.LENGTH_LONG).show(); });
                } catch (Exception e) {
                    runOnUiThread(() -> { msg.setTextColor(0xfff43f5e); msg.setText("Não encontrei o servidor nesse endereço. O aparelho está na Tailnet?"); });
                }
            });
        };
        entrar.setOnClickListener(v -> ir.run());
        // qualquer tecla de confirmação do teclado (Ir, Concluído, Enter, a seta verde) envia
        android.widget.TextView.OnEditorActionListener enviar = (v, a, e) -> {
            if (v == senha && criar[0]) { confirma.requestFocus(); return true; }
            if (e != null && e.getAction() != android.view.KeyEvent.ACTION_DOWN) return true;
            ir.run();
            return true;
        };
        senha.setOnEditorActionListener(enviar);
        confirma.setOnEditorActionListener(enviar);
    }

    private static String baseDe(EditText srv) {
        String base = srv.getText().toString().trim().replaceAll("/+$", "");
        return base.startsWith("http") ? base : "http://" + base;
    }

    private void esconderTeclado(View v) {
        android.view.inputmethod.InputMethodManager im = getSystemService(android.view.inputmethod.InputMethodManager.class);
        if (im != null) im.hideSoftInputFromWindow(v.getWindowToken(), 0);
    }

    // ---------- catálogo ----------

    private void montar() {
        LinearLayout r = new LinearLayout(this);
        r.setOrientation(LinearLayout.VERTICAL);
        r.setPadding(dp(16), dp(10), dp(16), 0);

        LinearLayout topo = new LinearLayout(this);
        topo.setGravity(Gravity.CENTER_VERTICAL);
        ImageView ic = new ImageView(this);
        ic.setImageResource(R.mipmap.ic_launcher);
        topo.addView(ic, new LinearLayout.LayoutParams(dp(36), dp(36)));
        TextView nome = texto("Calivix", 20, Color.WHITE);
        nome.setTypeface(Typeface.DEFAULT_BOLD);
        nome.setPadding(dp(10), 0, dp(16), 0);
        topo.addView(nome);
        campoBusca = campo("Buscar vídeo");
        campoBusca.setText(busca);
        campoBusca.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b2, int c) {}
            @Override public void onTextChanged(CharSequence s, int a, int b2, int c) {}
            @Override public void afterTextChanged(Editable e) { busca = e.toString().trim(); mostrar(); }
        });
        topo.addView(campoBusca, new LinearLayout.LayoutParams(0, -2, 1));
        TextView aj = texto("Ajustes", 15, Color.WHITE);
        aj.setBackgroundResource(R.drawable.botao);
        aj.setPadding(dp(14), dp(10), dp(14), dp(10));
        aj.setFocusable(true);
        aj.setOnClickListener(v -> menuAjustes());
        LinearLayout.LayoutParams lpa = new LinearLayout.LayoutParams(-2, -2);
        lpa.leftMargin = dp(10);
        topo.addView(aj, lpa);
        r.addView(topo);

        HorizontalScrollView hs = new HorizontalScrollView(this);
        hs.setHorizontalScrollBarEnabled(false);
        chips = new LinearLayout(this);
        chips.setPadding(0, dp(10), 0, dp(10));
        hs.addView(chips);
        r.addView(hs);

        FrameLayout corpo = new FrameLayout(this);
        lista = new RecyclerView(this);
        grade = new GridLayoutManager(this, colunas());
        lista.setLayoutManager(grade);
        adaptador = new Adaptador();
        lista.setAdapter(adaptador);
        lista.setClipToPadding(false);
        lista.setPadding(0, 0, 0, dp(16));
        corpo.addView(lista, new FrameLayout.LayoutParams(-1, -1));
        vazio = texto("", 16, 0xff94a3b8);
        vazio.setGravity(Gravity.CENTER);
        vazio.setPadding(dp(24), dp(24), dp(24), dp(24));
        corpo.addView(vazio, new FrameLayout.LayoutParams(-1, -1));
        r.addView(corpo, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(r);
        vazio.setText("Carregando…");
        carregar();
    }

    private int colunas() {
        float larguraDp = getResources().getDisplayMetrics().widthPixels / getResources().getDisplayMetrics().density;
        return Math.max(2, (int) (larguraDp / 230));
    }

    @Override
    public void onConfigurationChanged(@NonNull Configuration c) {
        super.onConfigurationChanged(c);
        if (grade != null) grade.setSpanCount(colunas());
    }

    private void carregar() {
        Api.pedir(this, "GET", "/api/catalogo", null, j -> {
            cat = Api.lerCatalogo(j);
            if (aba.isEmpty()) aba = temContinuar() ? CONTINUAR : TODOS;
            mostrar();
            Atualizador.conferir(this);
        }, (m, st) -> {
            if (st == 401) { Ajustes.sair(this); telaEntrar("Entre de novo com a senha."); return; }
            if (cat == null) {
                vazio.setText(m + "\n\nTentando de novo sozinho. Se não voltar, confira se o Tailscale está ligado (ou se o aparelho está na rede de casa).");
                if (st == 0 && lista != null) { lista.removeCallbacks(tentarDeNovo); lista.postDelayed(tentarDeNovo, 4000); }
            }
        });
    }

    private boolean temContinuar() {
        for (java.util.Map.Entry<String, Api.Progresso> e : cat.progresso.entrySet())
            if (!e.getValue().concluido && cat.porId.containsKey(e.getKey())) return true;
        return false;
    }

    private void chip(String id, String nome) {
        TextView c = texto(nome, 15, 0xffe2e8f0);
        c.setBackgroundResource(R.drawable.chip);
        c.setPadding(dp(16), dp(8), dp(16), dp(8));
        c.setFocusable(true);
        boolean sel = id.equals(aba);
        c.setSelected(sel);
        if (sel) c.setTextColor(0xff1a1205);
        c.setOnClickListener(v -> {
            // Ao vivo abre a tela das placas de captura (não é uma lista de vídeos)
            if (AO_VIVO.equals(id)) { startActivity(new Intent(this, CentralAoVivo.class)); return; }
            if (PASTAS.equals(id) && PASTAS.equals(aba)) { pastaBib = null; pastaCaminho = ""; }
            aba = id; Ajustes.aba(this, id);
            if (!busca.isEmpty()) campoBusca.setText("");
            mostrar();
            lista.scrollToPosition(0);
        });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(8);
        chips.addView(c, lp);
    }

    private void mostrar() {
        if (cat == null || chips == null) return;
        chips.removeAllViews();
        if (temContinuar()) chip(CONTINUAR, "Continuar");
        chip(TODOS, "Todos");
        chip(PASTAS, "Pastas");
        for (Api.Categoria c : cat.categorias) chip(c.id, c.nome);
        chip(AO_VIVO, "Ao vivo"); // Na Mão (placa nesta box) e No Ar (placas do Umbrel)

        List<Item> itens = new ArrayList<>();
        if (!busca.isEmpty()) {
            String b = semAcento(busca);
            for (Api.Video v : cat.videos) if (semAcento(v.titulo).contains(b)) itens.add(Item.video(v));
            ordenarTitulo(itens);
        } else if (CONTINUAR.equals(aba)) {
            List<Api.Video> vs = new ArrayList<>();
            for (Api.Video v : cat.videos) { Api.Progresso p = cat.progresso.get(v.id); if (p != null && !p.concluido) vs.add(v); }
            vs.sort((a, b2) -> cat.progresso.get(b2.id).em.compareTo(cat.progresso.get(a.id).em));
            for (Api.Video v : vs) itens.add(Item.video(v));
        } else if (PASTAS.equals(aba)) {
            itensDePastas(itens);
        } else if (TODOS.equals(aba)) {
            for (Api.Video v : cat.videos) itens.add(Item.video(v));
            ordenarTitulo(itens);
        } else {
            for (Api.Video v : cat.videos) if (v.categorias.contains(aba)) itens.add(Item.video(v));
            ordenarTitulo(itens);
        }
        adaptador.itens = itens;
        adaptador.notifyDataSetChanged();
        if (!itens.isEmpty()) vazio.setText("");
        else if (cat.bibliotecas.isEmpty()) vazio.setText("Nenhuma pasta de vídeos ainda.\n\nAbra a página do Calivix no Umbrel e escolha, em Pastas, onde ficam os seus vídeos.");
        else if (!busca.isEmpty()) vazio.setText("Nada encontrado para \"" + busca + "\".");
        else if (TODOS.equals(aba) || PASTAS.equals(aba)) vazio.setText("Nenhum vídeo nas pastas escolhidas.");
        else vazio.setText("Nenhum vídeo nesta categoria ainda.\nSegure um vídeo para marcar as categorias dele.");
        vazio.setVisibility(itens.isEmpty() ? View.VISIBLE : View.GONE);
    }

    /** Pastas: as bibliotecas e, dentro delas, as subpastas e os vídeos de cada nível. */
    private void itensDePastas(List<Item> itens) {
        if (pastaBib == null && cat.bibliotecas.size() == 1) pastaBib = cat.bibliotecas.get(0).id;
        if (pastaBib == null) {
            for (Api.Biblioteca b : cat.bibliotecas) {
                int n = 0; for (Api.Video v : cat.videos) if (v.bib.equals(b.id)) n++;
                itens.add(Item.pasta(b.id, "", b.nome + (b.disponivel ? "" : " (indisponível)"), n));
            }
            return;
        }
        if (cat.bibliotecas.size() > 1 || !pastaCaminho.isEmpty()) {
            String acima = pastaCaminho.contains("/") ? pastaCaminho.substring(0, pastaCaminho.lastIndexOf('/')) : "";
            itens.add(Item.pasta(pastaCaminho.isEmpty() ? null : pastaBib, acima, "↩  Voltar", -1));
        }
        TreeMap<String, Integer> sub = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        List<Item> vids = new ArrayList<>();
        String pre = pastaCaminho.isEmpty() ? "" : pastaCaminho + "/";
        for (Api.Video v : cat.videos) {
            if (!v.bib.equals(pastaBib)) continue;
            if (v.pasta.equals(pastaCaminho)) { vids.add(Item.video(v)); continue; }
            if (!v.pasta.startsWith(pre) || v.pasta.length() <= pre.length()) continue;
            String resto = v.pasta.substring(pre.length());
            String filho = resto.contains("/") ? resto.substring(0, resto.indexOf('/')) : resto;
            Integer n = sub.get(filho);
            sub.put(filho, n == null ? 1 : n + 1);
        }
        for (java.util.Map.Entry<String, Integer> e : sub.entrySet()) itens.add(Item.pasta(pastaBib, pre + e.getKey(), e.getKey(), e.getValue()));
        ordenarTitulo(vids);
        itens.addAll(vids);
    }

    private static void ordenarTitulo(List<Item> l) {
        java.text.Collator col = java.text.Collator.getInstance(new Locale("pt", "BR"));
        l.sort((a, b) -> a.v == null || b.v == null ? 0 : col.compare(a.v.titulo, b.v.titulo));
    }

    private static String semAcento(String s) {
        return java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD).replaceAll("\\p{M}", "").toLowerCase(Locale.ROOT);
    }

    // ---------- ações ----------

    private void abrir(Api.Video v) {
        startActivity(new Intent(this, Player.class).putExtra(Player.VIDEO, v.id).putExtra(Player.TITULO, v.titulo));
    }

    private void menuVideo(Api.Video v) {
        Api.Progresso p = cat.progresso.get(v.id);
        boolean visto = p != null && p.concluido;
        String[] op = {"Categorias…", "Renomear", visto || p != null ? "Marcar como não assistido" : "Marcar como assistido", "Assistir do começo"};
        new AlertDialog.Builder(this).setTitle(v.titulo).setItems(op, (d, w) -> {
            if (w == 0) categoriasDo(v);
            else if (w == 1) renomear(v);
            else if (w == 2) {
                if (p != null) Api.pedir(this, "DELETE", "/api/progresso/" + v.id, null, r -> carregar(), this::falhou);
                else try { Api.pedir(this, "PUT", "/api/progresso/" + v.id, new JSONObject().put("posicao", v.duracao).put("duracao", v.duracao), r -> carregar(), this::falhou); } catch (Exception ignored) {}
            } else Api.pedir(this, "DELETE", "/api/progresso/" + v.id, null, r -> abrir(v), this::falhou);
        }).show();
    }

    private void falhou(String m, int st) { Toast.makeText(this, m, Toast.LENGTH_LONG).show(); }

    private void categoriasDo(Api.Video v) {
        String[] nomes = new String[cat.categorias.size()];
        boolean[] marc = new boolean[nomes.length];
        for (int i = 0; i < nomes.length; i++) { nomes[i] = cat.categorias.get(i).nome; marc[i] = v.categorias.contains(cat.categorias.get(i).id); }
        AlertDialog.Builder b = new AlertDialog.Builder(this).setTitle("Categorias de \"" + v.titulo + "\"")
                .setNeutralButton("Nova categoria", (d, w) -> novaCategoria(v))
                .setNegativeButton("Cancelar", null)
                .setPositiveButton("Salvar", (d, w) -> {
                    JSONArray a = new JSONArray();
                    for (int i = 0; i < nomes.length; i++) if (marc[i]) a.put(cat.categorias.get(i).id);
                    try { Api.pedir(this, "PATCH", "/api/videos/" + v.id, new JSONObject().put("categorias", a), r -> carregar(), this::falhou); } catch (Exception ignored) {}
                });
        if (nomes.length > 0) b.setMultiChoiceItems(nomes, marc, (d, i, sim) -> marc[i] = sim);
        else b.setMessage("Ainda não há categorias. Crie a primeira.");
        b.show();
    }

    private void novaCategoria(Api.Video v) {
        EditText e = campo("Nome (ex.: Viagens)");
        new AlertDialog.Builder(this).setTitle("Nova categoria").setView(e).setNegativeButton("Cancelar", null)
                .setPositiveButton("Criar", (d, w) -> {
                    String n = e.getText().toString().trim();
                    if (n.isEmpty()) return;
                    try {
                        Api.pedir(this, "POST", "/api/categorias", new JSONObject().put("nome", n), c -> {
                            JSONArray a = new JSONArray(v.categorias); a.put(c.optString("id"));
                            try { Api.pedir(this, "PATCH", "/api/videos/" + v.id, new JSONObject().put("categorias", a), r -> carregar(), this::falhou); } catch (Exception ignored) {}
                        }, this::falhou);
                    } catch (Exception ignored) {}
                }).show();
    }

    private void renomear(Api.Video v) {
        EditText e = campo("Título");
        e.setText(v.titulo);
        new AlertDialog.Builder(this).setTitle("Renomear").setView(e).setNegativeButton("Cancelar", null)
                .setPositiveButton("Salvar", (d, w) -> {
                    try { Api.pedir(this, "PATCH", "/api/videos/" + v.id, new JSONObject().put("titulo", e.getText().toString()), r -> carregar(), this::falhou); } catch (Exception ignored) {}
                }).show();
    }

    private void menuAjustes() {
        String[] op = {
                "Qualidade: " + Ajustes.nomeQualidade(Ajustes.qualidade(this)),
                "Moldura nos monitores: " + (Ajustes.moldura(this) ? "ligada" : "desligada"),
                "Legendas: " + (Ajustes.legendas(this) ? "ligadas quando houver" : "desligadas"),
                "Atualizar o catálogo",
                "Sair do servidor (" + Ajustes.servidor(this) + ")"};
        new AlertDialog.Builder(this).setTitle("Ajustes").setItems(op, (d, w) -> {
            if (w == 0) new AlertDialog.Builder(this).setTitle("Qualidade").setItems(Ajustes.NOMES_QUALIDADE, (d2, q) -> Ajustes.qualidade(this, Ajustes.QUALIDADES[q])).show();
            else if (w == 1) { Ajustes.moldura(this, !Ajustes.moldura(this)); menuAjustes(); }
            else if (w == 2) { Ajustes.legendas(this, !Ajustes.legendas(this)); menuAjustes(); }
            else if (w == 3) {
                for (Api.Biblioteca b : cat.bibliotecas) Api.pedir(this, "POST", "/api/bibliotecas/" + b.id + "/atualizar", null, null, null);
                Toast.makeText(this, "Procurando vídeos novos nas pastas…", Toast.LENGTH_SHORT).show();
                lista.postDelayed(this::carregar, 5000);
            } else {
                Api.pedir(this, "POST", "/api/sair", null, null, null);
                Ajustes.sair(this);
                telaEntrar(null);
            }
        }).show();
    }

    // ---------- lista ----------

    private static final class Item {
        Api.Video v; String bib, caminho, nome; int n;
        static Item video(Api.Video v) { Item i = new Item(); i.v = v; return i; }
        static Item pasta(String bib, String caminho, String nome, int n) { Item i = new Item(); i.bib = bib; i.caminho = caminho; i.nome = nome; i.n = n; return i; }
    }

    /** Imagem sempre em 16:9, da largura da coluna. */
    private static final class Miniatura extends ImageView {
        Miniatura(Context c) { super(c); setScaleType(ScaleType.CENTER_CROP); setBackgroundColor(0xff05081a); }
        @Override protected void onMeasure(int w, int h) {
            int l = MeasureSpec.getSize(w);
            super.onMeasure(MeasureSpec.makeMeasureSpec(l, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(l * 9 / 16, MeasureSpec.EXACTLY));
        }
    }

    private final class Celula extends RecyclerView.ViewHolder {
        final Miniatura img; final TextView titulo, info, icone; final View barra, barraFundo; final FrameLayout quadro;
        Celula(LinearLayout c, Miniatura img, TextView titulo, TextView info, TextView icone, View barra, View barraFundo, FrameLayout quadro) {
            super(c);
            this.img = img; this.titulo = titulo; this.info = info; this.icone = icone; this.barra = barra; this.barraFundo = barraFundo; this.quadro = quadro;
        }
    }

    private final class Adaptador extends RecyclerView.Adapter<Celula> {
        List<Item> itens = new ArrayList<>();

        @Override public int getItemCount() { return itens.size(); }

        @NonNull @Override
        public Celula onCreateViewHolder(@NonNull ViewGroup pai, int t) {
            LinearLayout c = new LinearLayout(Inicio.this);
            c.setOrientation(LinearLayout.VERTICAL);
            c.setBackgroundResource(R.drawable.cartao);
            c.setFocusable(true);
            c.setClipToOutline(true);
            RecyclerView.LayoutParams lp = new RecyclerView.LayoutParams(-1, -2);
            lp.setMargins(dp(5), dp(5), dp(5), dp(5));
            c.setLayoutParams(lp);
            FrameLayout q = new FrameLayout(Inicio.this);
            Miniatura img = new Miniatura(Inicio.this);
            q.addView(img, new FrameLayout.LayoutParams(-1, -2));
            TextView icone = texto("📁", 42, Color.WHITE);
            icone.setGravity(Gravity.CENTER);
            q.addView(icone, new FrameLayout.LayoutParams(-1, -1));
            View fundo = new View(Inicio.this);
            fundo.setBackgroundColor(0x99000000);
            q.addView(fundo, new FrameLayout.LayoutParams(-1, dp(4), Gravity.BOTTOM));
            View barra = new View(Inicio.this);
            barra.setBackgroundColor(0xfff59e0b);
            q.addView(barra, new FrameLayout.LayoutParams(0, dp(4), Gravity.BOTTOM));
            c.addView(q);
            TextView titulo = texto("", 15, Color.WHITE);
            titulo.setTypeface(Typeface.DEFAULT_BOLD);
            titulo.setMaxLines(2); titulo.setEllipsize(TextUtils.TruncateAt.END);
            titulo.setPadding(dp(10), dp(8), dp(10), 0);
            c.addView(titulo);
            TextView info = texto("", 13, 0xff94a3b8);
            info.setSingleLine(true); info.setEllipsize(TextUtils.TruncateAt.END);
            info.setPadding(dp(10), dp(2), dp(10), dp(10));
            c.addView(info);
            return new Celula(c, img, titulo, info, icone, barra, fundo, q);
        }

        @Override
        public void onBindViewHolder(@NonNull Celula h, int pos) {
            Item it = itens.get(pos);
            if (it.v != null) {
                Api.Video v = it.v;
                h.icone.setVisibility(View.GONE);
                Imagens.carregar(h.img, Api.url(Inicio.this, "/api/videos/" + v.id + "/miniatura"));
                h.titulo.setText(v.titulo);
                Api.Progresso p = cat.progresso.get(v.id);
                String extra = "";
                if (p != null && !p.concluido && p.posicao > 0) extra = " · parou em " + Api.tempo(p.posicao) + (p.aparelho.isEmpty() ? "" : " (" + p.aparelho + ")");
                else if (p != null && p.concluido) extra = " · assistido";
                h.info.setText(Api.duracaoCurta(v.duracao) + (v.altura > 0 ? " · " + rotuloAltura(v.altura) : "") + (v.legendas.isEmpty() ? "" : " · CC") + extra);
                boolean mostra = p != null && !p.concluido && v.duracao > 0;
                h.barra.setVisibility(mostra ? View.VISIBLE : View.GONE);
                h.barraFundo.setVisibility(mostra ? View.VISIBLE : View.GONE);
                if (mostra) {
                    final double frac = Math.min(1, p.posicao / v.duracao);
                    h.quadro.post(() -> { ViewGroup.LayoutParams lp = h.barra.getLayoutParams(); lp.width = (int) (h.quadro.getWidth() * frac); h.barra.setLayoutParams(lp); });
                }
                h.itemView.setOnClickListener(x -> abrir(v));
                h.itemView.setOnLongClickListener(x -> { menuVideo(v); return true; });
            } else {
                h.img.setTag(null);
                h.img.setImageDrawable(null);
                h.icone.setVisibility(View.VISIBLE);
                h.icone.setText(it.n < 0 ? "↩" : "📁");
                h.barra.setVisibility(View.GONE); h.barraFundo.setVisibility(View.GONE);
                h.titulo.setText(it.nome);
                h.info.setText(it.n < 0 ? "" : it.n + (it.n == 1 ? " vídeo" : " vídeos"));
                h.itemView.setOnClickListener(x -> { pastaBib = it.bib; pastaCaminho = it.bib == null ? "" : it.caminho; mostrar(); lista.scrollToPosition(0); });
                h.itemView.setOnLongClickListener(null);
            }
        }
    }

    private static String rotuloAltura(int a) {
        if (a >= 2000) return "4K";
        if (a >= 1400) return "1440p";
        if (a >= 1000) return "1080p";
        if (a >= 700) return "720p";
        return a + "p";
    }

    @Override
    public void onBackPressed() {
        if (PASTAS.equals(aba) && (pastaBib != null && (!pastaCaminho.isEmpty() || cat.bibliotecas.size() > 1))) {
            if (pastaCaminho.isEmpty()) pastaBib = null;
            else pastaCaminho = pastaCaminho.contains("/") ? pastaCaminho.substring(0, pastaCaminho.lastIndexOf('/')) : "";
            mostrar();
            return;
        }
        super.onBackPressed();
    }
}
