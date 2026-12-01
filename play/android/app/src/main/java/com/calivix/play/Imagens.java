package com.calivix.play;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;
import android.widget.ImageView;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Miniaturas dos vídeos: baixa em segundo plano e guarda na memória. */
final class Imagens {
    private static final LruCache<String, Bitmap> CACHE = new LruCache<String, Bitmap>(24 * 1024 * 1024) {
        @Override protected int sizeOf(String k, Bitmap b) { return b.getByteCount(); }
    };
    private static final ExecutorService FILA = Executors.newFixedThreadPool(4);
    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private Imagens() {}

    static void carregar(ImageView v, String url) {
        v.setTag(url);
        Bitmap b = CACHE.get(url);
        if (b != null) { v.setImageBitmap(b); return; }
        v.setImageDrawable(null);
        FILA.execute(() -> {
            Bitmap bmp = null;
            try {
                HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
                h.setConnectTimeout(8000); h.setReadTimeout(15000);
                if (h.getResponseCode() == 200) try (InputStream in = h.getInputStream()) { bmp = BitmapFactory.decodeStream(in); }
            } catch (Exception ignored) {}
            if (bmp == null) return;
            CACHE.put(url, bmp);
            final Bitmap fim = bmp;
            MAIN.post(() -> { if (url.equals(v.getTag())) v.setImageBitmap(fim); });
        });
    }
}
