package com.calivix.play;

import android.graphics.Bitmap;
import android.opengl.EGL14;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;
import android.opengl.GLES20;
import android.opengl.GLUtils;
import android.util.Log;
import android.view.Surface;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;

/**
 * Desenha os quadros da placa de captura com OpenGL em até duas telas (a da box e a dos monitores):
 * cada quadro é enviado UMA vez para a mesma textura (só os pixels são trocados) e desenhado em cada tela,
 * recortado (sem as faixas pretas da fonte) e do maior tamanho que couber na proporção certa.
 * Tudo roda num fio só, o do laço de desenho do Ao vivo.
 */
final class TelaGl {
    private static final String TAG = "PlayTelaGl";
    static final int TELAS = 2;

    private EGLDisplay dpy = EGL14.EGL_NO_DISPLAY;
    private EGLContext ctx = EGL14.EGL_NO_CONTEXT;
    private EGLConfig cfg;
    private EGLSurface pb = EGL14.EGL_NO_SURFACE;
    private final EGLSurface[] sup = new EGLSurface[TELAS];
    private final Surface[] janela = new Surface[TELAS];
    private int prog, tex = -1, aPos, aTex, texW, texH;
    private FloatBuffer vert;

    boolean iniciar() {
        dpy = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY);
        int[] v = new int[2];
        if (!EGL14.eglInitialize(dpy, v, 0, v, 1)) return false;
        int[] at = { EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT | EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE };
        EGLConfig[] cfgs = new EGLConfig[1];
        int[] n = new int[1];
        EGL14.eglChooseConfig(dpy, at, 0, cfgs, 0, 1, n, 0);
        if (n[0] == 0) return false;
        cfg = cfgs[0];
        ctx = EGL14.eglCreateContext(dpy, cfg, EGL14.EGL_NO_CONTEXT, new int[] { EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE }, 0);
        pb = EGL14.eglCreatePbufferSurface(dpy, cfg, new int[] { EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE }, 0);
        if (!EGL14.eglMakeCurrent(dpy, pb, pb, ctx)) return false;
        String vs = "attribute vec2 p; attribute vec2 t; varying vec2 v; void main(){ gl_Position=vec4(p,0.0,1.0); v=t; }";
        String fs = "precision mediump float; varying vec2 v; uniform sampler2D s; void main(){ gl_FragColor=texture2D(s,v); }";
        prog = GLES20.glCreateProgram();
        GLES20.glAttachShader(prog, shader(GLES20.GL_VERTEX_SHADER, vs));
        GLES20.glAttachShader(prog, shader(GLES20.GL_FRAGMENT_SHADER, fs));
        GLES20.glLinkProgram(prog);
        aPos = GLES20.glGetAttribLocation(prog, "p");
        aTex = GLES20.glGetAttribLocation(prog, "t");
        vert = ByteBuffer.allocateDirect(16 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        int[] t = new int[1];
        GLES20.glGenTextures(1, t, 0);
        tex = t[0];
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE);
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE);
        texW = texH = 0;
        return true;
    }

    private static int shader(int tipo, String src) {
        int s = GLES20.glCreateShader(tipo);
        GLES20.glShaderSource(s, src);
        GLES20.glCompileShader(s);
        return s;
    }

    /** Põe (ou troca, ou tira com null) a janela de uma das telas. */
    void tela(int i, Surface s) {
        if (janela[i] == s && (s == null || sup[i] != null)) return;
        if (sup[i] != null) {
            EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
            EGL14.eglDestroySurface(dpy, sup[i]);
            sup[i] = null;
        }
        janela[i] = s;
        if (s == null || !s.isValid()) return;
        try {
            EGLSurface e = EGL14.eglCreateWindowSurface(dpy, cfg, s, new int[] { EGL14.EGL_NONE }, 0);
            if (e == null || e == EGL14.EGL_NO_SURFACE) return;
            sup[i] = e;
            // sem esperar o "vsync" de cada tela: uma tela lenta não atrasa a outra, e menos atraso
            if (EGL14.eglMakeCurrent(dpy, e, e, ctx)) EGL14.eglSwapInterval(dpy, 0);
        } catch (Exception ex) { Log.w(TAG, "janela " + i, ex); }
    }

    boolean temTela(int i) { return sup[i] != null; }

    /** Manda o quadro para a textura (uma vez para todas as telas). */
    void enviar(Bitmap bm) {
        EGL14.eglMakeCurrent(dpy, pb, pb, ctx);
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex);
        if (bm.getWidth() != texW || bm.getHeight() != texH) {
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bm, 0);
            texW = bm.getWidth(); texH = bm.getHeight();
        } else GLUtils.texSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, bm);
    }

    /**
     * Desenha numa tela a parte (x, y, w, h, em pixels do quadro) do último quadro enviado,
     * centralizada e do maior tamanho que couber, sem distorcer.
     */
    void desenhar(int i, int telaW, int telaH, int x, int y, int w, int h) {
        EGLSurface e = sup[i];
        if (e == null || texW == 0 || telaW <= 0 || telaH <= 0 || w <= 0 || h <= 0) return;
        if (!EGL14.eglMakeCurrent(dpy, e, e, ctx)) return;
        GLES20.glViewport(0, 0, telaW, telaH);
        GLES20.glClearColor(0, 0, 0, 1);
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT);
        float esc = Math.min((float) telaW / w, (float) telaH / h);
        float sx = w * esc / telaW, sy = h * esc / telaH;
        float u0 = (float) x / texW, u1 = (float) (x + w) / texW, v0 = (float) y / texH, v1 = (float) (y + h) / texH;
        vert.clear();
        vert.put(new float[] { -sx, -sy, u0, v1, sx, -sy, u1, v1, -sx, sy, u0, v0, sx, sy, u1, v0 }).position(0);
        GLES20.glUseProgram(prog);
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, tex);
        vert.position(0);
        GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 16, vert);
        GLES20.glEnableVertexAttribArray(aPos);
        vert.position(2);
        GLES20.glVertexAttribPointer(aTex, 2, GLES20.GL_FLOAT, false, 16, vert);
        GLES20.glEnableVertexAttribArray(aTex);
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4);
        if (!EGL14.eglSwapBuffers(dpy, e)) Log.w(TAG, "swap " + i + ": " + EGL14.eglGetError());
    }

    void encerrar() {
        if (dpy == EGL14.EGL_NO_DISPLAY) return;
        EGL14.eglMakeCurrent(dpy, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT);
        for (int i = 0; i < TELAS; i++) { if (sup[i] != null) EGL14.eglDestroySurface(dpy, sup[i]); sup[i] = null; janela[i] = null; }
        if (pb != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(dpy, pb);
        if (ctx != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(dpy, ctx);
        EGL14.eglTerminate(dpy);
        dpy = EGL14.EGL_NO_DISPLAY; ctx = EGL14.EGL_NO_CONTEXT; pb = EGL14.EGL_NO_SURFACE;
    }
}
