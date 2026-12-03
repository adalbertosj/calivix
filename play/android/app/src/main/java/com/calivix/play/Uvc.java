package com.calivix.play;

import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.hardware.usb.UsbRequest;
import android.util.Log;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Placa de captura USB (UVC) lida direto pelo USB, sem o driver do sistema: o Android da box reconhece a
 * placa mas não a oferece aos apps como câmera. Aqui o app lê os descritores, combina o formato com a
 * placa (probe/commit) e recebe os quadros MJPEG pela transferência "bulk" — a que a MS2130 usa e que o
 * Android deixa um app fazer em Java.
 */
final class Uvc {
    private static final String TAG = "PlayUvc";

    /** Um modo de imagem que a placa oferece (MJPEG). */
    static final class Modo {
        final int formato, quadro, w, h;
        final int[] intervalos; // em unidades de 100 ns
        Modo(int formato, int quadro, int w, int h, int[] intervalos) { this.formato = formato; this.quadro = quadro; this.w = w; this.h = h; this.intervalos = intervalos; }
        float fps(int i) { return 1e7f / intervalos[i]; }
        String nome() { return w + "×" + h; }
    }

    interface Quadros {
        /** Um quadro JPEG completo (o vetor é reaproveitado depois da volta). */
        void quadro(byte[] jpeg, int tamanho);
        void fim(String motivo);
    }

    final UsbDevice dispositivo;
    final List<Modo> modos = new ArrayList<>();
    private UsbInterface vc, vs;
    private UsbEndpoint entrada;
    private int versaoUvc = 0x0100;
    private UsbDeviceConnection con;
    /** Descritores crus da placa (o som usa para achar o formato do áudio). */
    byte[] descritores = new byte[0];
    private volatile boolean rodando;
    private Thread fio;

    private Uvc(UsbDevice d) { dispositivo = d; }

    /** Todas as placas de vídeo (classe 14) ligadas à box. */
    static java.util.List<UsbDevice> todas(UsbManager um) {
        java.util.List<UsbDevice> l = new java.util.ArrayList<>();
        for (UsbDevice d : um.getDeviceList().values())
            for (int i = 0; i < d.getInterfaceCount(); i++)
                if (d.getInterface(i).getInterfaceClass() == UsbConstants.USB_CLASS_VIDEO) { l.add(d); break; }
        l.sort((a, b) -> a.getDeviceName().compareTo(b.getDeviceName()));
        return l;
    }

    /** Chave para o nome que você deu à placa (fabricante, modelo e, se o Android deixar ler, número de série). */
    static String chave(UsbDevice d) {
        String serie = null;
        try { serie = d.getSerialNumber(); } catch (Exception ignore) {}
        return String.format(Locale.ROOT, "%04x:%04x", d.getVendorId(), d.getProductId()) + (serie != null && !serie.isEmpty() ? ":" + serie : "");
    }

    /** O nome que você deu à placa nesta box, ou o de fábrica. */
    static String nomeLocal(android.content.Context c, UsbDevice d) {
        String n = c.getSharedPreferences("play", android.content.Context.MODE_PRIVATE).getString("aovivo.nome." + chave(d), "");
        return n.isEmpty() ? nome(d) : n;
    }

    /** A primeira placa de vídeo (classe 14) ligada à box, ou null. */
    static UsbDevice procurar(UsbManager um) {
        for (UsbDevice d : um.getDeviceList().values())
            for (int i = 0; i < d.getInterfaceCount(); i++)
                if (d.getInterface(i).getInterfaceClass() == UsbConstants.USB_CLASS_VIDEO) return d;
        return null;
    }

    static String nome(UsbDevice d) {
        String n = d.getProductName();
        if (n == null || n.trim().isEmpty()) n = d.getManufacturerName();
        if (n == null || n.trim().isEmpty()) n = String.format(Locale.ROOT, "Placa %04x:%04x", d.getVendorId(), d.getProductId());
        return n.trim();
    }

