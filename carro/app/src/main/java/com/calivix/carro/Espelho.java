package com.calivix.carro;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.SurfaceTexture;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.Display;
import android.view.Surface;
import android.view.TextureView;
import android.view.WindowManager;
import android.widget.FrameLayout;

import java.nio.ByteBuffer;

/**
 * Espelho do vídeo nos monitores (saída HDMI, a "tela 2" do Android).
 * Copia a tela do Haval (sem mexer na resolução dela) e, quando um vídeo está tocando, mostra nos monitores só a área
 * do vídeo, ampliada para a tela inteira (1920x1080). Fora disso, mostra a tela do Haval inteira, como a box fazia.
 * Apps com proteção contra cópia (Netflix, Prime Video...) aparecem pretos: o Android não deixa copiá-los.
 */
public class Espelho extends Service implements TextureView.SurfaceTextureListener {
    private static final String TAG = "CarroEspelho";
    static final String RESULTADO = "resultado", DADOS = "dados", PARAR = "com.calivix.carro.ESPELHO_PARAR";
    private static final int NOTIF = 42;
    private static final int BARRA = 104;         // barra do sistema à esquerda da tela do Haval (fica fora da análise)
    private static final int ESCALA = 8;          // a análise olha uma cópia 8x menor
    static volatile boolean rodando;
    /** Apps com proteção contra cópia: enquanto tocam, os monitores voltam ao espelhamento oficial da box (que eles autorizam). */
    static final java.util.Set<String> PROTEGIDOS = new java.util.HashSet<>(java.util.Arrays.asList(
            "com.netflix.mediaclient", "com.amazon.avod.thirdpartyclient", "com.globo.globotv", "com.wbd.stream",
            "com.disney.disneyplus", "br.com.netcombo.now", "com.apple.atve.androidtv.appletv", "com.cbs.ca",
            "com.hbo.hbonow", "com.paramountplus.android", "com.star.plus", "com.mubi", "tv.pluto.android"));
    private volatile boolean modoSistema; // true: janela tirada, a box espelha sozinha
    private int escuros;
    private android.graphics.Bitmap amostra;

    private final Handler h = new Handler(Looper.getMainLooper());
    private HandlerThread fio;
    private Handler hAnalise;
    private MediaProjection projecao;
    private VirtualDisplay vdTela;
    private DisplayManager dm;
    private Display hdmi;
    private WindowManager wmHdmi;
    private FrameLayout janela;
    private TextureView tela;
    private Surface superficie;
    private int bw, bh, dpi;
    private final Rect recorte = new Rect(), candidato = new Rect();
    private int confirmacoes;
    private MediaSessionManager msm;
    private ComponentName ouvinte;

    private final DisplayManager.DisplayListener aoMudarTelas = new DisplayManager.DisplayListener() {
        @Override public void onDisplayAdded(int id) { if (hdmi == null && !modoSistema) montarJanela(); }
        @Override public void onDisplayRemoved(int id) { if (hdmi != null && hdmi.getDisplayId() == id) tirarJanela(); }
        @Override public void onDisplayChanged(int id) {}
    };

