package com.calivix.play;

import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.util.Log;

/**
 * Som da placa de captura (USB Audio Class 1). O Android da box não cria a entrada de áudio da placa,
 * então o app lê o som dela direto (código nativo: transferências isócronas) e toca na box com o
 * menor atraso possível. Usa uma conexão USB só dele, separada da imagem.
 */
final class SomUsb {
    private static final String TAG = "PlaySomUsb";
    static { System.loadLibrary("somusb"); }

    private static native long abrirNativo(int fd, int endpoint, int tamanhoPacote);
    private static native int lerNativo(long h, byte[] saida);
    private static native void pararNativo(long h);
    private static native void liberarNativo(long h);

    private UsbDeviceConnection con;
    private UsbInterface base, ativa;
    private long h;
    private volatile AudioTrack trilha;
    private Thread fio;
    private volatile boolean rodando;
    private volatile float volume = 1f;
    final int canais, bits, taxa;
    private final UsbEndpoint ep;

    private SomUsb(UsbInterface base, UsbInterface ativa, UsbEndpoint ep, int canais, int bits, int taxa) {
        this.base = base; this.ativa = ativa; this.ep = ep; this.canais = canais; this.bits = bits; this.taxa = taxa;
    }

    /** O som da placa, se ela tiver (interface de áudio com entrada isócrona em PCM de 16 bits). */
    static SomUsb procurar(UsbDevice d, byte[] descritores) {
        UsbInterface base = null, ativa = null;
        UsbEndpoint ep = null;
        for (int i = 0; i < d.getInterfaceCount(); i++) {
            UsbInterface it = d.getInterface(i);
            if (it.getInterfaceClass() != UsbConstants.USB_CLASS_AUDIO || it.getInterfaceSubclass() != 2) continue;
            if (it.getAlternateSetting() == 0 && base == null) base = it;
            for (int e = 0; e < it.getEndpointCount(); e++) {
                UsbEndpoint x = it.getEndpoint(e);
                if (x.getDirection() == UsbConstants.USB_DIR_IN && x.getType() == UsbConstants.USB_ENDPOINT_XFER_ISOC && ativa == null) { ativa = it; ep = x; }
            }
        }
        if (ativa == null) return null;
        if (base == null) base = ativa;
        // formato da alternativa escolhida (descritor FORMAT_TYPE I dentro dela)
        int canais = 2, bits = 16, taxa = 48000;
        int i = 0, numIf = -1, alt = -1;
        while (i + 2 <= descritores.length) {
            int L = descritores[i] & 0xff, t = descritores[i + 1] & 0xff;
            if (L == 0 || i + L > descritores.length) break;
            if (t == 4) { numIf = descritores[i + 2] & 0xff; alt = descritores[i + 3] & 0xff; }
            else if (t == 0x24 && numIf == ativa.getId() && alt == ativa.getAlternateSetting() && (descritores[i + 2] & 0xff) == 2 && L >= 11) {
                canais = descritores[i + 4] & 0xff;
                bits = descritores[i + 6] & 0xff;
                int n = descritores[i + 7] & 0xff, melhor = 0;
                for (int k = 0; k < n && i + 8 + 3 * k + 3 <= i + L; k++) {
                    int r = (descritores[i + 8 + 3 * k] & 0xff) | (descritores[i + 9 + 3 * k] & 0xff) << 8 | (descritores[i + 10 + 3 * k] & 0xff) << 16;
                    if (r == 48000) { melhor = r; break; }
                    if (r > melhor) melhor = r;
                }
                if (melhor > 0) taxa = melhor;
            }
            i += L;
        }
        if (bits != 16 || canais < 1 || canais > 2) { Log.w(TAG, "formato não suportado: " + canais + " canais, " + bits + " bits"); return null; }
        return new SomUsb(base, ativa, ep, canais, bits, taxa);
    }

    private AudioManager am;
    private AudioFocusRequest foco;
    private volatile boolean semFoco; // ligação ou outro app com o som: fica calado até devolverem

