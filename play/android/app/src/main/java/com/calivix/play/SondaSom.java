package com.calivix.play;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.os.SystemClock;

/**
 * 2.0.41: percebe quando a saída de som da box para de andar. Na box do carro a ligação é da central (CarPlay do
 * carro), não do Android: nenhum aviso de ligação chega ao app, só o som deixa de ser consumido. O player do Estável
 * se guia pelo som, então a imagem congelava junto. Esta sonda toca silêncio e olha se ele avança. Só toca durante
 * a ligação (para saber quando ela acaba): fora dela, uma segunda faixa de som do app deixava o No Ar mudo na box.
 */
final class SondaSom {
    private AudioTrack t;
    private Thread fio;
    private volatile boolean rodando;
    private volatile long ultimoAvanco;
    private volatile boolean avancou;
    private long abertaEm;

    void iniciar() {
        if (rodando) return;
        abertaEm = SystemClock.uptimeMillis();
        try {
            int sr = 48000;
            int min = AudioTrack.getMinBufferSize(sr, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT);
            t = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
                .setAudioFormat(new AudioFormat.Builder().setSampleRate(sr).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                .setBufferSizeInBytes(Math.max(min, 9600))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build();
            // volume normal (o som é silêncio de qualquer jeito): a mesa de som da box aplica um volume só por app, e o
            // volume 0 da sonda emudecia o No Ar inteiro
            t.play();
        } catch (Exception e) { t = null; return; }
        rodando = true;
        avancou = false;
        ultimoAvanco = SystemClock.uptimeMillis();
        final AudioTrack a = t;
        fio = new Thread(() -> {
            short[] zero = new short[480];
            int ult = -1;
            while (rodando) {
                try {
                    a.write(zero, 0, zero.length, AudioTrack.WRITE_NON_BLOCKING);
                    int p = a.getPlaybackHeadPosition();
                    if (p != ult) { if (ult >= 0 && p > 0) avancou = true; ult = p; ultimoAvanco = SystemClock.uptimeMillis(); }
                } catch (Exception ignore) {}
                try { Thread.sleep(10); } catch (InterruptedException e) { return; }
            }
        }, "sonda-som");
        fio.start();
    }

    /** A saída de som está parada há mais de 1,2 s. */
    boolean parada() { return rodando && SystemClock.uptimeMillis() - ultimoAvanco > 1200; }

    /** 2.0.51: abre de novo a sonda que não abriu ou que não anda há 5 s (a faixa de som dela pode ter morrido com a ligação). */
    void insistir() {
        if (SystemClock.uptimeMillis() - abertaEm < 5000 || rodando && SystemClock.uptimeMillis() - ultimoAvanco < 5000) return;
        parar();
        iniciar();
    }

    /** O silêncio está sendo consumido de novo (a saída de som voltou). */
    boolean andando() { return rodando && avancou && SystemClock.uptimeMillis() - ultimoAvanco < 300; }

    void parar() {
        rodando = false;
        if (fio != null) fio.interrupt();
        fio = null;
        if (t != null) { try { t.stop(); } catch (Exception ignore) {} try { t.release(); } catch (Exception ignore) {} }
        t = null;
    }
}
