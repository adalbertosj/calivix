package com.calivix.play;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.TextView;

/**
 * Botões sobre a imagem (players da biblioteca, No Ar e Na Mão), no desenho do app do iPhone/iPad e da web
 * (icones.js): pílula escura semitransparente com ícone e texto, ou só o ícone num círculo.
 */
final class Icones {
    private Icones() {}

    private static int dp(Context c, float v) {
        return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, c.getResources().getDisplayMetrics()));
    }

    /** Pílula com ícone e texto (texto vazio ou null: só o ícone, num círculo). */
    static TextView pilula(Context c, int icone, String texto) {
        TextView v = new TextView(c);
        v.setTextColor(Color.WHITE);
        v.setTextSize(15);
        v.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        v.setSingleLine(true);
        v.setGravity(Gravity.CENTER);
        v.setBackgroundResource(R.drawable.pilula);
        v.setMinHeight(dp(c, 42));
        v.setFocusable(true);
        rotular(v, icone, texto);
        return v;
    }

    /** Troca o ícone e o texto de uma pílula que já está na tela. */
    static void rotular(TextView v, int icone, String texto) {
        Context c = v.getContext();
        boolean soIcone = texto == null || texto.isEmpty();
        v.setText(soIcone ? "" : texto);
        v.setMinWidth(Math.max(v.getMinWidth(), dp(c, 42)));
        if (soIcone) v.setPadding(dp(c, 11), dp(c, 9), dp(c, 11), dp(c, 9));
        else v.setPadding(dp(c, 14), dp(c, 9), dp(c, 16), dp(c, 9));
        Drawable d = icone != 0 ? c.getDrawable(icone) : null;
        if (d != null) { int s = dp(c, 18); d.setBounds(0, 0, s, s); }
        v.setCompoundDrawables(d, null, null, null);
        v.setCompoundDrawablePadding(soIcone ? 0 : dp(c, 8));
    }
}