    static Display acharHdmi(Context c) {
        DisplayManager dm = c.getSystemService(DisplayManager.class);
        for (Display d : dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION))
            if (d.getDisplayId() != Display.DEFAULT_DISPLAY && d.isValid()) return d;
        return null;
    }

    @Override public IBinder onBind(Intent i) { return null; }

    @Override
    public int onStartCommand(Intent i, int flags, int id) {
        if (i != null && PARAR.equals(i.getAction())) { parar(); return START_NOT_STICKY; }
        primeiroPlano();
        if (i == null || !i.hasExtra(DADOS)) { if (projecao == null) stopSelf(); return START_NOT_STICKY; }
        if (projecao != null) return START_NOT_STICKY;
        try {
            MediaProjectionManager mpm = getSystemService(MediaProjectionManager.class);
            projecao = mpm.getMediaProjection(i.getIntExtra(RESULTADO, 0), i.getParcelableExtra(DADOS));
        } catch (Exception e) { Log.w(TAG, "projeção", e); }
        if (projecao == null) { parar(); return START_NOT_STICKY; }
        projecao.registerCallback(new MediaProjection.Callback() { @Override public void onStop() { h.post(Espelho.this::parar); } }, h);
        rodando = true;
        msm = getSystemService(MediaSessionManager.class);
        ouvinte = new ComponentName(this, Ouvinte.class);
        DisplayMetrics m = new DisplayMetrics();
        getSystemService(DisplayManager.class).getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(m);
        bw = m.widthPixels; bh = m.heightPixels; dpi = m.densityDpi;
        recorte.set(0, 0, bw, bh);
        fio = new HandlerThread(TAG); fio.start();
        hAnalise = new Handler(fio.getLooper());
        iniciarAnalise();
        dm = getSystemService(DisplayManager.class);
        dm.registerDisplayListener(aoMudarTelas, h);
        montarJanela();
        return START_NOT_STICKY;
    }

    private void primeiroPlano() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("espelho", "Espelho dos monitores", NotificationManager.IMPORTANCE_MIN));
        Notification n = new Notification.Builder(this, "espelho")
                .setSmallIcon(R.drawable.ic_launcher_frente)
                .setContentTitle("Espelho dos monitores ligado")
                .setContentText("Vídeos aparecem em tela cheia na saída HDMI")
                .setOngoing(true).build();
        startForeground(NOTIF, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
    }

    // ---------- janela nos monitores ----------

    private void montarJanela() {
        if (projecao == null || janela != null) return;
        hdmi = acharHdmi(this);
        if (hdmi == null) return; // espera os monitores serem ligados
        try {
            Context wc = createDisplayContext(hdmi).createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null);
            wmHdmi = wc.getSystemService(WindowManager.class);
            janela = new FrameLayout(wc);
            janela.setBackgroundColor(Color.BLACK);
            tela = new TextureView(wc);
            tela.setSurfaceTextureListener(this);
            janela.addView(tela, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
            WindowManager.LayoutParams lp = new WindowManager.LayoutParams(
                    WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT,
                    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
                            | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_FULLSCREEN
                            | WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
                    PixelFormat.OPAQUE);
            lp.setTitle("Calivix espelho");
            lp.preferredDisplayModeId = modo1080(hdmi); // monitores em 1920x1080 enquanto o espelho estiver ligado
            wmHdmi.addView(janela, lp);
        } catch (Exception e) {
            Log.w(TAG, "janela HDMI", e);
            janela = null; hdmi = null;
        }
    }

    private static int modo1080(Display d) {
        int melhor = 0; float hz = 0;
        for (Display.Mode m : d.getSupportedModes()) {
            if (m.getPhysicalWidth() == 1920 && m.getPhysicalHeight() == 1080 && m.getRefreshRate() > hz && m.getRefreshRate() < 61) { melhor = m.getModeId(); hz = m.getRefreshRate(); }
        }
        return melhor;
    }

    private void tirarJanela() {
        if (vdTela != null) { vdTela.release(); vdTela = null; }
        if (superficie != null) { superficie.release(); superficie = null; }
        if (janela != null && wmHdmi != null) { try { wmHdmi.removeViewImmediate(janela); } catch (Exception ignored) {} }
        janela = null; tela = null; hdmi = null; wmHdmi = null;
    }

    @Override
    public void onSurfaceTextureAvailable(SurfaceTexture st, int w, int hh) {
        st.setDefaultBufferSize(bw, bh);
        superficie = new Surface(st);
        try {
            vdTela = projecao.createVirtualDisplay("calivix-espelho", bw, bh, dpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, superficie, null, h);
        } catch (Exception e) { Log.w(TAG, "espelho", e); }
        aplicarRecorte();
    }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture st, int w, int hh) { aplicarRecorte(); }
    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture st) {
        if (vdTela != null) { vdTela.release(); vdTela = null; }
        if (superficie != null) { superficie.release(); superficie = null; }
        return true;
    }
    @Override public void onSurfaceTextureUpdated(SurfaceTexture st) {}

    /** Mostra o recorte (área do vídeo, ou a tela inteira) centralizado e o maior possível, sem distorcer. */
    private void aplicarRecorte() {
        if (tela == null) return;
        float w = tela.getWidth(), hh = tela.getHeight();
        if (w <= 0 || hh <= 0 || recorte.width() <= 0 || recorte.height() <= 0) return;
        // encaixe proporcional no tamanho real da janela HDMI (o monitor não estica a imagem; esticar aqui distorcia)
        float W = w, H = hh, fx = 1f, fy = 1f;
        float s = Math.min(W / recorte.width(), H / recorte.height());
        float dx = (W - recorte.width() * s) / 2f, dy = (H - recorte.height() * s) / 2f;
        // o recorte é feito pela própria view (escala e posição), sem mexer na matriz da TextureView:
        // assim a leitura dos quadros sempre vê a tela inteira e nada pisca
        tela.setPivotX(0); tela.setPivotY(0);
        tela.setScaleX(bw * s * fx / w); tela.setScaleY(bh * s * fy / hh);
        tela.setTranslationX((dx - recorte.left * s) * fx); tela.setTranslationY((dy - recorte.top * s) * fy);
    }

    // ---------- achar a área do vídeo ----------

    private final Runnable passo = new Runnable() {
        @Override public void run() {
            try {
                if (tela != null && tela.isAvailable()) {
                    int aw = Math.max(16, bw / ESCALA), ah = Math.max(9, bh / ESCALA);
                    if (amostra == null) amostra = android.graphics.Bitmap.createBitmap(aw, ah, android.graphics.Bitmap.Config.ARGB_8888);
                    tela.getBitmap(amostra); // quadro inteiro (o recorte está na view, não na matriz)
                    final android.graphics.Bitmap b = amostra.copy(android.graphics.Bitmap.Config.ARGB_8888, false);
                    hAnalise.post(() -> { try { analisarBitmap(b); } catch (Exception e) { Log.w(TAG, "análise", e); } });
                } else if (modoSistema) {
                    hAnalise.post(() -> analisarBitmap(null));
                }
            } catch (Exception e) { Log.w(TAG, "amostra", e); }
            h.postDelayed(this, 800);
        }
    };

    private void iniciarAnalise() {
        h.postDelayed(passo, 1500);
    }

    /** Pacote do app que está tocando (null: nada tocando). */
    private String quemToca() {
        try {
            for (MediaController c : msm.getActiveSessions(ouvinte)) {
                PlaybackState s = c.getPlaybackState();
                if (s != null && s.getState() == PlaybackState.STATE_PLAYING) return c.getPackageName();
            }
        } catch (Exception e) { Log.w(TAG, "sessões", e); }
        return null;
    }

    private void modoDoSistema(boolean sim) {
        if (modoSistema == sim) return;
        modoSistema = sim;
        h.post(() -> {
            if (sim) tirarJanela(); else montarJanela();
            Log.i(TAG, sim ? "app protegido: espelhamento da box" : "de volta ao vídeo em tela cheia");
        });
    }

    private void analisarBitmap(android.graphics.Bitmap bmp) {
        int w = bmp != null ? bmp.getWidth() : 1, hh = bmp != null ? bmp.getHeight() : 1;
        int x0 = Math.min(w - 1, (BARRA + ESCALA - 1) / ESCALA);
        // coluna/linha "de faixa": quase toda da mesma cor escura (preto ou o cinza escuro do YouTube).
        // Um logo pequeno num canto não conta: precisa de pelo menos 25% dos pixels diferentes da faixa.
        boolean[] cc = new boolean[w], cl = new boolean[hh];
        if (bmp != null) {
            int[] px = new int[w * hh];
            bmp.getPixels(px, 0, w, 0, 0, w, hh);
            bmp.recycle();
            int[] lum = new int[w * hh];
            for (int i = 0; i < px.length; i++) { int c = px[i]; lum[i] = (((c >> 16) & 0xFF) * 3 + ((c >> 8) & 0xFF) * 6 + (c & 0xFF)) / 10; }
            for (int x = x0; x < w; x++) {
                int[] v = new int[hh];
                for (int y = 0; y < hh; y++) v[y] = lum[y * w + x];
                cc[x] = !faixa(v);
            }
            for (int y = 0; y < hh; y++) {
                int[] v = new int[w - x0];
                for (int x = x0; x < w; x++) v[x - x0] = lum[y * w + x];
                cl[y] = !faixa(v);
            }
        }
        String pkg = quemToca();
        boolean toca = pkg != null;
        int esq = -1, dir = -1, cima = -1, baixo = -1;
        // bordas do conteúdo: primeira/última coluna (linha) com conteúdo seguida de mais duas com conteúdo
        for (int x = x0; x + 2 < w; x++) if (cc[x] && cc[x + 1] && cc[x + 2]) { esq = x; break; }
        for (int x = w - 1; x - 2 >= x0; x--) if (cc[x] && cc[x - 1] && cc[x - 2]) { dir = x; break; }
        for (int y = 0; y + 2 < hh; y++) if (cl[y] && cl[y + 1] && cl[y + 2]) { cima = y; break; }
        for (int y = hh - 1; y - 2 >= 0; y--) if (cl[y] && cl[y - 1] && cl[y - 2]) { baixo = y; break; }
        if (esq < 0 || dir < esq || cima < 0 || baixo < cima) { esq = dir = cima = baixo = -1; }
        // Netflix e afins: a cópia sai preta, então deixa a box espelhar sozinha (com faixas, mas com imagem).
        // Outro app tocando com a cópia toda preta por ~4 s também é tratado como protegido (exceto o YouTube).
        if (toca && esq < 0 && !Prefs.YOUTUBE.equals(pkg)) escuros++; else if (esq >= 0) escuros = 0;
        if (!toca) escuros = 0;
        boolean protegido = toca && (PROTEGIDOS.contains(pkg) || escuros >= 6);
        modoDoSistema(protegido);
        if (protegido) return;
        Rect novo = new Rect(0, 0, bw, bh); // padrão: tela inteira
        boolean temVideo = false;
        if (esq >= 0 && cima >= 0 && toca && !Inicio.naFrente) {
            Rect r = new Rect(esq * bw / w, cima * bh / hh, Math.min(bw, (dir + 1) * bw / w), Math.min(bh, (baixo + 1) * bh / hh));
            // vídeo em tela cheia fica centrado: numa cena escura uma borda some na faixa, então vale o lado que mostra mais
            float meio = (r.left + r.right) / 2f, c = bw / 2f;
            int meia = Math.round(Math.max(c - r.left, r.right - c));
            float asp0 = (2f * meia) / Math.max(1, r.height());
            if (r.height() > bh * 0.9f || asp0 > 1.6f) r.set(r.left, 0, r.right, bh); // vídeo largo ocupa a altura toda
            r.set(Math.max(0, Math.round(c) - meia), r.top, Math.min(bw, Math.round(c) + meia), r.bottom);
            float asp = r.width() / (float) Math.max(1, r.height());
            // vídeo de verdade: formato de tela (4:3 a 2,4:1), mais estreito que a tela do Haval, quase toda a altura e centrado
            if (asp > 1.3f && asp < 2.4f && r.width() < bw * 0.86f && r.height() > bh * 0.5f && Math.abs(meio - c) < bw * 0.12f) {
                // a amostra é de 8 em 8 pixels: num vídeo 16:9 usa a largura exata pela altura, para não perder nada das laterais
                if (Math.abs(asp - 16f / 9f) < 0.1f) {
                    int lw = Math.min(bw, Math.round(r.height() * 16f / 9f));
                    r.set(Math.max(0, Math.round(c) - lw / 2), r.top, Math.min(bw, Math.round(c) - lw / 2 + lw), r.bottom);
                }
                novo = r; temVideo = true; }
        } else if (esq < 0 && toca && recorte.width() < bw) {
            return; // cena toda escura: mantém o recorte atual
        }
        // estabiliza: só troca depois de ver o mesmo resultado duas vezes seguidas
        if (perto(novo, candidato)) confirmacoes++; else { candidato.set(novo); confirmacoes = 1; }
        // saindo do vídeo com ele ainda tocando (cena escura, legenda...): pede mais confirmações
        // e diminuir o recorte de um vídeo que continua tocando (cena escura) só se durar ~12 s: aumentar é rápido
        boolean emVideo = recorte.width() < bw;
        boolean diminui = temVideo && emVideo && novo.width() < recorte.width() - bw / 40;
        int precisa = (!temVideo && toca && emVideo) ? 8 : diminui ? 15 : 2;
        if (confirmacoes >= precisa && !perto(novo, recorte)) {
            final Rect fim = new Rect(novo);
            final boolean v = temVideo;
            h.post(() -> { recorte.set(fim); aplicarRecorte(); Log.i(TAG, (v ? "vídeo " : "tela inteira ") + fim); });
        }
    }

    /** Faixa: escura (mediana abaixo de ~60) e uniforme (menos de 25% dos pixels longe da mediana). */
    private static boolean faixa(int[] v) {
        int[] o = v.clone();
        java.util.Arrays.sort(o);
        int med = o[o.length / 2];
        if (med > 60) return false;
        int fora = 0;
        for (int x : v) if (Math.abs(x - med) > 22) fora++;
        return fora * 4 < v.length;
    }

    private boolean perto(Rect a, Rect b) {
        int tol = bw / 40;
        return Math.abs(a.left - b.left) <= tol && Math.abs(a.right - b.right) <= tol && Math.abs(a.top - b.top) <= tol && Math.abs(a.bottom - b.bottom) <= tol;
    }

    // ---------- fim ----------

    private void parar() {
        rodando = false;
        tirarJanela();
        if (dm != null) dm.unregisterDisplayListener(aoMudarTelas);
        if (projecao != null) { MediaProjection p = projecao; projecao = null; try { p.stop(); } catch (Exception ignored) {} }
        h.removeCallbacks(passo);
        if (fio != null) { fio.quitSafely(); fio = null; }
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override public void onDestroy() { if (rodando) parar(); super.onDestroy(); }
}
