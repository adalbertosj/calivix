package com.calivix.play;

import android.graphics.SurfaceTexture;
import android.opengl.EGL14;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;
import android.opengl.GLES11Ext;
import android.opengl.GLES20;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;
import android.view.Surface;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * O coração do modo Moldura: o vídeo é decodificado UMA vez (o player desenha numa textura) e esta classe
 * copia cada quadro para várias telas ao mesmo tempo, cada uma com o vídeo inteiro, na proporção certa e
 * do maior tamanho que couber: no Haval (faixas nas laterais) e nos monitores (faixas finas em cima e embaixo),
 * sempre na resolução do próprio vídeo, sem ampliar uma cópia da tela.
 */
final class Projetor implements SurfaceTexture.OnFrameAvailableListener {
    private static final String TAG = "PlayProjetor";

    interface Pronto { void entrada(Surface s); }

    private static final class Saida { EGLSurface egl; int w, h; }

    private final HandlerThread fio = new HandlerThread("projetor");
    private final Handler h, principal;
    // 2.0.16: hora (uptime) do último quadro que chegou pela entrada; o No Ar usa para notar a imagem parada
    private volatile long ultimoQuadro = android.os.SystemClock.uptimeMillis();
    private final Map<Surface, Saida> saidas = new LinkedHashMap<>();
    private EGLDisplay dpy = EGL14.EGL_NO_DISPLAY;
    private EGLContext ctx = EGL14.EGL_NO_CONTEXT;
    private EGLConfig cfg;
    private EGLSurface pb = EGL14.EGL_NO_SURFACE;
    private int prog, tex, aPos, aTex, uMtx;
    private volatile SurfaceTexture st;
    private Surface entrada;
    private final float[] mtx = new float[16];
    private volatile float aspecto = 16f / 9f;
    private float cx, cy; // fração da imagem cortada de cada lado (faixas pretas da fonte; o No Ar usa)
    // medida das faixas pelo próprio Projetor (No Ar no modo Estável): uma cópia pequena do quadro, 4 vezes por segundo
    private boolean medir;
    // 2.0.34: depois de decidido, o corte fica travado (como na web desde 2.0.31): legenda, logo ou menu claro nas
    // faixas não fazem mais a imagem aproximar e afastar. Para medir de novo: Faixas desligado e ligado.
    private volatile boolean travar;
    private Recorte recorte;
    private int fbo, fboTex, fboW, fboH;
    private long ultimaMedida;
    final Ritmo ritmo = new Ritmo();
    private ByteBuffer leitura;
    private FloatBuffer cheio;
    private boolean temQuadro;
    private FloatBuffer vert;

    // 2.0.41: ritmo constante no No Ar ao vivo. Pela rede do celular os quadros chegam em rajadas (o servidor manda
    // um a cada 33 ms, a box recebia vários juntos e depois nenhum por centenas de ms): a imagem andava aos trancos
    // em 1080p. Agora cada quadro que chega é copiado para um anel de texturas e sai na tela no ritmo da fonte,
    // a cada vsync certo, com uns 3 quadros (0,1 s) de reserva.
    // 2.0.41: a reserva (alvo) varia: 3 quadros no Ao vivo, 1 no Ao vivo do controle (resposta mais rápida aos botões)
    // e 2 no Estável (que já chega no ritmo certo: o anel só encaixa cada quadro num vsync da tela de 30 Hz do carro,
    // em vez de desenhar na hora em que chega e às vezes perder a vez).
    private static final int ANEL = 8;
    private volatile int ALVO = 3;
    private boolean suave;
    private double periodoMs = 1000 / 30.0;
    private final int[] anelTex = new int[ANEL], anelFbo = new int[ANEL];
    private int anelW, anelH, entW = 1920, entH = 1080, mostrado = -1;
    private final java.util.ArrayDeque<Integer> fila = new java.util.ArrayDeque<>(), livres = new java.util.ArrayDeque<>();
    private boolean tocando;
    private long proximoNs;
    private android.view.Choreographer coreo;
    private int prog2, aPos2, aTex2, uMtx2;
    private static final float[] IDENT = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
    private final android.view.Choreographer.FrameCallback vs = new android.view.Choreographer.FrameCallback() {
        @Override public void doFrame(long t) { if (suave) { coreo.postFrameCallback(this); apresentar(t); } }
    };

