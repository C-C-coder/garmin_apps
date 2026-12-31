package at.ccc.regenwarner;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.Handler;
import android.os.Looper;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Kartenkacheln von OpenStreetMap, 7 Tage zwischengespeichert. */
class MapTiles {
    static final String AGENT = "Regenwarner/1.0 (+https://github.com/C-C-coder/garmin_apps)";

    private final File folder;
    private final Runnable redraw;
    private final ExecutorService worker = Executors.newFixedThreadPool(2);
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, Bitmap> memory = new HashMap<>();
    private final Set<String> pending = new HashSet<>();

    MapTiles(File cache, Runnable redraw) {
        folder = new File(cache, "tiles");
        folder.mkdirs();
        this.redraw = redraw;
    }

    /** Zeichnet die Karte um (lat, lon) mittig auf (cx, cy) bis zum Radius in Pixeln. */
    void draw(Canvas canvas, double lat, double lon, double pixelsPerKm, float cx, float cy, float radius, Paint paint) {
        double metersPerPixel = 1000 / pixelsPerKm;
        double world = 156543.03 * Math.cos(Math.toRadians(lat));
        int zoom = (int) Math.max(5, Math.min(14, Math.round(Math.log(world / metersPerPixel) / Math.log(2))));
        double size = 256 * (world / (1 << zoom)) / metersPerPixel;   // Kachelbreite am Schirm
        double n = 1 << zoom;
        double x = (lon + 180) / 360 * n;
        double rad = Math.toRadians(lat);
        double y = (1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2 * n;
        int reach = (int) Math.ceil(radius / size);
        for (int tx = (int) x - reach; tx <= (int) x + reach; tx++) {
            for (int ty = (int) y - reach; ty <= (int) y + reach; ty++) {
                Bitmap tile = tile(zoom, tx, ty);
                if (tile == null) continue;
                float left = (float) (cx + (tx - x) * size), top = (float) (cy + (ty - y) * size);
                canvas.drawBitmap(tile, null,
                        new RectF(left, top, (float) (left + size) + 1, (float) (top + size) + 1), paint);
            }
        }
    }

    private Bitmap tile(int z, int x, int y) {
        String key = z + "_" + x + "_" + y;
        Bitmap found = memory.get(key);
        if (found != null || !pending.add(key)) return found;
        worker.execute(() -> {
            File file = new File(folder, key + ".png");
            if (!file.exists() || System.currentTimeMillis() - file.lastModified() > 7L * 86400000) {
                download("https://tile.openstreetmap.org/" + z + "/" + x + "/" + y + ".png", file);
            }
            Bitmap bitmap = file.exists() ? BitmapFactory.decodeFile(file.getPath()) : null;
            main.post(() -> {
                if (bitmap == null) return;   // erst beim naechsten Start wieder versuchen
                if (memory.size() > 150) {
                    memory.clear();
                    pending.clear();
                }
                memory.put(key, bitmap);
                redraw.run();
            });
        });
        return null;
    }

    private void download(String address, File file) {
        try {
            HttpURLConnection c = (HttpURLConnection) new URL(address).openConnection();
            c.setRequestProperty("User-Agent", AGENT);
            c.setConnectTimeout(12000);
            c.setReadTimeout(20000);
            if (c.getResponseCode() != 200) return;
            File part = new File(file.getPath() + ".part");
            try (InputStream in = c.getInputStream(); FileOutputStream out = new FileOutputStream(part)) {
                byte[] buffer = new byte[16384];
                for (int n = in.read(buffer); n > 0; n = in.read(buffer)) out.write(buffer, 0, n);
            }
            part.renameTo(file);
        } catch (java.io.IOException e) {
            // ohne Netz bleibt die Karte leer
        }
    }
}
