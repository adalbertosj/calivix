package com.calivix.carro;

import android.content.Context;
import android.os.Build;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.Display;
import android.hardware.display.DisplayManager;

import org.lsposed.hiddenapibypass.HiddenApiBypass;

/**
 * Modo "Box inteira em 16:9" dos monitores: com os monitores ligados, a tela da box passa a ser desenhada em
 * 1920x1080 (o mesmo que o "wm size" do ADB). O Android centraliza esse 16:9 na tela do Haval (faixas nas
 * laterais, o toque acompanha) e o espelho do próprio sistema leva a imagem inteira, sem ampliação, aos monitores.
 * Sem os monitores, a tela volta ao tamanho do Haval. Precisa de WRITE_SECURE_SETTINGS (o Calivix concede).
 * Só desfaz o que ele mesmo fez (guarda nas preferências), para não apagar ajuste de outra origem.
 */
final class Tela169 {
    private static final String TAG = "CarroTela169";
    static final int W = 1920, H = 1080;

    private Tela169() {}

    /** Põe a tela no tamanho certo para o modo e os monitores de agora. Diz se mudou o tamanho. */
    static boolean conferir(Context c) {
        boolean quer = Prefs.NATIVO.equals(Prefs.monitores(c)) && Espelho.acharHdmi(c) != null;
        Display d = c.getSystemService(DisplayManager.class).getDisplay(Display.DEFAULT_DISPLAY);
        if (d == null) return false;
        android.graphics.Point real = new android.graphics.Point();
        d.getRealSize(real);
        boolean em169 = real.x == W && real.y == H;
        if (quer && !em169) { aplicar(c, d); return true; }
        if (!quer && em169 && Prefs.aplicouNativo(c)) { limpar(c); return true; }
        if (!quer && !em169 && Prefs.aplicouNativo(c)) Prefs.aplicouNativo(c, false);
        return false;
    }

    /** O usuário do próprio app (pedir pelo "usuário atual" exige permissão de sistema). */
    private static int usuario() { return android.os.Process.myUid() / 100000; }

    private static Object wm() throws Exception {
        if (Build.VERSION.SDK_INT >= 28) HiddenApiBypass.addHiddenApiExemptions("Landroid/view/IWindowManager;", "Landroid/view/WindowManagerGlobal;");
        return Class.forName("android.view.WindowManagerGlobal").getMethod("getWindowManagerService").invoke(null);
    }

    private static void aplicar(Context c, Display d) {
        if (!Depuracao.podeLigar(c)) return;
        try {
            int alturaFisica = d.getMode().getPhysicalHeight();
            // mesma densidade aparente de hoje na tela do Haval: a letra continua do mesmo tamanho
            int dens = Math.round(DisplayMetrics.DENSITY_DEVICE_STABLE * (float) H / Math.max(1, alturaFisica));
            Object wm = wm();
            Prefs.aplicouNativo(c, true); // antes: se algo falhar no meio, ainda dá para desfazer
            wm.getClass().getMethod("setForcedDisplaySize", int.class, int.class, int.class).invoke(wm, 0, W, H);
            wm.getClass().getMethod("setForcedDisplayDensityForUser", int.class, int.class, int.class).invoke(wm, 0, dens, usuario());
            Log.i(TAG, "tela em " + W + "x" + H + " " + dens + "dpi");
        } catch (Throwable e) {
            Log.w(TAG, "não mudei a tela para 16:9", e);
        }
    }

    static void limpar(Context c) {
        if (!Prefs.aplicouNativo(c)) return;
        try {
            Object wm = wm();
            wm.getClass().getMethod("clearForcedDisplaySize", int.class).invoke(wm, 0);
            wm.getClass().getMethod("clearForcedDisplayDensityForUser", int.class, int.class).invoke(wm, 0, usuario());
            Prefs.aplicouNativo(c, false);
            Log.i(TAG, "tela de volta ao tamanho do Haval");
        } catch (Throwable e) {
            Log.w(TAG, "não desfiz o 16:9", e);
        }
    }
}
