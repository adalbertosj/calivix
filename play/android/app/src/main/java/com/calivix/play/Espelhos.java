package com.calivix.play;

import android.content.Context;
import android.hardware.display.DisplayManager;
import android.view.Display;

/** Acha a tela dos monitores (saída HDMI da box) para o modo Moldura. */
final class Espelhos {
    private Espelhos() {}

    static Display acharMonitor(Context c) {
        DisplayManager dm = c.getSystemService(DisplayManager.class);
        for (Display d : dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)) {
            if (d.getDisplayId() != Display.DEFAULT_DISPLAY && (d.getFlags() & Display.FLAG_PRIVATE) == 0) return d;
        }
        return null;
    }
}
