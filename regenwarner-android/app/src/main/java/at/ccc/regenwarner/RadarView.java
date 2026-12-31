package at.ccc.regenwarner;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.view.View;

/** Radar rund um den Standort, wahlweise mit Karte und nach Kompass gedreht. */
class RadarView extends View {
    Weather data;
    Double lat, lon;
    int step;              // Intervalle in der Zukunft
    boolean wide, map = true;
    float heading;         // Grad, 0 = Norden oben
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final MapTiles tiles;
    private final float dp;

    RadarView(Context context) {
        super(context);
        dp = getResources().getDisplayMetrics().density;
        tiles = new MapTiles(context.getCacheDir(), this::invalidate);
    }

    @Override
    protected void onMeasure(int widthSpec, int heightSpec) {
        int w = MeasureSpec.getSize(widthSpec), h = MeasureSpec.getSize(heightSpec);
        int side = MeasureSpec.getMode(heightSpec) == MeasureSpec.UNSPECIFIED ? w : Math.min(w, h);
        setMeasuredDimension(w, side);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float radius = Math.min(cx, cy) - 4 * dp;
        float ppk = radius / (wide ? 55f : 22.5f);

        canvas.save();
        Path circle = new Path();
        circle.addCircle(cx, cy, radius, Path.Direction.CW);
        canvas.clipPath(circle);
        canvas.drawColor(0xFF101418);
        canvas.rotate(-heading, cx, cy);
        if (map && lat != null) {
            paint.setAlpha(255);
            tiles.draw(canvas, lat, lon, ppk, cx, cy, radius * 1.45f, paint);
        }
        if (data != null) drawRain(canvas, cx, cy, ppk);
        canvas.restore();

        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1.5f * dp);
        paint.setColor(map ? 0xFF555555 : 0xFF777777);
        canvas.drawCircle(cx, cy, (wide ? 20 : 10) * ppk, paint);
        canvas.drawCircle(cx, cy, (wide ? 50 : 20) * ppk, paint);
        paint.setStyle(Paint.Style.FILL);

        // eigener Standort, Pfeil = Blickrichtung
        paint.setColor(0xFFE0245E);
        Path arrow = new Path();
        arrow.moveTo(cx, cy - 12 * dp);
        arrow.lineTo(cx - 7 * dp, cy + 6 * dp);
        arrow.lineTo(cx + 7 * dp, cy + 6 * dp);
        arrow.close();
        canvas.drawPath(arrow, paint);

        // Norden-Marke wandert mit
        double north = -Math.toRadians(heading);
        float nx = (float) (cx + (radius - 14 * dp) * Math.sin(north));
        float ny = (float) (cy - (radius - 14 * dp) * Math.cos(north));
        paint.setColor(0xCC000000);
        canvas.drawCircle(nx, ny, 11 * dp, paint);
        paint.setColor(0xFFFFFFFF);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTextSize(14 * dp);
        canvas.drawText("N", nx, ny + 5 * dp, paint);

        if (map) {
            paint.setTextSize(10 * dp);
            paint.setTextAlign(Paint.Align.RIGHT);
            paint.setColor(0xFFCCCCCC);
            canvas.drawText("© OpenStreetMap-Mitwirkende", getWidth() - 4 * dp, getHeight() - 3 * dp, paint);
        }
    }

    private void drawRain(Canvas canvas, float cx, float cy, float ppk) {
        int slot = data.firstSlot() + step;
        int alpha = map ? 140 : 255;
        int rings = wide ? Weather.R_KM.length : Weather.NEAR_RINGS;
        paint.setStyle(Paint.Style.STROKE);
        for (int r = 0; r < rings; r++) {
            float in = (float) Weather.R_IN[r] * ppk, out = (float) Weather.R_OUT[r] * ppk;
            float mid = (in + out) / 2;
            RectF box = new RectF(cx - mid, cy - mid, cx + mid, cy + mid);
            paint.setStrokeWidth(out - in);
            float sweep = 360f / Weather.R_DIRS[r];
            for (int d = 0; d < Weather.R_DIRS[r]; d++) {
                float[] v = data.cells[r][d];
                if (v == null || slot >= v.length || v[slot] < Weather.WET) continue;
                paint.setColor(Weather.color(v[slot]));
                paint.setAlpha(alpha);
                canvas.drawArc(box, -90 + d * sweep - sweep / 2, sweep + 0.3f, false, paint);
            }
        }
        paint.setStyle(Paint.Style.FILL);
        if (slot < data.center.length && data.center[slot] >= Weather.WET) {
            paint.setColor(Weather.color(data.center[slot]));
            paint.setAlpha(alpha);
            canvas.drawCircle(cx, cy, (float) Weather.R_IN[0] * ppk, paint);
        }
        paint.setAlpha(255);
    }
}
