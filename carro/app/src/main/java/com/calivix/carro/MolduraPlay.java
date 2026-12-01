package com.calivix.carro;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * O Calivix Play avisa que está mostrando o vídeo nos monitores (modo Moldura): a janela do espelho sai da
 * frente enquanto o aviso valer. Ele repete o aviso a cada poucos segundos; se parar (o Play fechou ou travou),
 * o espelho volta sozinho em até 15 s. Só apps com a mesma assinatura podem mandar (permissão TELAS).
 */
public class MolduraPlay extends BroadcastReceiver {
    static final String ACAO = "com.calivix.play.MOLDURA";

    @Override
    public void onReceive(Context c, Intent i) {
        if (i == null || !ACAO.equals(i.getAction())) return;
        Espelho.molduraPlayAte = i.getBooleanExtra("ativa", false) ? System.currentTimeMillis() + 15_000 : 0;
    }
}
