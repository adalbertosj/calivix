package com.calivix.play;

import android.graphics.Bitmap;

import java.nio.ShortBuffer;
import java.util.ArrayDeque;

/**
 * Acha a imagem de verdade dentro do quadro da placa, sem as faixas pretas que a fonte manda (por exemplo,
 * um vídeo do YouTube num iPad: faixas nas laterais da tela do iPad e em cima e embaixo do vídeo).
 *
 * Para não "pular" a cada cena escura: as faixas são simétricas (mesma largura dos dois lados), o recorte
 * tem que dar numa proporção comum (16:9, 4:3, 21:9...), quadros escuros não contam, e o corte só AUMENTA
 * depois de ficar igual por alguns segundos; se aparecer imagem fora dele, ele DIMINUI na hora (nunca corta
 * o que tem imagem).
 */
final class Recorte {
    private static final long JANELA_MS = 4000;
    private static final int ESCURO = 36;              // brilho (0–255) abaixo disso é faixa preta
    private static final float[] PROPORCOES = { 16f / 9, 4f / 3, 21f / 9, 2.39f, 1.85f, 3f / 2, 16f / 10, 1f, 9f / 16, 3f / 4 };

    private ShortBuffer px;
    private int W, H;
    // margens aplicadas (pixels de cada lado)
    private int mx, my;
    private final ArrayDeque<long[]> medidas = new ArrayDeque<>(); // {hora, mx, my}

    int x() { return mx; }
    int y() { return my; }
    int w() { return W - 2 * mx; }
    int h() { return H - 2 * my; }

    // 2.0.21: o primeiro corte é decidido logo (4 medidas); depois, só faixas de verdade (mais de 3% de cada lado)
    // aumentam o corte. Antes ele crescia 3 s depois de a imagem aparecer e uma borda fina virava um zoom espontâneo.
    private boolean decidido;
    boolean decidido() { return decidido; }
    void zerar() { medidas.clear(); mx = my = 0; decidido = false; }

    // 2.0.36: travado (No Ar), o corte não cresce mais, mas DIMINUI se a imagem passar dele em todas as medidas de
    // 3 s seguidos (dos dois lados, pois as faixas são simétricas). Antes ele ficava travado para sempre: um corte
    // errado do primeiro segundo (a imagem ainda chegando) virava um zoom até sair do No Ar. Logo do canal ou
    // legenda ficam num lado só e não mexem no corte.
    private boolean travado;
    void travar(boolean t) { travado = t; }