    private AudioTrack criarTrilha() {
        int canal = canais == 2 ? AudioFormat.CHANNEL_OUT_STEREO : AudioFormat.CHANNEL_OUT_MONO;
        int min = AudioTrack.getMinBufferSize(taxa, canal, AudioFormat.ENCODING_PCM_16BIT);
        AudioTrack t = new AudioTrack.Builder()
            .setAudioAttributes(atributos())
            .setAudioFormat(new AudioFormat.Builder().setSampleRate(taxa).setChannelMask(canal).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
            .setBufferSizeInBytes(Math.max(min, taxa * canais * 2 / 25)) // ~40 ms de folga
            .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build();
        t.setVolume(semFoco ? 0f : volume);
        t.play();
        return t;
    }

    private static AudioAttributes atributos() {
        return new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build();
    }

    /** Pede o som ao Android como um player de vídeo: numa ligação ele avisa, o app se cala e volta quando ela acaba. */
    private void pedirFoco(android.content.Context c) {
        am = c.getSystemService(AudioManager.class);
        foco = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(atributos())
            .setWillPauseWhenDucked(false)
            .setOnAudioFocusChangeListener(m -> {
                Log.i(TAG, "foco do som: " + m);
                semFoco = m == AudioManager.AUDIOFOCUS_LOSS || m == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT;
                AudioTrack t = trilha;
                if (t != null) t.setVolume(semFoco ? 0f : (m == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK ? volume * 0.3f : volume));
            })
            .build();
        int r = am.requestAudioFocus(foco);
        semFoco = r != AudioManager.AUDIOFOCUS_REQUEST_GRANTED && r != AudioManager.AUDIOFOCUS_REQUEST_DELAYED;
        if (semFoco) Log.i(TAG, "o Android não deu o som agora (ligação?): fica calado até liberar");
    }

    void comecar(android.content.Context c, UsbManager um, UsbDevice d) throws Exception {
        con = um.openDevice(d);
        if (con == null) throw new Exception("o Android não abriu o som da placa");
        if (!con.claimInterface(base, true)) throw new Exception("o som da placa está em uso");
        if (!con.setInterface(ativa)) throw new Exception("a placa não ligou o som");
        // taxa de amostragem no endpoint (UAC1 SET_CUR SAMPLING_FREQ_CONTROL)
        byte[] f = { (byte) taxa, (byte) (taxa >> 8), (byte) (taxa >> 16) };
        con.controlTransfer(0x22, 0x01, 0x0100, ep.getAddress(), f, 3, 500);
        pedirFoco(c);

        h = abrirNativo(con.getFileDescriptor(), ep.getAddress(), ep.getMaxPacketSize());
        // erro vem como -errno (pequeno); endereços na box podem parecer negativos (ponteiros marcados)
        if (h < 0 && h > -4096) { int err = (int) -h; h = 0; throw new Exception("o som da placa não começou (erro " + err + ")"); }
        trilha = criarTrilha();
        rodando = true;
        final int bytesQuadro = canais * 2;
        fio = new Thread(() -> {
            byte[] b = new byte[ep.getMaxPacketSize() * 8];
            int vazio = 0;
            long confere = 0;
            while (rodando) {
                int n = lerNativo(h, b);
                if (n < 0) { if (rodando) Log.w(TAG, "leitura: erro " + (-n)); break; }
                if (n == 0) { if (++vazio % 500 == 0) Log.i(TAG, "sem som chegando"); continue; }
                n -= n % bytesQuadro;
                // sem esperar: se a box atrasar, o som da placa é descartado em vez de acumular atraso
                AudioTrack t = trilha;
                int w = t.write(b, 0, n, AudioTrack.WRITE_NON_BLOCKING);
                long agora = System.currentTimeMillis();
                if (w == AudioTrack.ERROR_DEAD_OBJECT || w == AudioTrack.ERROR_INVALID_OPERATION) {
                    // a saída de som mudou (ligação, Bluetooth...) e a trilha morreu: cria outra
                    Log.i(TAG, "trilha de som perdida (" + w + "): criando outra");
                    try { t.release(); } catch (Exception ignore) {}
                    try { trilha = criarTrilha(); } catch (Exception e) { Log.w(TAG, "trilha", e); }
                } else if (agora - confere > 500) {
                    confere = agora;
                    // o Android pode parar a trilha numa ligação e não religar: religa
                    if (t.getPlayState() != AudioTrack.PLAYSTATE_PLAYING) { Log.i(TAG, "som estava parado: religando"); try { t.play(); } catch (Exception ignore) {} }
                }
            }
        }, "som-usb");
        fio.setPriority(Thread.MAX_PRIORITY);
        fio.start();
        Log.i(TAG, "som: " + canais + " canais, " + bits + " bits, " + taxa + " Hz, pacote " + ep.getMaxPacketSize());
    }

    void volume(float v) { volume = v; AudioTrack t = trilha; if (t != null && !semFoco) t.setVolume(v); }

    void parar() {
        rodando = false;
        if (h != 0) pararNativo(h);
        if (fio != null) { try { fio.join(1000); } catch (InterruptedException ignore) {} fio = null; }
        if (h != 0) { liberarNativo(h); h = 0; }
        if (trilha != null) { try { trilha.stop(); } catch (Exception ignore) {} trilha.release(); trilha = null; }
        if (am != null && foco != null) { am.abandonAudioFocusRequest(foco); foco = null; }
        if (con != null) {
            try { con.setInterface(base); } catch (Exception ignore) {}
            try { con.releaseInterface(base); } catch (Exception ignore) {}
            con.close(); con = null;
        }
    }
}
