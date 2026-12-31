package at.ccc.regenwarner;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.view.View;

import java.util.List;

/** Seite 1 und 3: Aufbau wie auf der Uhr, ueber den ganzen Bildschirm. */
class WatchPage extends View {
    Weather data;
    String status = "", updated = "";
    boolean busy;
    private final boolean details;   // false = Vorhersage, true = Wetterwerte
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    WatchPage(Context context, boolean details) {
        super(context);
        this.details = details;
    }

    /** y als Anteil der Hoehe, size als Anteil der Breite; zu lange Zeilen werden kleiner */
    private void text(Canvas canvas, float y, float size, String s, int color) {
        paint.setColor(color);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTextSize(size * getWidth());
        float room = getWidth() * 0.94f, wide = paint.measureText(s);
        if (wide > room) paint.setTextSize(size * getWidth() * room / wide);
        canvas.drawText(s, getWidth() / 2f, y * getHeight() + paint.getTextSize() * 0.35f, paint);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        paint.setTypeface(Typeface.DEFAULT);
        if (details) drawWeather(canvas);
        else drawForecast(canvas);
    }

    private void drawForecast(Canvas canvas) {
        if (data == null || data.center.length <= data.firstSlot()) {
            text(canvas, 0.45f, 0.07f, status.isEmpty() ? "Lade Daten..." : status, 0xFFFFFFFF);
            return;
        }
        int now = data.minutesUntilRain();
        Weather.Front front = data.front();
        int minutes = now < 0 && front != null ? front.min : now;
        if (minutes >= 0) {
            String when = now == 0 ? "jetzt" : (minutes == 0 ? "in Kürze" : "in ~" + minutes + " min");
            text(canvas, 0.08f, 0.11f, data.rainName(front), 0xFFFFFFFF);
            text(canvas, 0.17f, 0.11f, when, 0xFFFFFFFF);
            String dry = data.dryText();
            if (dry != null) text(canvas, 0.25f, 0.065f, dry, 0xFF55FF55);
            else if (front != null) text(canvas, 0.25f, 0.065f, "Front aus " + Weather.COMPASS[front.dir], 0xFFFFFF00);
        } else {
            text(canvas, 0.11f, 0.17f, "Trocken", 0xFFFFFFFF);
            int[] near = data.nearestRain();
            String info = !data.hasSurroundings() ? (busy ? "Lade Umgebung..." : "Umgebung unvollständig")
                    : near == null ? "20 km Umkreis trocken"
                    : (data.kindAt(Weather.now()) == 1 ? "Schnee " : "Regen ") + near[1] + " km " + Weather.COMPASS[near[0]];
            text(canvas, 0.22f, 0.065f, info, 0xFFAAAAAA);
        }

        // am Handy ist Platz fuer mehrere Warnungen
        List<Weather.Warning> warnings = data.allWarnings();
        for (int i = 0; i < warnings.size() && i < 3; i++) {
            Weather.Warning w = warnings.get(i);
            text(canvas, 0.34f + i * 0.055f, 0.058f, w.text.replace("Amtliche ", ""),
                    w.level >= 3 ? 0xFFFF0000 : (w.level == 2 ? 0xFFFF8800 : 0xFFFFFF00));
        }

        float from = getWidth() * 0.05f, step = getWidth() * 0.9f / 12, base = getHeight() * 0.79f;
        float max = getHeight() * 0.27f;
        int first = data.firstSlot();
        for (int i = first; i < data.center.length && i - first < 12; i++) {
            float v = data.center[i];
            if (v < Weather.WET) continue;
            float bar = Math.max(getHeight() * 0.008f, Math.min(max, v / 2 * max));
            paint.setColor(Weather.color(v));
            canvas.drawRect(from + (i - first) * step, base - bar, from + (i - first + 1) * step - getWidth() * 0.006f, base, paint);
        }
        paint.setColor(0xFFAAAAAA);
        canvas.drawRect(from, base, from + 12 * step, base + getWidth() * 0.004f, paint);
        paint.setTextSize(0.045f * getWidth());
        paint.setTextAlign(Paint.Align.LEFT);
        canvas.drawText("jetzt", from, base + 0.06f * getWidth(), paint);
        paint.setTextAlign(Paint.Align.RIGHT);
        canvas.drawText("+3h", from + 12 * step, base + 0.06f * getWidth(), paint);
        text(canvas, 0.91f, 0.045f, status.isEmpty() ? "Stand " + updated : status, 0xFFAAAAAA);
        text(canvas, 0.96f, 0.045f, data.source, 0xFFAAAAAA);
    }

    private static String fmt(Double v) { return v == null ? "--" : String.valueOf(Math.round(v)); }

    private void drawWeather(Canvas canvas) {
        if (data == null || !data.hasExtra) {
            text(canvas, 0.5f, 0.06f, busy ? "Lade Wetterdaten..." : "Keine Wetterdaten", 0xFFFFFFFF);
            return;
        }
        Double wind = data.wind == null ? null : data.wind * 3.6;
        Double gust = data.gust == null ? null : data.gust * 3.6;
        String from = data.windDir == null ? ""
                : " aus " + Weather.COMPASS[(int) ((data.windDir + 11.25) / 22.5) % Weather.DIRS];
        Double v = data.visibility;
        String visibility = v == null ? "--" : (v < 1000 ? Math.round(v) + " m" : Math.round(v / 1000) + " km");
        Integer t = data.thunderMin;
        String storm = t == null ? "Gewitter: --" : (t < 0 ? "Gewitter: nein (3h)" : "Gewitter in " + t + "'");
        text(canvas, 0.11f, 0.22f, fmt(data.temp) + "°C", 0xFFFFFFFF);
        text(canvas, 0.23f, 0.065f, "gefühlt " + fmt(data.feels()) + "°C", 0xFFAAAAAA);
        text(canvas, 0.37f, 0.07f, "Wind " + fmt(wind) + " km/h" + from, 0xFFFFFFFF);
        text(canvas, 0.47f, 0.07f, "Böen " + fmt(gust) + " km/h", 0xFFFFFFFF);
        text(canvas, 0.57f, 0.07f, "Regenrisiko " + fmt(data.probability) + " %", 0xFFFFFFFF);
        text(canvas, 0.67f, 0.07f, "Sicht " + visibility, 0xFFFFFFFF);
        text(canvas, 0.79f, 0.07f, storm, t != null && t >= 0 ? 0xFFFF0000 : 0xFFAAAAAA);
        text(canvas, 0.93f, 0.045f, data.extraSource, 0xFF777777);
    }
}
