package com.calivix.carro;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.provider.Settings;
import android.util.Log;

/**
 * Mantém a "Depuração por Wi-Fi" ligada: o Android a desliga a cada vez que a box reinicia (o carro desliga),
 * e o Calivix precisa dela. Liga de novo na partida, quando a rede volta e sempre que a tela inicial aparece.
 * Precisa de WRITE_SECURE_SETTINGS, que o Calivix concede pelo ADB (pm grant); sem ela, não faz nada.
 * O Android só aceita se a rede Wi-Fi atual já foi permitida para a depuração (a do carro foi, no pareamento).
 */
public class Depuracao extends BroadcastReceiver {
    private static final String TAG = "CarroDepuracao";
    private static final int JOB = 41;

    @Override
    public void onReceive(Context c, Intent i) {
        ligar(c);
        agendar(c);
        Tela169.conferir(c);
        // 1.9.3: a partida não depende mais de a tela inicial ser o Calivix Carro. Se o Android voltou para a de
        // fábrica, o Calivix Carro abre por cima uma vez (a janela flutuante permite abrir telas a partir daqui) e o
        // espelho dos monitores liga do mesmo jeito; antes, sem a tela inicial, o YouTube ficava sem o ajuste.
        final Context app = c.getApplicationContext();
        final boolean partida = !Intent.ACTION_MY_PACKAGE_REPLACED.equals(i.getAction());
        new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> {
            if (partida) anotar(app, "partida (" + i.getAction() + "): tela inicial " + telaInicial(app));
            if (partida && !ehTelaInicial(app)) {
                Log.w(TAG, "a tela inicial não é o Calivix Carro: abrindo por cima");
                try { app.startActivity(new Intent(app, Inicio.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
                catch (Exception e) { Log.w(TAG, "não abri o Calivix Carro", e); }
            }
            Inicio.ligarEspelho(app);
            if (partida) abrirDepois(app);
        }, partida ? 3000 : 500);
    }

    /**
     * 1.9.6: o app que abre a cada partida. A box tem o ajuste de fábrica "app ao ligar" (setting_key_bootup_app),
     * que abria o YouTube por cima e o Calivix Carro não aparecia. Agora esse ajuste aponta para o Calivix Carro, e o
     * app que estava lá fica guardado em calivix_app_ao_ligar (o servidor grava os dois). O Calivix Carro abre
     * primeiro (espelho e ajustes da tela ligados) e, 4 s depois, abre esse app. Uma vez a cada 3 minutos, porque a
     * box avisa o acordar e a partida separados.
     */
    private static long ultimoDepois;
    static void abrirDepois(Context c) {
        final Context app = c.getApplicationContext();
        String pacote;
        try { pacote = android.provider.Settings.System.getString(app.getContentResolver(), "calivix_app_ao_ligar"); } catch (Exception e) { pacote = null; }
        if (pacote == null || pacote.trim().isEmpty() || pacote.equals(app.getPackageName())) return;
        if (System.currentTimeMillis() - ultimoDepois < 180_000) return;
        ultimoDepois = System.currentTimeMillis();
        final String p = pacote.trim();
        new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> {
            Intent i = app.getPackageManager().getLaunchIntentForPackage(p);
            if (i == null) { anotar(app, "app ao ligar não encontrado: " + p); return; }
            try { app.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); anotar(app, "app ao ligar aberto depois do Calivix Carro: " + p); }
            catch (Exception e) { Log.w(TAG, "não abri " + p, e); anotar(app, "não abri o app ao ligar " + p + ": " + e.getMessage()); }
        }, 4000);
    }

    /** O Calivix Carro é a tela inicial padrão? */
    static boolean ehTelaInicial(Context c) {
        try {
            android.content.pm.ResolveInfo r = c.getPackageManager().resolveActivity(
                    new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY);
            return r != null && r.activityInfo != null && c.getPackageName().equals(r.activityInfo.packageName);
        } catch (Exception e) { return true; }
    }

    /** Qual app o Android abre como tela inicial agora (pacote/atividade, ou "escolher" se não houver padrão). */
    static String telaInicial(Context c) {
        try {
            android.content.pm.ResolveInfo r = c.getPackageManager().resolveActivity(
                    new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY);
            return r == null || r.activityInfo == null ? "nenhuma" : r.activityInfo.packageName + "/" + r.activityInfo.name;
        } catch (Exception e) { return "?"; }
    }

