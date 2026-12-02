package com.calivix.play;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.widget.Toast;

import org.json.JSONObject;

import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;

/**
 * Atualização automática (como no OmniView e no Benilab): ao abrir, o app pergunta ao servidor se há um
 * Calivix Play mais novo; se houver, baixa, confere (SHA-256) e pede ao Android para instalar. Apps fora
 * da loja precisam de uma licença do Android uma única vez ("Permitir desta fonte"), e o sistema mostra a
 * tela "Atualizar" para um toque.
 */
final class Atualizador {
    private static boolean conferido;
    private Atualizador() {}

    static void conferir(Activity a) {
        if (conferido) return;
        conferido = true;
        Api.pedir(a, "GET", "/api/apps/atualizacao?plataforma=android", null, j -> {
            String nova = j.optString("versao", "");
            if (nova.isEmpty() || !maisNova(nova, versaoAtual(a))) return;
            if (Build.VERSION.SDK_INT >= 26 && !a.getPackageManager().canRequestPackageInstalls()) {
                new AlertDialog.Builder(a)
                        .setTitle("Atualização disponível")
                        .setMessage("A versão " + nova + " do Calivix Play está pronta. Para o app se atualizar sozinho, o Android pede uma licença uma única vez: na tela que vai abrir, ligue \"Permitir desta fonte\" e volte para o app.")
                        .setPositiveButton("Abrir licença", (d, w) -> {
                            conferido = false; // ao voltar, confere de novo e segue
                            try { a.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + a.getPackageName()))); }
                            catch (Exception e) { Toast.makeText(a, "Não deu para abrir a licença: " + e.getMessage(), Toast.LENGTH_LONG).show(); }
                        })
                        .setNegativeButton("Agora não", null)
                        .show();
                return;
            }
            Toast.makeText(a, "Baixando a versão " + nova + " do Calivix Play…", Toast.LENGTH_LONG).show();
            baixarEInstalar(a.getApplicationContext(), j);
        }, null);
    }

    private static void baixarEInstalar(Context c, JSONObject info) {
        final String base = Ajustes.servidor(c), token = Ajustes.token(c);
        Api.FILA.execute(() -> {
            try {
                String arquivo = info.getString("arquivo");
                HttpURLConnection h = (HttpURLConnection) new URL(base + "/api/apps/baixar/" + Uri.encode(arquivo)).openConnection();
                h.setConnectTimeout(10000);
                h.setReadTimeout(60000);
                h.setRequestProperty("Authorization", "Bearer " + token);
                if (h.getResponseCode() != 200) throw new Exception("o servidor respondeu " + h.getResponseCode());
                PackageInstaller pi = c.getPackageManager().getPackageInstaller();
                PackageInstaller.SessionParams p = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                p.setAppPackageName(c.getPackageName());
                int id = pi.createSession(p);
                MessageDigest sha = MessageDigest.getInstance("SHA-256");
                try (PackageInstaller.Session s = pi.openSession(id)) {
                    try (InputStream in = h.getInputStream(); OutputStream out = s.openWrite("calivix-play.apk", 0, info.optLong("tamanho", -1))) {
                        byte[] buf = new byte[1 << 16]; int n;
                        while ((n = in.read(buf)) > 0) { out.write(buf, 0, n); sha.update(buf, 0, n); }
                        s.fsync(out);
                    }
                    StringBuilder hex = new StringBuilder();
                    for (byte b : sha.digest()) hex.append(String.format("%02x", b));
                    if (!hex.toString().equals(info.optString("sha256"))) { s.abandon(); throw new Exception("o arquivo baixado veio diferente do esperado"); }
                    Intent i = new Intent(c, Resultado.class);
                    int fl = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
                    s.commit(PendingIntent.getBroadcast(c, id, i, fl).getIntentSender());
                }
            } catch (Exception e) {
                String m = e.getMessage();
                new android.os.Handler(android.os.Looper.getMainLooper()).post(() ->
                        Toast.makeText(c, "Não deu para atualizar o app agora (" + m + "). Tentaremos de novo na próxima abertura.", Toast.LENGTH_LONG).show());
            }
        });
    }

    /** Resposta do instalador do Android: quando ele pede a confirmação, abre a tela "Atualizar". */
    public static final class Resultado extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent i) {
            int st = i.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
            if (st == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                Intent confirmar = i.getParcelableExtra(Intent.EXTRA_INTENT);
                if (confirmar != null) { confirmar.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); c.startActivity(confirmar); }
            } else if (st != PackageInstaller.STATUS_SUCCESS) {
                Toast.makeText(c, "A atualização não foi instalada: " + i.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE), Toast.LENGTH_LONG).show();
            }
        }
    }

    static String versaoAtual(Context c) {
        try { return c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName; } catch (Exception e) { return "0"; }
    }

    static boolean maisNova(String a, String b) {
        String[] x = a.split("\\."), y = b.split("\\.");
        for (int i = 0; i < 3; i++) {
            int p = i < x.length ? num(x[i]) : 0, q = i < y.length ? num(y[i]) : 0;
            if (p != q) return p > q;
        }
        return false;
    }
    private static int num(String s) { try { return Integer.parseInt(s.replaceAll("\\D", "")); } catch (Exception e) { return 0; } }
}
