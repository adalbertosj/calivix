package com.calivix.play;

import android.app.Activity;
import android.app.PictureInPictureParams;
import android.content.pm.PackageManager;
import android.util.Rational;
import android.view.View;

/**
 * Reprodução em miniatura (picture-in-picture), como no YouTube: o vídeo vai para uma janelinha num canto da tela
 * e continua tocando enquanto você usa outros apps. Entra pelo botão "Miniatura" ou sozinha ao apertar Home com o
 * vídeo tocando. Usada pelo Player (seus vídeos), pelo AoVivo (Na Mão) e pelo NoAr.
 * Só aparece se o Android da box tiver a miniatura (algumas boxes de TV vêm sem).
 */
final class Miniatura {
    private Miniatura() {}

    static boolean pode(Activity a) {
        return a.getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE);
    }

    /** O botão só aparece onde a miniatura existe. */
    static void botao(Activity a, View b) {
        if (!pode(a)) b.setVisibility(View.GONE);
    }

    /** Entra na miniatura com a proporção da imagem (w×h; 0 = 16:9). Devolve se conseguiu. */
    static boolean entrar(Activity a, int w, int h) {
        if (!pode(a) || a.isInPictureInPictureMode()) return false;
        if (w <= 0 || h <= 0) { w = 16; h = 9; }
        // o Android só aceita proporções entre 1:2,39 e 2,39:1
        double r = (double) w / h;
        if (r > 2.39) { w = 239; h = 100; } else if (r < 1 / 2.39) { w = 100; h = 239; }
        try {
            return a.enterPictureInPictureMode(new PictureInPictureParams.Builder().setAspectRatio(new Rational(w, h)).build());
        } catch (Exception e) {
            return false;
        }
    }
}