    /** Liga (ou desliga) o ritmo constante com reserva (No Ar ao vivo); fps = quadros por segundo da fonte. */
    void suavizar(boolean s, double fps) { suavizar(s, fps, 3); }
    void suavizar(boolean s, double fps, int reserva) {
        h.post(() -> {
            ALVO = Math.max(1, Math.min(4, reserva));
            periodoMs = 1000 / Math.max(10, Math.min(60, fps > 0 ? fps : 30));
            if (s == suave) return;
            suave = s;
            if (s) {
                if (coreo == null) coreo = android.view.Choreographer.getInstance();
                proximoNs = 0; tocando = false;
                coreo.postFrameCallback(vs);
            } else {
                EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
                liberarAnel();
                redesenhar();
            }
        });
    }

    private void liberarAnel() {
        if (anelW > 0) {
            GLES20.glDeleteFramebuffers(ANEL, anelFbo, 0);
            GLES20.glDeleteTextures(ANEL, anelTex, 0);
        }
        anelW = anelH = 0;
        fila.clear(); livres.clear(); mostrado = -1; tocando = false;
    }

    private void garantirAnel() {
        if (anelW == entW && anelH == entH) return;
        liberarAnel();
        GLES20.glGenTextures(ANEL, anelTex, 0);
        GLES20.glGenFramebuffers(ANEL, anelFbo, 0);
        for (int i = 0; i < ANEL; i++) {
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, anelTex[i]);
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, entW, entH, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null);
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, anelFbo[i]);
            GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, anelTex[i], 0);
            livres.add(i);
        }
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        anelW = entW; anelH = entH;
    }

    /** Copia o quadro que acabou de chegar para o anel (se o anel está cheio, o mais antigo da fila sai). */
    private void guardarNoAnel() {
        garantirAnel();
        Integer i = livres.poll();
        if (i == null) i = fila.poll();
        if (i == null) return;
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, anelFbo[i]);
        GLES20.glViewport(0, 0, anelW, anelH);
        if (cheio == null) {
            float[] q = {-1, -1, 0, 0, 1, -1, 1, 0, -1, 1, 0, 1, 1, 1, 1, 1};
            cheio = ByteBuffer.allocateDirect(q.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            cheio.put(q).position(0);
        }
        FloatBuffer atual = vert;
        vert = cheio;
        desenhar(true, 0);
        vert = atual;
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        fila.add(i);
    }

    /** A cada vsync: mostra o próximo quadro da fila quando chega a hora dele. */
    private void apresentar(long agoraNs) {
        if (proximoNs != 0 && agoraNs + 4_000_000L < proximoNs) return;
        if (!tocando) { if (fila.size() < ALVO) return; tocando = true; proximoNs = agoraNs; }
        if (fila.isEmpty()) { tocando = false; return; } // acabou a reserva: espera juntar de novo
        while (fila.size() > ALVO + 3) livres.add(fila.poll()); // atrasou demais (rajada grande): pula para perto
        double p = periodoMs * (fila.size() > ALVO + 1 ? 0.92 : fila.size() < ALVO - 1 ? 1.08 : 1);
        proximoNs += (long) (p * 1e6);
        if (proximoNs < agoraNs) proximoNs = agoraNs;
        int i = fila.poll();
        if (mostrado >= 0) livres.add(mostrado);
        mostrado = i;
        long t0 = System.nanoTime();
        ritmo.quadro();
        EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
        redesenhar();
        ritmo.duracao(System.nanoTime() - t0);
    }

    Projetor(Pronto pronto, Handler principal) {
        fio.start();
        h = new Handler(fio.getLooper());
        this.principal = principal;
        h.post(() -> {
            try {
                iniciarEgl();
                final Surface s = entrada;
                principal.post(() -> pronto.entrada(s));
            } catch (Exception e) { Log.e(TAG, "EGL", e); }
        });
    }

    /** Proporção da imagem do vídeo (largura/altura já com o formato do pixel). */
    void video(int w, int hh, float par) {
        if (w <= 0 || hh <= 0) return;
        aspecto = w * (par > 0 ? par : 1f) / hh;
        h.post(this::redesenhar);
    }

    /** Corta uma fração da imagem de cada lado (fx nas laterais, fy em cima e embaixo; 0 = imagem inteira). */
    void recorte(float fx, float fy) {
        h.post(() -> { aplicarCorte(fx, fy); redesenhar(); });
    }

    /** Liga (ou desliga) a medida das faixas pretas da imagem: o corte acompanha a fonte sozinho. */
    void medirFaixas(boolean ligar) {
        h.post(() -> {
            medir = ligar;
            if (recorte != null) recorte.zerar();
            aplicarCorte(0, 0);
        });
    }

    /** Trava o corte depois da primeira decisão (No Ar ao vivo). */
    void travarCorte(boolean t) { travar = t; Recorte r = recorte; if (r != null) r.travar(t); }

    // 2.0.36: os primeiros quadros depois de a imagem começar (ou mudar de tamanho) não decidem o corte: a entrada
    // ainda pode estar no tamanho antigo e o quadro sai com bordas pretas que não existem na fonte (virava zoom)
    private volatile long medirDesde;

    private void aplicarCorte(float fx, float fy) {
        if (fx == cx && fy == cy) return;
        cx = Math.max(0f, Math.min(fx, 0.4f)); cy = Math.max(0f, Math.min(fy, 0.4f));
        float[] q = {-1, -1, cx, cy, 1, -1, 1 - cx, cy, -1, 1, cx, 1 - cy, 1, 1, 1 - cx, 1 - cy};
        vert.clear(); vert.put(q).position(0);
    }

    /** Desenha o quadro inteiro numa imagem pequena, lê os pixels e mede as faixas. */
    private void medirQuadro() {
        int w = 320, hh = Math.max(2, Math.round(320 / aspecto) & ~1);
        if (fbo == 0 || w != fboW || hh != fboH) {
            if (fbo != 0) { GLES20.glDeleteFramebuffers(1, new int[]{fbo}, 0); GLES20.glDeleteTextures(1, new int[]{fboTex}, 0); }
            int[] t = new int[1];
            GLES20.glGenTextures(1, t, 0); fboTex = t[0];
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, fboTex);
            GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, hh, 0, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null);
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
            GLES20.glGenFramebuffers(1, t, 0); fbo = t[0];
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo);
            GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, fboTex, 0);
            fboW = w; fboH = hh;
            leitura = ByteBuffer.allocateDirect(w * hh * 4).order(ByteOrder.nativeOrder());
            if (recorte == null) recorte = new Recorte();
            recorte.zerar();
            recorte.travar(travar);
        }
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo);
        GLES20.glViewport(0, 0, w, hh);
        // o quadro inteiro (sem o corte atual)
        if (cheio == null) {
            float[] q = {-1, -1, 0, 0, 1, -1, 1, 0, -1, 1, 0, 1, 1, 1, 1, 1};
            cheio = ByteBuffer.allocateDirect(q.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
            cheio.put(q).position(0);
        }
        FloatBuffer atual = vert;
        vert = cheio;
        desenharQuadro();
        vert = atual;
        leitura.clear();
        GLES20.glReadPixels(0, 0, w, hh, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, leitura);
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0);
        leitura.rewind();
        android.graphics.Bitmap bm = android.graphics.Bitmap.createBitmap(w, hh, android.graphics.Bitmap.Config.ARGB_8888);
        bm.copyPixelsFromBuffer(leitura);
        android.graphics.Bitmap b565 = bm.copy(android.graphics.Bitmap.Config.RGB_565, false);
        bm.recycle();
        recorte.medir(b565);
        b565.recycle();
        aplicarCorte((float) recorte.x() / w, (float) recorte.y() / hh);
    }

    /** Tamanho dos quadros que chegam pela entrada (quando quem desenha nela não decide sozinho, como uma tela virtual). */
    void tamanhoEntrada(int w, int hh) { tamanhoEntrada(w, hh, null); }

    /**
     * 2.0.16: muda o tamanho da entrada e só depois avisa (depois, no fio principal). Quem desenha na entrada (a tela
     * virtual do No Ar) deve mudar de tamanho só nessa hora: as duas mudanças ao mesmo tempo, em fios diferentes,
     * deixavam às vezes a tela virtual sem mandar mais quadros (a imagem congelava quando a resolução baixava).
     */
    void tamanhoEntrada(int w, int hh, Runnable depois) {
        medirDesde = System.currentTimeMillis() + 1500;
        if (w > 0 && hh > 0) h.post(() -> { entW = w; entH = hh; });
        // já aqui (e não só no fio do Projetor): quem desenha na entrada logo em seguida já pega o tamanho novo
        if (st != null && w > 0 && hh > 0) st.setDefaultBufferSize(w, hh);
        h.post(() -> {
            if (st != null && w > 0 && hh > 0) st.setDefaultBufferSize(w, hh);
            if (depois != null) principal.post(depois);
        });
    }

    /** Há quanto tempo (ms) não chega um quadro pela entrada. */
    long semQuadroHa() { return android.os.SystemClock.uptimeMillis() - ultimoQuadro; }
    /** Recomeça a conta (depois de religar quem desenha na entrada). */
    void zerarEspera() { ultimoQuadro = android.os.SystemClock.uptimeMillis(); }

    void adicionar(Surface s, int w, int hh) {
        h.post(() -> {
            Saida o = saidas.get(s);
            if (o == null) {
                o = new Saida();
                try { o.egl = EGL14.eglCreateWindowSurface(dpy, cfg, s, new int[]{EGL14.EGL_NONE}, 0); }
                catch (Exception e) { Log.w(TAG, "janela", e); return; }
                if (o.egl == null || o.egl == EGL14.EGL_NO_SURFACE) return;
                // sem esperar o "vsync" de cada tela: uma tela lenta não atrasa a outra
                if (EGL14.eglMakeCurrent(dpy, o.egl, o.egl, ctx)) EGL14.eglSwapInterval(dpy, 0);
                saidas.put(s, o);
            }
            o.w = w; o.h = hh;
            redesenhar();
        });
    }

    /** Tira uma tela e só volta quando ela não é mais usada (a janela vai ser destruída em seguida). */
    void remover(Surface s) {
        CountDownLatch fim = new CountDownLatch(1);
        h.post(() -> {
            Saida o = saidas.remove(s);
            if (o != null) {
                EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
                EGL14.eglDestroySurface(dpy, o.egl);
            }
            fim.countDown();
        });
        try { fim.await(2, TimeUnit.SECONDS); } catch (InterruptedException ignored) {}
    }

    void liberar() {
        h.post(() -> {
            suave = false;
            try { EGL14.eglMakeCurrent(dpy, pb, pb, ctx); liberarAnel(); } catch (Exception ignore) {}
            for (Saida o : saidas.values()) EGL14.eglDestroySurface(dpy, o.egl);
            saidas.clear();
            if (st != null) st.release();
            if (entrada != null) entrada.release();
            if (dpy != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(dpy, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT);
                if (pb != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(dpy, pb);
                EGL14.eglDestroyContext(dpy, ctx);
                EGL14.eglTerminate(dpy);
            }
            fio.quitSafely();
        });
    }

    @Override
    public void onFrameAvailable(SurfaceTexture s) {
        h.post(() -> {
            if (st == null) return;
            long t0 = System.nanoTime();
            if (!suave) ritmo.quadro();
            EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
            st.updateTexImage();
            ultimoQuadro = android.os.SystemClock.uptimeMillis();
            st.getTransformMatrix(mtx);
            temQuadro = true;
            long agora = System.currentTimeMillis();
            boolean travado = travar && recorte != null && recorte.decidido();
            if (medir && agora >= medirDesde && agora - ultimaMedida >= (travado ? 500 : 250)) {
                ultimaMedida = agora;
                try { medirQuadro(); } catch (Exception e) { Log.w(TAG, "faixas", e); }
            }
            if (suave) { try { guardarNoAnel(); } catch (Exception e) { Log.w(TAG, "anel", e); } return; }
            redesenhar();
            ritmo.duracao(System.nanoTime() - t0);
        });
    }

    private void redesenhar() {
        for (Saida o : saidas.values()) {
            if (!EGL14.eglMakeCurrent(dpy, o.egl, o.egl, ctx)) continue;
            GLES20.glViewport(0, 0, o.w, o.h);
            GLES20.glClearColor(0, 0, 0, 1);
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT);
            if ((suave ? mostrado >= 0 : temQuadro) && o.w > 0 && o.h > 0) {
                // o maior retângulo com a proporção do vídeo que cabe na tela, centralizado
                float a = aspecto * (1 - 2 * cx) / (1 - 2 * cy);
                int vw = o.w, vh = Math.round(o.w / a);
                if (vh > o.h) { vh = o.h; vw = Math.round(o.h * a); }
                GLES20.glViewport((o.w - vw) / 2, (o.h - vh) / 2, vw, vh);
                if (suave) desenhar(false, anelTex[mostrado]); else desenharQuadro();
            }
            EGL14.eglSwapBuffers(dpy, o.egl);
        }
    }

    private void desenharQuadro() { desenhar(true, 0); }

    /** Desenha a textura da entrada (oes) ou uma do anel (t2d) com os vértices atuais. */
    private void desenhar(boolean oes, int t2d) {
        int p = oes ? prog : prog2, ap = oes ? aPos : aPos2, at = oes ? aTex : aTex2;
        GLES20.glUseProgram(p);
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0);
        if (oes) GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, tex);
        else GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, t2d);
        GLES20.glUniformMatrix4fv(oes ? uMtx : uMtx2, 1, false, oes ? mtx : IDENT, 0);
        vert.position(0);
        GLES20.glVertexAttribPointer(ap, 2, GLES20.GL_FLOAT, false, 16, vert);
        GLES20.glEnableVertexAttribArray(ap);
        vert.position(2);
        GLES20.glVertexAttribPointer(at, 2, GLES20.GL_FLOAT, false, 16, vert);
        GLES20.glEnableVertexAttribArray(at);
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
    }

    private void iniciarEgl() {
        dpy = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY);
        int[] v = new int[2];
        EGL14.eglInitialize(dpy, v, 0, v, 1);
        int[] atr = {EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT | EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE};
        EGLConfig[] cs = new EGLConfig[1]; int[] n = new int[1];
        EGL14.eglChooseConfig(dpy, atr, 0, cs, 0, 1, n, 0);
        cfg = cs[0];
        ctx = EGL14.eglCreateContext(dpy, cfg, EGL14.EGL_NO_CONTEXT, new int[]{EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE}, 0);
        pb = EGL14.eglCreatePbufferSurface(dpy, cfg, new int[]{EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE}, 0);
        EGL14.eglMakeCurrent(dpy, pb, pb, ctx);

        prog = programa(
                "attribute vec4 aPos; attribute vec4 aTex; uniform mat4 uMtx; varying vec2 vTex;" +
                "void main(){ gl_Position = aPos; vTex = (uMtx * aTex).xy; }",
                "#extension GL_OES_EGL_image_external : require\n precision mediump float;" +
                "varying vec2 vTex; uniform samplerExternalOES sTex; void main(){ gl_FragColor = texture2D(sTex, vTex); }");
        aPos = GLES20.glGetAttribLocation(prog, "aPos");
        aTex = GLES20.glGetAttribLocation(prog, "aTex");
        uMtx = GLES20.glGetUniformLocation(prog, "uMtx");
        prog2 = programa(
                "attribute vec4 aPos; attribute vec4 aTex; uniform mat4 uMtx; varying vec2 vTex;" +
                "void main(){ gl_Position = aPos; vTex = (uMtx * aTex).xy; }",
                "precision mediump float; varying vec2 vTex; uniform sampler2D sTex; void main(){ gl_FragColor = texture2D(sTex, vTex); }");
        aPos2 = GLES20.glGetAttribLocation(prog2, "aPos");
        aTex2 = GLES20.glGetAttribLocation(prog2, "aTex");
        uMtx2 = GLES20.glGetUniformLocation(prog2, "uMtx");
        float[] q = {-1, -1, 0, 0, 1, -1, 1, 0, -1, 1, 0, 1, 1, 1, 1, 1};
        vert = ByteBuffer.allocateDirect(q.length * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        vert.put(q).position(0);

        int[] t = new int[1];
        GLES20.glGenTextures(1, t, 0);
        tex = t[0];
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, tex);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        st = new SurfaceTexture(tex);
        st.setOnFrameAvailableListener(this, h);
        entrada = new Surface(st);
    }

    private static int programa(String vs, String fs) {
        int p = GLES20.glCreateProgram();
        GLES20.glAttachShader(p, shader(GLES20.GL_VERTEX_SHADER, vs));
        GLES20.glAttachShader(p, shader(GLES20.GL_FRAGMENT_SHADER, fs));
        GLES20.glLinkProgram(p);
        return p;
    }

    private static int shader(int tipo, String src) {
        int s = GLES20.glCreateShader(tipo);
        GLES20.glShaderSource(s, src);
        GLES20.glCompileShader(s);
        int[] ok = new int[1];
        GLES20.glGetShaderiv(s, GLES20.GL_COMPILE_STATUS, ok, 0);
        if (ok[0] == 0) Log.e(TAG, "shader: " + GLES20.glGetShaderInfoLog(s));
        return s;
    }
}
