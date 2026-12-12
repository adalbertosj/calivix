package com.calivix.carro;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.os.Handler;
import android.os.Looper;
import android.service.notification.NotificationListenerService;
import android.util.Log;

/**
 * Existe para o Android deixar a tela inicial ler o que está tocando (YouTube, Spotify...). Não guarda nada.
 *
 * 1.9.4: o Android mantém este serviço ligado o tempo todo, então ele também vigia o "acordar" da box. A box do
 * carro quase nunca reinicia de verdade: com o carro desligado ela dorme, e ao acordar o aviso de partida
 * (BOOT_COMPLETED, que abre o Calivix Carro por cima da tela de fábrica) não chega. Agora, a cada vez que a tela
 * acende, se a tela inicial não for o Calivix Carro, ele abre por cima do mesmo jeito.
 *
 * 1.9.5: também vigia o Wi-Fi. A depuração por Wi-Fi (por onde o Calivix alcança a box) só funciona com Wi-Fi, e
 * o Android a desliga quando a box está só nos dados do celular. Antes ela era religada uma vez por partida, e se
 * o Wi-Fi chegasse depois ficava desligada até alguém ligar à mão. Agora, a cada Wi-Fi que conecta, ela é religada.
 *
 * 1.9.6: ao acordar, depois do Calivix Carro, abre o app escolhido para a partida (veja Depuracao.abrirDepois).
 */
public class Ouvinte extends NotificationListenerService {
    private static final String TAG = "CarroOuvinte";
    private BroadcastReceiver acordar;
    private ConnectivityManager.NetworkCallback wifi;

    @Override
    public void onListenerConnected() {
        if (acordar != null) return;
        acordar = new BroadcastReceiver() {
            @Override
            public void onReceive(Context c, Intent i) {
                final Context app = c.getApplicationContext();
                new Handler(Looper.getMainLooper()).postDelayed(() -> conferir(app, "acordou"), 1500);
            }
        };
        IntentFilter f = new IntentFilter(Intent.ACTION_SCREEN_ON);
        f.addAction(Intent.ACTION_USER_PRESENT);
        try { registerReceiver(acordar, f); } catch (Exception e) { Log.w(TAG, "não vigio o acordar", e); acordar = null; }
        vigiarWifi();
    }

    private void vigiarWifi() {
        if (wifi != null) return;
        final Context app = getApplicationContext();
        final Handler h = new Handler(Looper.getMainLooper());
        wifi = new ConnectivityManager.NetworkCallback() {
            @Override public void onAvailable(Network n) {
                // o Android desliga a depuração ao trocar de rede e só depois liga o Wi-Fi novo: religa duas vezes
                h.postDelayed(() -> religar(app), 3000);
                h.postDelayed(() -> religar(app), 15000);
            }
        };
        try {
            getSystemService(ConnectivityManager.class).registerNetworkCallback(
                new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).build(), wifi, h);
        } catch (Exception e) { Log.w(TAG, "não vigio o Wi-Fi", e); wifi = null; }
    }

    private static void religar(Context app) {
        boolean antes = Depuracao.wifiLigada(app);
        Depuracao.ligar(app);
        if (!antes) Depuracao.anotar(app, "Wi-Fi conectou: depuração por Wi-Fi religada");
    }

    @Override
    public void onListenerDisconnected() {
        if (acordar != null) try { unregisterReceiver(acordar); } catch (Exception ignored) {}
        acordar = null;
        if (wifi != null) try { getSystemService(ConnectivityManager.class).unregisterNetworkCallback(wifi); } catch (Exception ignored) {}
        wifi = null;
    }

    private static long ultimo;

    /** Tela inicial não é o Calivix Carro: abre por cima (uma vez a cada 10 s; a tela e o desbloqueio vêm juntos). */
    static void conferir(Context app, String quando) {
        boolean eh = Depuracao.ehTelaInicial(app);
        Depuracao.anotar(app, quando + ": tela inicial " + Depuracao.telaInicial(app));
        Depuracao.abrirDepois(app);
        if (eh || System.currentTimeMillis() - ultimo < 10_000) return;
        ultimo = System.currentTimeMillis();
        try { app.startActivity(new Intent(app, Inicio.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
        catch (Exception e) { Log.w(TAG, "não abri o Calivix Carro", e); }
        Inicio.ligarEspelho(app);
    }
}
