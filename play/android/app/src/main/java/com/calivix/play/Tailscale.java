package com.calivix.play;

import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.util.Log;

/**
 * 2.0.40: o caminho até o servidor (fora de casa) é o Tailscale, e o Android da box o desliga sozinho (carro
 * desligado, troca de Wi-Fi para o chip, economia de bateria) e não o religa: o app só dizia "sem conexão".
 * Quando o Tailscale está instalado mas nenhuma VPN está ligada, pede para ele conectar (o mesmo pedido que
 * apps de automação usam: CONNECT_VPN para o IPNReceiver, que já tem a permissão de VPN dada no primeiro uso).
 */
final class Tailscale {
    static final String PACOTE = "com.tailscale.ipn";
    private static final String TAG = "CalivixTailscale";
    private static long ultimoPedido;

    private Tailscale() {}

    static boolean instalado(Context c) {
        try { c.getPackageManager().getPackageInfo(PACOTE, 0); return true; } catch (Exception e) { return false; }
    }

    /** Alguma VPN ligada agora (no caso da box, o Tailscale). */
    static boolean vpnLigada(Context c) {
        try {
            ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
            for (Network n : cm.getAllNetworks()) {
                NetworkCapabilities nc = cm.getNetworkCapabilities(n);
                if (nc != null && nc.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return true;
            }
        } catch (Exception ignored) {}
        return false;
    }

    /** Se o Tailscale estiver instalado e desligado, pede para ligar (no máximo a cada 15 s). Devolve true se pediu. */
    static synchronized boolean religar(Context c) {
        if (!instalado(c) || vpnLigada(c)) return false;
        long agora = System.currentTimeMillis();
        if (agora - ultimoPedido < 15_000) return true;
        ultimoPedido = agora;
        try {
            c.sendBroadcast(new Intent("com.tailscale.ipn.CONNECT_VPN").setClassName(PACOTE, PACOTE + ".IPNReceiver"));
            Log.i(TAG, "Tailscale desligado: pedi para conectar");
            return true;
        } catch (Exception e) {
            Log.w(TAG, "não consegui pedir ao Tailscale para conectar", e);
            return false;
        }
    }
}