    /** 1.9.4: registro curto das partidas em /sdcard/Calivix/partidas.log, para entender quando a de fábrica volta. */
    static synchronized void anotar(Context c, String linha) {
        Log.i(TAG, linha);
        try {
            java.io.File f = new java.io.File(android.os.Environment.getExternalStorageDirectory(), "Calivix/partidas.log");
            f.getParentFile().mkdirs();
            if (f.length() > 64 * 1024) { java.io.File v = new java.io.File(f.getPath() + ".1"); v.delete(); f.renameTo(v); }
            try (java.io.FileWriter w = new java.io.FileWriter(f, true)) {
                w.write(new java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss", java.util.Locale.ROOT).format(new java.util.Date())
                        + " " + linha + "\n");
            }
        } catch (Exception ignored) {}
    }

    static boolean podeLigar(Context c) {
        return c.checkSelfPermission("android.permission.WRITE_SECURE_SETTINGS") == PackageManager.PERMISSION_GRANTED;
    }

    static boolean wifiLigada(Context c) {
        return Settings.Global.getInt(c.getContentResolver(), "adb_wifi_enabled", 0) == 1;
    }

    static void ligar(Context c) {
        if (!podeLigar(c)) return;
        try {
            if (Settings.Global.getInt(c.getContentResolver(), "adb_enabled", 0) != 1)
                Settings.Global.putInt(c.getContentResolver(), "adb_enabled", 1);
            if (Settings.Global.getInt(c.getContentResolver(), "adb_wifi_enabled", 0) != 1)
                Settings.Global.putInt(c.getContentResolver(), "adb_wifi_enabled", 1);
        } catch (Exception e) {
            Log.w(TAG, "não liguei a depuração por Wi-Fi", e);
        }
        tailscale(c);
    }

    /**
     * 1.9.7: o Tailscale (o caminho até o servidor do Calivix fora de casa) desligava sozinho e não voltava. Ele passa
     * a ser a "VPN sempre ativa" da box (o Android o religa a cada partida; sem bloquear a internet quando ele cai,
     * só se nenhuma outra VPN já tiver esse lugar) e, se estiver desligado agora, recebe o pedido para conectar.
     */
    static final String TAILSCALE = "com.tailscale.ipn";
    static void tailscale(Context c) {
        try { c.getPackageManager().getPackageInfo(TAILSCALE, 0); } catch (Exception e) { return; }
        try {
            String atual = Settings.Secure.getString(c.getContentResolver(), "always_on_vpn_app");
            if (atual == null || atual.isEmpty()) {
                Settings.Secure.putString(c.getContentResolver(), "always_on_vpn_app", TAILSCALE);
                Settings.Secure.putInt(c.getContentResolver(), "always_on_vpn_lockdown", 0);
                anotar(c, "Tailscale virou a VPN sempre ativa da box");
            }
        } catch (Exception e) { Log.w(TAG, "não deixei o Tailscale como VPN sempre ativa", e); }
        try {
            android.net.ConnectivityManager cm = c.getSystemService(android.net.ConnectivityManager.class);
            for (android.net.Network n : cm.getAllNetworks()) {
                android.net.NetworkCapabilities nc = cm.getNetworkCapabilities(n);
                if (nc != null && nc.hasTransport(android.net.NetworkCapabilities.TRANSPORT_VPN)) return;
            }
            c.sendBroadcast(new Intent("com.tailscale.ipn.CONNECT_VPN").setClassName(TAILSCALE, TAILSCALE + ".IPNReceiver"));
            anotar(c, "Tailscale desligado: pedi para conectar");
        } catch (Exception e) { Log.w(TAG, "não pedi ao Tailscale para conectar", e); }
    }

    /** Roda de novo quando houver rede (o Wi-Fi do carro costuma conectar depois da partida). */
    static void agendar(Context c) {
        if (!podeLigar(c)) return;
        JobScheduler js = c.getSystemService(JobScheduler.class);
        js.schedule(new JobInfo.Builder(JOB, new ComponentName(c, Trabalho.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setMinimumLatency(20_000)
                .setOverrideDeadline(10 * 60_000)
                .build());
    }

    public static class Trabalho extends JobService {
        @Override
        public boolean onStartJob(JobParameters p) {
            ligar(this);
            return false;
        }
        @Override
        public boolean onStopJob(JobParameters p) { return false; }
    }
}