    /** Abre a placa (precisa da permissão do USB) e lê os modos que ela oferece. */
    static Uvc abrir(UsbManager um, UsbDevice d) throws Exception {
        Uvc u = new Uvc(d);
        u.con = um.openDevice(d);
        if (u.con == null) throw new Exception("o Android não abriu a placa");
        try {
            for (int i = 0; i < d.getInterfaceCount(); i++) {
                UsbInterface it = d.getInterface(i);
                if (it.getInterfaceClass() != UsbConstants.USB_CLASS_VIDEO) continue;
                if (it.getInterfaceSubclass() == 1 && u.vc == null) u.vc = it;
                if (it.getInterfaceSubclass() == 2) {
                    for (int e = 0; e < it.getEndpointCount(); e++) {
                        UsbEndpoint ep = it.getEndpoint(e);
                        if (ep.getDirection() == UsbConstants.USB_DIR_IN && ep.getType() == UsbConstants.USB_ENDPOINT_XFER_BULK && u.vs == null) { u.vs = it; u.entrada = ep; }
                    }
                }
            }
            if (u.vs == null) throw new Exception("esta placa manda a imagem de um jeito que o app ainda não lê (isócrono)");
            u.descritores = u.con.getRawDescriptors();
            u.lerDescritores(u.descritores);
            if (u.modos.isEmpty()) throw new Exception("a placa não oferece imagem em MJPEG");
            // tira o driver do sistema e fica com a placa
            if (u.vc != null) u.con.claimInterface(u.vc, true);
            if (!u.con.claimInterface(u.vs, true)) throw new Exception("outro app está usando a placa");
            return u;
        } catch (Exception e) { u.fechar(); throw e; }
    }

    private void lerDescritores(byte[] b) {
        int i = 0, classe = -1, sub = -1, numIf = -1;
        while (i + 2 <= b.length) {
            int L = b[i] & 0xff, t = b[i + 1] & 0xff;
            if (L == 0 || i + L > b.length) break;
            if (t == 4) { numIf = b[i + 2] & 0xff; classe = b[i + 5] & 0xff; sub = b[i + 6] & 0xff; }
            else if (t == 0x24 && classe == 0x0e && sub == 1 && (b[i + 2] & 0xff) == 1 && L >= 5) versaoUvc = u16(b, i + 3);
            else if (t == 0x24 && classe == 0x0e && sub == 2 && vs != null && numIf == vs.getId()) {
                int st = b[i + 2] & 0xff;
                if (st == 0x07 && L >= 26) { // VS_FRAME_MJPEG
                    int fmt = formatoAtual, idx = b[i + 3] & 0xff, w = u16(b, i + 5), h = u16(b, i + 7);
                    int n = b[i + 25] & 0xff;
                    int[] iv;
                    if (n == 0) iv = new int[] { (int) u32(b, i + 26) }; // contínuo: fica o mínimo
                    else { iv = new int[n]; for (int k = 0; k < n && i + 26 + 4 * k + 4 <= i + L; k++) iv[k] = (int) u32(b, i + 26 + 4 * k); }
                    java.util.Arrays.sort(iv); // menor intervalo = mais quadros primeiro
                    if (fmt > 0) modos.add(new Modo(fmt, idx, w, h, iv));
                } else if (st == 0x06) formatoAtual = b[i + 3] & 0xff; // VS_FORMAT_MJPEG
                else if (st == 0x04 || st == 0x10) formatoAtual = -1;   // outros formatos: ignorados
            }
            i += L;
        }
        modos.sort((a, c) -> Long.compare((long) c.w * c.h, (long) a.w * a.h));
    }
    private int formatoAtual = -1;

    private static int u16(byte[] b, int o) { return (b[o] & 0xff) | (b[o + 1] & 0xff) << 8; }
    private static long u32(byte[] b, int o) { return (b[o] & 0xffL) | (b[o + 1] & 0xffL) << 8 | (b[o + 2] & 0xffL) << 16 | (b[o + 3] & 0xffL) << 24; }

    // ---------- negociação (probe/commit) e leitura ----------
    private int tamanhoSonda() { return versaoUvc >= 0x0150 ? 48 : versaoUvc >= 0x0110 ? 34 : 26; }

    /** Começa a receber quadros no modo e na taxa escolhidos. Volta o tamanho máximo de quadro combinado. */
    void comecar(Modo m, int intervalo, Quadros saida) throws Exception {
        parar();
        int n = tamanhoSonda();
        ByteBuffer p = ByteBuffer.allocate(n).order(ByteOrder.LITTLE_ENDIAN);
        p.putShort(0, (short) 1);              // bmHint: manter o intervalo
        p.put(2, (byte) m.formato);
        p.put(3, (byte) m.quadro);
        p.putInt(4, intervalo);
        byte[] sonda = p.array();
        if (con.controlTransfer(0x21, 0x01, 0x0100, vs.getId(), sonda, n, 1000) < 0) throw new Exception("a placa não aceitou o modo (probe)");
        byte[] resp = new byte[n];
        if (con.controlTransfer(0xA1, 0x81, 0x0100, vs.getId(), resp, n, 1000) < 0) resp = sonda;
        if (con.controlTransfer(0x21, 0x01, 0x0200, vs.getId(), resp, n, 1000) < 0) throw new Exception("a placa não aceitou o modo (commit)");
        ByteBuffer r = ByteBuffer.wrap(resp).order(ByteOrder.LITTLE_ENDIAN);
        int maxQuadro = r.getInt(18), maxCarga = r.getInt(22);
        if (maxQuadro <= 0 || maxQuadro > 32 << 20) maxQuadro = m.w * m.h * 2;
        if (maxCarga <= 0 || maxCarga > 4 << 20) maxCarga = 512 * 1024;
        con.setInterface(vs);
        Log.i(TAG, "modo " + m.nome() + " @" + (1e7f / intervalo) + " carga " + maxCarga + " quadro " + maxQuadro + " uvc " + Integer.toHexString(versaoUvc));
        final int carga = maxCarga, tamQuadro = maxQuadro;
        rodando = true;
        fio = new Thread(() -> ler(carga, tamQuadro, saida), "uvc-leitura");
        fio.setPriority(Thread.MAX_PRIORITY);
        fio.start();
    }

