package com.calivix.carro;

import android.content.Context;
import android.util.AttributeSet;
import android.view.View;
import android.view.ViewGroup;

/**
 * As telas são desenhadas em px do painel do carro (1792x700, a área ao lado da barra do sistema).
 * Este contêiner mede o filho nesse tamanho e o escala para a janela real, então o mesmo desenho serve
 * se a janela tiver outro tamanho (outra box, outro carro, saída HDMI espelhada).
 */
public class Escala extends ViewGroup {
    static final int W = 1792, H = 700;

    public Escala(Context c) { super(c); }
    public Escala(Context c, AttributeSet a) { super(c, a); }

    /**
     * Altura do desenho para a janela: 700 na tela larga do Haval; numa janela mais alta (box inteira em 16:9)
     * o desenho continua com 1792 de largura e ganha altura, para ocupar a tela toda em vez de ficar pequeno no meio.
     */
    static int altura(int w, int h) {
        if (w <= 0 || h <= 0) return H;
        float ideal = W * (float) h / w;
        return ideal > H * 1.08f ? Math.round(ideal) : H;
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        int hh = altura(MeasureSpec.getSize(wSpec), MeasureSpec.getSize(hSpec));
        for (int i = 0; i < getChildCount(); i++) {
            getChildAt(i).measure(MeasureSpec.makeMeasureSpec(W, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(hh, MeasureSpec.EXACTLY));
        }
        setMeasuredDimension(MeasureSpec.getSize(wSpec), MeasureSpec.getSize(hSpec));
    }

    @Override
    protected void onLayout(boolean changed, int l, int t, int r, int b) {
        float w = r - l, h = b - t;
        int hh = altura(r - l, b - t);
        float s = Math.min(w / W, h / hh);
        for (int i = 0; i < getChildCount(); i++) {
            View v = getChildAt(i);
            v.layout(0, 0, W, hh);
            v.setPivotX(0);
            v.setPivotY(0);
            v.setScaleX(s);
            v.setScaleY(s);
            v.setTranslationX((w - W * s) / 2);
            v.setTranslationY((h - hh * s) / 2);
        }
    }

    @Override
    public LayoutParams generateLayoutParams(AttributeSet attrs) { return new MarginLayoutParams(getContext(), attrs); }
    @Override
    protected LayoutParams generateDefaultLayoutParams() { return new MarginLayoutParams(W, H); }
}
