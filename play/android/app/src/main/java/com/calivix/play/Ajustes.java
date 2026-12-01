package com.calivix.play;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;

/** Preferências do aparelho: servidor, sessão, qualidade, Moldura e legendas. */
final class Ajustes {
    static final String AUTO = "auto", ORIGINAL = "original";
    static final String[] QUALIDADES = {AUTO, ORIGINAL, "1080", "720", "480", "360"};
    static final String[] NOMES_QUALIDADE = {"Automática", "Original", "1080p", "720p", "480p", "360p"};
    static final String SERVIDOR_PADRAO = "http://100.67.135.90:8798";

    private Ajustes() {}

    private static SharedPreferences p(Context c) { return c.getSharedPreferences("play", Context.MODE_PRIVATE); }

    static String servidor(Context c) { return p(c).getString("servidor", ""); }
    static String token(Context c) { return p(c).getString("token", ""); }
    static void sessao(Context c, String servidor, String token) { p(c).edit().putString("servidor", servidor).putString("token", token).apply(); }
    static void sair(Context c) { p(c).edit().remove("token").apply(); }

    static String qualidade(Context c) { return p(c).getString("qualidade", AUTO); }
    static void qualidade(Context c, String q) { p(c).edit().putString("qualidade", q).apply(); }
    static String nomeQualidade(String q) {
        for (int i = 0; i < QUALIDADES.length; i++) if (QUALIDADES[i].equals(q)) return NOMES_QUALIDADE[i];
        return q;
    }

    /** Modo Moldura: com monitores ligados (saída HDMI), o vídeo vai para eles ocupando o máximo da tela. */
    static boolean moldura(Context c) { return p(c).getBoolean("moldura", true); }
    static void moldura(Context c, boolean v) { p(c).edit().putBoolean("moldura", v).apply(); }

    static boolean legendas(Context c) { return p(c).getBoolean("legendas", true); }
    static void legendas(Context c, boolean v) { p(c).edit().putBoolean("legendas", v).apply(); }
    /** Tamanho da legenda em relação à altura da tela (0,045 = 4,5%). */
    static float tamanhoLegenda(Context c) { return p(c).getFloat("tamLegenda", 0.055f); }
    static void tamanhoLegenda(Context c, float v) { p(c).edit().putFloat("tamLegenda", v).apply(); }

    static String aba(Context c) { return p(c).getString("aba", ""); }
    static void aba(Context c, String v) { p(c).edit().putString("aba", v).apply(); }

    static String nomeAparelho(Context c) {
        String n = null;
        try { n = Settings.Global.getString(c.getContentResolver(), "device_name"); } catch (Exception ignored) {}
        if (n == null || n.isEmpty()) n = Build.MODEL;
        if (Build.MODEL != null && Build.MODEL.toLowerCase().contains("sdm660")) n = "Box do carro";
        return n;
    }
}
