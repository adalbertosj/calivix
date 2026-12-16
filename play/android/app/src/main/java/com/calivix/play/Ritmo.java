package com.calivix.play;

/**
 * 2.0.38: ritmo dos quadros no No Ar da box, para o registro do servidor. Conta os intervalos entre quadros
 * (tropeços = mais de 50 ms, numa fonte de 30 q/s o normal é 33 ms) e quanto tempo cada quadro leva para ser
 * desenhado. Dá para saber se a imagem perde fluidez ao chegar (decodificador) ou ao ser desenhada (telas).
 */
final class Ritmo {
    private long ultimo, n, tropecos, max, durN, durSoma, durMax;

    synchronized void quadro() {
        long agora = System.nanoTime();
        if (ultimo > 0) {
            long d = (agora - ultimo) / 1_000_000;
            n++;
            if (d > 50) tropecos++;
            if (d > max) max = d;
        }
        ultimo = agora;
    }

    synchronized void duracao(long ns) {
        long ms = ns / 1_000_000;
        durN++; durSoma += ms;
        if (ms > durMax) durMax = ms;
    }

    /** "tropeços/maior intervalo" (e ":média/maior duração", se houver) desde a última leitura; zera a conta. */
    synchronized String ler() {
        String s = tropecos + "/" + max + (durN > 0 ? ":" + (durSoma / durN) + "/" + durMax : "");
        n = tropecos = max = durN = durSoma = durMax = 0;
        return s;
    }
}
