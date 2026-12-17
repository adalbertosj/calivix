package com.calivix.play;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Conversa com o servidor do Calivix (JSON por HTTP, numa linha de execução à parte). */
final class Api {
    interface Resposta<T> { void ok(T r); }
    interface Falha { void erro(String msg, int status); }

    static final ExecutorService FILA = Executors.newFixedThreadPool(3);
    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private Api() {}

    static String base(Context c) { return Ajustes.servidor(c); }

    static String url(Context c, String caminho) {
        String t = Ajustes.token(c);
        return base(c) + caminho + (caminho.contains("?") ? "&" : "?") + "t=" + t;
    }

    static JSONObject chamar(String base, String token, String metodo, String caminho, JSONObject corpo) throws Exception {
        HttpURLConnection h = (HttpURLConnection) new URL(base + caminho).openConnection();
        h.setConnectTimeout(8000);
        h.setReadTimeout(30000);
        h.setRequestMethod(metodo);
        if (token != null && !token.isEmpty()) h.setRequestProperty("Authorization", "Bearer " + token);
        if (corpo != null) {
            h.setDoOutput(true);
            h.setRequestProperty("Content-Type", "application/json");
            try (OutputStream o = h.getOutputStream()) { o.write(corpo.toString().getBytes(StandardCharsets.UTF_8)); }
        }
        int st = h.getResponseCode();
        InputStream in = st >= 400 ? h.getErrorStream() : h.getInputStream();
        String txt = "";
        if (in != null) {
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[16384]; int n;
            while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
            in.close();
            txt = b.toString("UTF-8");
        }
        JSONObject j = txt.startsWith("{") ? new JSONObject(txt) : new JSONObject();
        if (st >= 400) throw new ErroApi(j.optString("erro", "O servidor respondeu " + st), st);
        return j;
    }

    static final class ErroApi extends Exception {
        final int status;
        ErroApi(String m, int s) { super(m); status = s; }
    }

    static void pedir(Context c, String metodo, String caminho, JSONObject corpo, Resposta<JSONObject> ok, Falha falha) {
        final String base = base(c), tok = Ajustes.token(c);
        final Context app = c.getApplicationContext();
        FILA.execute(() -> {
            try {
                JSONObject r = chamar(base, tok, metodo, caminho, corpo);
                if (ok != null) MAIN.post(() -> ok.ok(r));
            } catch (Exception e) {
                int st = e instanceof ErroApi ? ((ErroApi) e).status : 0;
                String msg = e instanceof ErroApi ? e.getMessage()
                        : Tailscale.religar(app) ? "O Tailscale estava desligado. Ligando e tentando de novo…"
                        : "Sem conexão com o servidor do Calivix";
                if (falha != null) MAIN.post(() -> falha.erro(msg, st));
            }
        });
    }

    // ---------- catálogo ----------

    static final class Video {
        String id, bib, titulo, pasta, vcodec, acodec, adicionado;
        double duracao; int largura, altura; long tamanho;
        List<String> categorias = new ArrayList<>();
        List<Legenda> legendas = new ArrayList<>();
    }

    static final class Legenda { int i; String idioma, nome, tipo; }
    static final class Categoria { String id, nome; }
    static final class Biblioteca { String id, nome; boolean disponivel; }
    static final class Progresso { double posicao, duracao; String aparelho, em; boolean concluido; }

    static final class Catalogo {
        final List<Video> videos = new ArrayList<>();
        final List<Categoria> categorias = new ArrayList<>();
        final List<Biblioteca> bibliotecas = new ArrayList<>();
        final Map<String, Progresso> progresso = new HashMap<>();
        final Map<String, Video> porId = new HashMap<>();
    }

    static Catalogo lerCatalogo(JSONObject j) {
        Catalogo c = new Catalogo();
        JSONArray a = j.optJSONArray("videos");
        for (int i = 0; a != null && i < a.length(); i++) c.videos.add(lerVideo(a.optJSONObject(i)));
        for (Video v : c.videos) c.porId.put(v.id, v);
        a = j.optJSONArray("categorias");
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i); Categoria k = new Categoria();
            k.id = o.optString("id"); k.nome = o.optString("nome"); c.categorias.add(k);
        }
        a = j.optJSONArray("bibliotecas");
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i); Biblioteca b = new Biblioteca();
            b.id = o.optString("id"); b.nome = o.optString("nome"); b.disponivel = o.optBoolean("disponivel", true); c.bibliotecas.add(b);
        }
        JSONObject p = j.optJSONObject("progresso");
        if (p != null) {
            for (java.util.Iterator<String> it = p.keys(); it.hasNext(); ) {
                String k = it.next(); Progresso g = lerProgresso(p.optJSONObject(k));
                if (g != null) c.progresso.put(k, g);
            }
        }
        return c;
    }

    static Progresso lerProgresso(JSONObject o) {
        if (o == null) return null;
        Progresso g = new Progresso();
        g.posicao = o.optDouble("posicao", 0); g.duracao = o.optDouble("duracao", 0);
        g.aparelho = o.optString("aparelho", ""); g.em = o.optString("em", ""); g.concluido = o.optBoolean("concluido");
        return g;
    }

    static Video lerVideo(JSONObject o) {
        Video v = new Video();
        v.id = o.optString("id"); v.bib = o.optString("bib"); v.titulo = o.optString("titulo"); v.pasta = o.optString("pasta", "");
        v.duracao = o.optDouble("duracao", 0); v.largura = o.optInt("largura"); v.altura = o.optInt("altura");
        v.vcodec = o.optString("vcodec", ""); v.acodec = o.optString("acodec", ""); v.tamanho = o.optLong("tamanho");
        v.adicionado = o.optString("adicionado", "");
        JSONArray a = o.optJSONArray("categorias");
        for (int i = 0; a != null && i < a.length(); i++) v.categorias.add(a.optString(i));
        a = o.optJSONArray("legendas");
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject l = a.optJSONObject(i); Legenda g = new Legenda();
            g.i = l.optInt("i"); g.idioma = l.optString("idioma", ""); g.nome = l.optString("nome", ""); g.tipo = l.optString("tipo", "");
            v.legendas.add(g);
        }
        return v;
    }

    static String tempo(double s) {
        long t = Math.round(s), h = t / 3600, m = (t % 3600) / 60, ss = t % 60;
        return h > 0 ? String.format(java.util.Locale.ROOT, "%d:%02d:%02d", h, m, ss) : String.format(java.util.Locale.ROOT, "%d:%02d", m, ss);
    }

    static String duracaoCurta(double s) {
        long t = Math.round(s), h = t / 3600, m = (t % 3600) / 60;
        return h > 0 ? h + "h" + String.format(java.util.Locale.ROOT, "%02d", m) : Math.max(1, m) + " min";
    }
}
