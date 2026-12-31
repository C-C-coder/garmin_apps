package at.ccc.regenwarner;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.GestureDetector;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;

/** Radar mit Karte, Norden oben. Zwei Finger zoomen, ein Finger verschiebt. */
class RadarView extends View {
    Weather data;
    Double lat, lon;
    int step;              // Intervalle in der Zukunft
    boolean wide;
    int covered;           // Hoehe der Bedienelemente am unteren Rand
    private float zoom = 1;
    private float moveX, moveY;   // Verschiebung in km
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final MapTiles tiles;
    private final ScaleGestureDetector pinch;
    private final GestureDetector touch;
    private final float dp;

    RadarView(Context context) {
        super(context);
        dp = getResources().getDisplayMetrics().density;
        tiles = new MapTiles(context.getCacheDir(), this::invalidate);
        pinch = new ScaleGestureDetector(context, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override
            public boolean onScale(ScaleGestureDetector d) {
                zoomBy(d.getScaleFactor(), d.getFocusX(), d.getFocusY());
                return true;
            }
        });
        touch = new GestureDetector(context, new GestureDetector.SimpleOnGestureListener() {
            @Override
            public boolean onDown(MotionEvent e) { return true; }

            @Override
            public boolean onScroll(MotionEvent from, MotionEvent to, float dx, float dy) {
                if (pinch.isInProgress()) return false;
                moveX -= dx / pixelsPerKm();
                moveY -= dy / pixelsPerKm();
                invalidate();
                return true;
            }

            @Override
            public boolean onDoubleTap(MotionEvent e) {
                zoomBy(2, e.getX(), e.getY());
                return true;
            }
        });
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        pinch.onTouchEvent(event);
        touch.onTouchEvent(event);
        return true;
    }

    private float middle() { return (getHeight() - covered) / 2f; }

    private float pixelsPerKm() {
        float half = Math.max(1, Math.min(getWidth() / 2f, middle()));
        return half / (wide ? 52f : 21f) * zoom;
    }

    /** Zoomt so, dass der Punkt unter (x, y) stehen bleibt. */
    private void zoomBy(float factor, float x, float y) {
        float before = pixelsPerKm();
        zoom = Math.max(0.4f, Math.min(12f, zoom * factor));
        float after = pixelsPerKm();
        float fx = x - getWidth() / 2f, fy = y - middle();
        moveX += fx / after - fx / before;
        moveY += fy / after - fy / before;
        invalidate();
    }

    void zoomBy(float factor) { zoomBy(factor, getWidth() / 2f, middle()); }

    void recenter() {
        zoom = 1;
        moveX = moveY = 0;
        invalidate();
    }

    @Override
    protected void onDraw(Canvas canvas) {
        float ppk = pixelsPerKm();
        float cx = getWidth() / 2f + moveX * ppk, cy = middle() + moveY * ppk;
        canvas.drawColor(0xFF101418);
        if (lat != null) {
            paint.setAlpha(255);
            tiles.draw(canvas, lat, lon, ppk, cx, cy, getWidth(), getHeight(), dp, paint);
        }
        if (data != null) drawRain(canvas, cx, cy, ppk);

        paint.setTextSize(12 * dp);
        paint.setTextAlign(Paint.Align.CENTER);
        for (int km : wide ? new int[]{20, 50} : new int[]{10, 20}) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.5f * dp);
            paint.setColor(0xAA333333);
            canvas.drawCircle(cx, cy, km * ppk, paint);
            paint.setStyle(Paint.Style.FILL);
            canvas.drawText(km + " km", cx, cy - km * ppk - 4 * dp, paint);
        }

        // eigener Standort
        paint.setColor(0xFFFFFFFF);
        canvas.drawCircle(cx, cy, 7 * dp, paint);
        paint.setColor(0xFFE0245E);
        canvas.drawCircle(cx, cy, 5 * dp, paint);

        paint.setTextSize(10 * dp);
        paint.setTextAlign(Paint.Align.RIGHT);
        paint.setColor(0xFF222222);
        canvas.drawText("© OpenStreetMap-Mitwirkende", getWidth() - 4 * dp, getHeight() - covered - 4 * dp, paint);
    }

    private void drawRain(Canvas canvas, float cx, float cy, float ppk) {
        int slot = data.firstSlot() + step;
        int alpha = 140;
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
