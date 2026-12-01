package com.calivix.carro;

import android.app.Activity;
import android.content.Intent;
import android.media.projection.MediaProjectionManager;
import android.os.Bundle;
import android.widget.Toast;

/**
 * Pede a captura da tela ao Android (sem janela de aviso: o Calivix libera PROJECT_MEDIA) e entrega ao serviço do espelho.
 * Invisível; fecha sozinha.
 */
public class EspelhoAtivar extends Activity {
    private static final int PEDIDO = 1;
    private static int falhas;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        if (b != null) return; // recriada: o pedido já foi feito
        try {
            MediaProjectionManager mpm = getSystemService(MediaProjectionManager.class);
            startActivityForResult(mpm.createScreenCaptureIntent(), PEDIDO);
        } catch (Exception e) {
            finish();
        }
    }

    @Override
    protected void onActivityResult(int pedido, int resultado, Intent dados) {
        super.onActivityResult(pedido, resultado, dados);
        if (pedido == PEDIDO && resultado == RESULT_OK && dados != null) {
            Intent s = new Intent(this, Espelho.class).putExtra(Espelho.RESULTADO, resultado).putExtra(Espelho.DADOS, dados);
            startForegroundService(s);
            falhas = 0;
        } else if (++falhas < 3) {
            // pode ter sido só a tela mudando de tamanho (entrar/sair do 16:9): tenta de novo daqui a pouco
            final android.content.Context app = getApplicationContext();
            new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> Inicio.ligarEspelho(app), 3000);
        } else {
            falhas = 0;
            Prefs.monitores(this, Prefs.COMUM);
            Toast.makeText(this, "Espelho dos monitores: o Android não liberou a captura da tela", Toast.LENGTH_LONG).show();
        }
        finish();
        overridePendingTransition(0, 0);
    }
}