    /** Mede um quadro (RGB_565). Chamar algumas vezes por segundo, não em todos. */
    void medir(Bitmap bm) {
        int w = bm.getWidth(), h = bm.getHeight();
        if (w != W || h != H) {
            // nova resolução: o corte segue a mesma fração da imagem
            if (W > 0 && H > 0) { mx = mx * w / W; my = my * h / H; }
            W = w; H = h; medidas.clear(); px = null;
        }
        if (bm.getConfig() != Bitmap.Config.RGB_565) return;
        if (px == null || px.capacity() < w * h) px = ShortBuffer.allocate(w * h);
        px.clear();
        bm.copyPixelsToBuffer(px);
        short[] a = px.array();

        // perfis de linhas e colunas: quantos pontos (amostrados) têm brilho
        final int PASSO = 4;
        int[] col = new int[w / PASSO + 1], lin = new int[h / PASSO + 1];
        int claros = 0;
        for (int yy = 0, li = 0; yy < h; yy += PASSO, li++) {
            int base = yy * w;
            for (int xx = 0, ci = 0; xx < w; xx += PASSO, ci++) {
                int p = a[base + xx] & 0xffff;
                int r = (p >> 11) << 3, g = ((p >> 5) & 63) << 2, b = (p & 31) << 3;
                if ((r * 77 + g * 150 + b * 29) >> 8 > ESCURO) { col[ci]++; lin[li]++; claros++; }
            }
        }
        int nl = (h + PASSO - 1) / PASSO, nc = (w + PASSO - 1) / PASSO;
        if (claros < nl * nc / 50) return; // quadro quase todo escuro: não diz nada sobre as faixas
        int minL = Math.max(1, nc / 100), minC = Math.max(1, nl / 100);
        int topo = 0, base = nl - 1, esq = 0, dir = nc - 1;
        while (topo < nl && lin[topo] < minL) topo++;
        while (base > topo && lin[base] < minL) base--;
        while (esq < nc && col[esq] < minC) esq++;
        while (dir > esq && col[dir] < minC) dir--;
        // faixas simétricas: vale a menor das duas (nunca corta imagem)
        int cx = Math.min(esq, nc - 1 - dir) * PASSO, cy = Math.min(topo, nl - 1 - base) * PASSO;
        if (cx < w / 60) cx = 0;
        if (cy < h / 60) cy = 0;
        cx = Math.min(cx, w / 3); cy = Math.min(cy, h / 3);
        if ((cx | cy) != 0 && !aceita(w, h, cx, cy)) {
            // não deu numa proporção conhecida: tenta só um dos eixos
            if (cx != 0 && aceita(w, h, cx, 0)) cy = 0;
            else if (cy != 0 && aceita(w, h, 0, cy)) cx = 0;
            else return; // provavelmente uma cena escura com algo claro no meio
        }
        long agora = System.currentTimeMillis();
        medidas.addLast(new long[] { agora, cx, cy });
        while (!medidas.isEmpty() && agora - medidas.peekFirst()[0] > JANELA_MS) medidas.removeFirst();
        if (!decidido) {
            if (medidas.size() < 4) return;
            long nx = Long.MAX_VALUE, ny = Long.MAX_VALUE;
            for (long[] m : medidas) { nx = Math.min(nx, m[1]); ny = Math.min(ny, m[2]); }
            mx = (int) nx; my = (int) ny; decidido = true;
            return;
        }
        if (travado) {
            if (agora - medidas.peekFirst()[0] < 3000) return;
            long nx = 0, ny = 0;
            for (long[] m : medidas) { nx = Math.max(nx, m[1]); ny = Math.max(ny, m[2]); }
            if (nx < mx) mx = (int) nx;
            if (ny < my) my = (int) ny;
            return;
        }
        // imagem apareceu fora do corte: diminui já
        if (cx < mx) mx = cx;
        if (cy < my) my = cy;
        // corte maior só quando todas as medidas da janela concordam (e a janela está cheia)
        if (agora - medidas.peekFirst()[0] >= JANELA_MS * 3 / 4) {
            long nx = Long.MAX_VALUE, ny = Long.MAX_VALUE;
            for (long[] m : medidas) { nx = Math.min(nx, m[1]); ny = Math.min(ny, m[2]); }
            if (nx > mx + w * 3 / 100) mx = (int) nx;
            if (ny > my + h * 3 / 100) my = (int) ny;
        }
    }

    // 2.0.22: faixa fina (menos de 6%) que deixa a imagem quase na proporção do quadro (16:10, 1.85 num quadro 16:9)
    // é a margem escura de um menu (a tela inicial da BTV tem 4% de cada lado), não faixa: virava um zoom que ia e
    // voltava. Faixas de verdade mudam bem a proporção (4:3, 21:9) ou são grandes nos dois lados (vídeo num iPad).
    private static boolean aceita(int w, int h, int cx, int cy) {
        int wc = w - 2 * cx, hc = h - 2 * cy;
        if (!proporcaoComum(wc, hc)) return false;
        if (Math.max((float) cx / w, (float) cy / h) >= 0.06f) return true;
        return Math.abs(((float) wc / hc) / ((float) w / h) - 1) >= 0.12f;
    }

    private static boolean proporcaoComum(int w, int h) {
        if (w <= 0 || h <= 0) return false;
        float r = (float) w / h;
        for (float p : PROPORCOES) if (Math.abs(r / p - 1) < 0.035f) return true;
        return false;
    }
}
