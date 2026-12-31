package at.ccc.regenwarner;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.view.View;

import java.util.List;

/** Seite 1 und 3 im selben Aufbau wie auf der Uhr: rund, alles mittig. */
class WatchPage extends View {
    Weather data;
    String status = "", updated = "";
    boolean busy;
    private final boolean details;   // false = Vorhersage, true = Wetterwerte
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float side, left, top;

    WatchPage(Context context, boolean details) {
        super(context);
        this.details = details;
    }

    @Override
    protected void onMeasure(int widthSpec, int heightSpec) {
        int w = MeasureSpec.getSize(widthSpec), h = MeasureSpec.getSize(heightSpec);
        int size = MeasureSpec.getMode(heightSpec) == MeasureSpec.UNSPECIFIED ? w : Math.min(w, h);
        setMeasuredDimension(w, size);
    }

    /** y und size als Anteil des Durchmessers; zu lange Zeilen werden kleiner */
    private void text(Canvas canvas, float y, float size, String s, int color) {
        paint.setColor(color);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTextSize(size * side);
        double off = Math.abs(y - 0.5) + size / 2;
        float room = (float) (2 * Math.sqrt(Math.max(0.01, 0.25 - off * off))) * side * 0.94f;
        float wide = paint.measureText(s);
        if (wide > room) paint.setTextSize(size * side * room / wide);
        canvas.drawText(s, left + side / 2, top + y * side + paint.getTextSize() * 0.35f, paint);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        side = Math.min(getWidth(), getHeight()) * 0.98f;
        left = (getWidth() - side) / 2;
        top = (getHeight() - side) / 2;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(side * 0.008f);
        paint.setColor(0xFF333333);
        canvas.drawCircle(left + side / 2, top + side / 2, side * 0.495f, paint);
        paint.setStyle(Paint.Style.FILL);
        paint.setTypeface(Typeface.DEFAULT);
        if (details) drawWeather(canvas);
        else drawForecast(canvas);
    }

    private void drawForecast(Canvas canvas) {
        if (data == null || data.center.length <= data.firstSlot()) {
            text(canvas, 0.5f, 0.07f, status.isEmpty() ? "Lade Daten..." : status, 0xFFFFFFFF);
            return;
        }
        int now = data.minutesUntilRain();
        Weather.Front front = data.front();
        int minutes = now < 0 && front != null ? front.min : now;
        if (minutes >= 0) {
            String when = now == 0 ? "jetzt" : (minutes == 0 ? "in Kürze" : "in ~" + minutes + " min");
            text(canvas, 0.15f, 0.09f, data.rainName(front), 0xFFFFFFFF);
            text(canvas, 0.26f, 0.09f, when, 0xFFFFFFFF);
            if (front != null) text(canvas, 0.355f, 0.055f, "Front aus " + Weather.COMPASS[front.dir], 0xFFFFFF00);
        } else {
            text(canvas, 0.18f, 0.11f, "Trocken", 0xFFFFFFFF);
            int[] near = data.nearestRain();
            String info = !data.hasSurroundings() ? (busy ? "Lade Umgebung..." : "Umgebung unvollständig")
                    : near == null ? "20 km Umkreis trocken"
                    : (data.kindAt(Weather.now()) == 1 ? "Schnee " : "Regen ") + near[1] + " km " + Weather.COMPASS[near[0]];
            text(canvas, 0.30f, 0.055f, info, 0xFFAAAAAA);
        }

        List<Weather.Warning> warnings = data.allWarnings();
        if (!warnings.isEmpty()) {
            Weather.Warning w = warnings.get(0);
            String more = warnings.size() > 1 ? " +" + (warnings.size() - 1) : "";
            text(canvas, 0.44f, 0.06f, w.text.replace("Amtliche ", "") + more,
                    w.level >= 3 ? 0xFFFF0000 : (w.level == 2 ? 0xFFFF8800 : 0xFFFFFF00));
        }

        float from = left + side * 0.14f, step = side * 0.72f / 12, base = top + side * 0.68f;
        float max = side * (warnings.isEmpty() ? 0.24f : 0.18f);
        int first = data.firstSlot();
        for (int i = first; i < data.center.length && i - first < 12; i++) {
            float v = data.center[i];
            if (v < Weather.WET) continue;
            float bar = Math.max(side * 0.008f, Math.min(max, v / 2 * max));
            paint.setColor(Weather.color(v));
            canvas.drawRect(from + (i - first) * step, base - bar, from + (i - first + 1) * step - side * 0.005f, base, paint);
        }
        paint.setColor(0xFFAAAAAA);
        canvas.drawRect(from, base, from + 12 * step, base + side * 0.004f, paint);
        paint.setTextSize(0.045f * side);
        paint.setTextAlign(Paint.Align.LEFT);
        canvas.drawText("jetzt", from, base + 0.055f * side, paint);
        paint.setTextAlign(Paint.Align.RIGHT);
        canvas.drawText("+3h", from + 12 * step, base + 0.055f * side, paint);
        text(canvas, 0.81f, 0.045f, status.isEmpty() ? "Stand " + updated : status, 0xFFAAAAAA);
        text(canvas, 0.89f, 0.045f, data.source, 0xFFAAAAAA);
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
        text(canvas, 0.14f, 0.11f, fmt(data.temp) + "°C", 0xFFFFFFFF);
        text(canvas, 0.25f, 0.055f, "gefühlt " + fmt(data.feels()) + "°C", 0xFFAAAAAA);
        text(canvas, 0.36f, 0.06f, "Wind " + fmt(wind) + " km/h" + from, 0xFFFFFFFF);
        text(canvas, 0.45f, 0.06f, "Böen " + fmt(gust) + " km/h", 0xFFFFFFFF);
        text(canvas, 0.54f, 0.06f, "Regenrisiko " + fmt(data.probability) + " %", 0xFFFFFFFF);
        text(canvas, 0.63f, 0.06f, "Sicht " + visibility, 0xFFFFFFFF);
        text(canvas, 0.73f, 0.06f, storm, t != null && t >= 0 ? 0xFFFF0000 : 0xFFAAAAAA);
        text(canvas, 0.85f, 0.04f, data.extraSource, 0xFF777777);
    }
}
