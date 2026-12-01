package com.calivix.carro;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * O Benilab soltou a captura da tela (1.9.1, 29/11/2026).
 *
 * O Android só deixa um app gravar a tela por vez. O Benilab da box pega a
 * gravação só enquanto alguém a acessa de outra máquina (isso derruba o
 * espelho dos monitores, que para em Espelho.parar) e, pouco depois do fim do
 * acesso, solta a tela e manda com.benilab.TELA_LIVRE para este app. Aqui o
 * espelho volta pelo caminho de sempre (Inicio.ligarEspelho): só se o espelho
 * estiver ligado nos Ajustes e não estiver rodando.
 */
public class TelaLivre extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        if (i == null || !"com.benilab.TELA_LIVRE".equals(i.getAction())) return;
        final Context app = c.getApplicationContext();
        // um respiro para o Android terminar de fechar a gravação do Benilab
        new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> Inicio.ligarEspelho(app), 1500);
    }
}