    private void ler(int carga, int tamQuadro, Quadros saida) {
        final int N = 6;
        UsbRequest[] reqs = new UsbRequest[N];
        ByteBuffer[] bufs = new ByteBuffer[N];
        byte[] quadro = new byte[tamQuadro + carga];
        int pos = 0, fid = -1;
        boolean erro = false;
        String motivo = null;
        byte[] tmp = new byte[carga];
        try {
            for (int i = 0; i < N; i++) {
                reqs[i] = new UsbRequest();
                reqs[i].initialize(con, entrada);
                bufs[i] = ByteBuffer.allocateDirect(carga);
                reqs[i].setClientData(i);
                if (!reqs[i].queue(bufs[i])) throw new Exception("não deu para pedir dados à placa");
            }
            long semDados = System.currentTimeMillis();
            while (rodando) {
                UsbRequest r = con.requestWait(2000);
                if (r == null) {
                    if (System.currentTimeMillis() - semDados > 6000) { motivo = "a placa parou de mandar imagem"; break; }
                    continue;
                }
                int k = (Integer) r.getClientData();
                ByteBuffer b = bufs[k];
                int len = b.position();
                if (len > 0) {
                    semDados = System.currentTimeMillis();
                    b.flip();
                    b.get(tmp, 0, len);
                    int hl = tmp[0] & 0xff, info = len > 1 ? tmp[1] & 0xff : 0;
                    if (hl >= 2 && hl <= 12 && hl <= len && (info & 0x80) != 0) {
                        int f = info & 1;
                        if (fid >= 0 && f != fid && pos > 0) { // quadro novo começou sem EOF no anterior
                            if (!erro) entregar(saida, quadro, pos);
                            pos = 0; erro = false;
                        }
                        fid = f;
                        if ((info & 0x40) != 0) erro = true;
                        int dados = len - hl;
                        if (dados > 0 && pos + dados <= quadro.length) { System.arraycopy(tmp, hl, quadro, pos, dados); pos += dados; }
                        else if (dados > 0) erro = true;
                        if ((info & 0x02) != 0) { // fim do quadro
                            if (!erro) entregar(saida, quadro, pos);
                            pos = 0; erro = false;
                        }
                    } else if (pos + len <= quadro.length) { // continuação sem cabeçalho
                        System.arraycopy(tmp, 0, quadro, pos, len); pos += len;
                    }
                }
                b.clear();
                if (rodando && !r.queue(b)) { motivo = "a placa foi desligada"; break; }
            }
        } catch (Exception e) {
            Log.e(TAG, "leitura", e);
            motivo = e.getMessage();
        } finally {
            for (UsbRequest r : reqs) if (r != null) { try { r.cancel(); r.close(); } catch (Exception ignore) {} }
        }
        if (rodando) { rodando = false; saida.fim(motivo == null ? "a placa parou" : motivo); }
    }

    private static void entregar(Quadros saida, byte[] q, int n) {
        // MJPEG válido começa em FFD8
        if (n > 4 && (q[0] & 0xff) == 0xff && (q[1] & 0xff) == 0xd8) saida.quadro(q, n);
    }

    void parar() {
        rodando = false;
        Thread t = fio; fio = null;
        if (t != null) { try { t.join(1500); } catch (InterruptedException ignore) {} }
    }

    void fechar() {
        parar();
        if (con != null) {
            try { if (vs != null) con.releaseInterface(vs); } catch (Exception ignore) {}
            try { if (vc != null) con.releaseInterface(vc); } catch (Exception ignore) {}
            con.close();
            con = null;
        }
    }
}
