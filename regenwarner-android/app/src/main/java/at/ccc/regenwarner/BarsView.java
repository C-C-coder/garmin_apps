package at.ccc.regenwarner;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** Niederschlag am Standort, 3 Stunden in 15-Minuten-Balken. */
class BarsView extends View {
    Weather data;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float dp;

    BarsView(Context context) {
        super(context);
        dp = getResources().getDisplayMetrics().density;
    }

    @Override
    protected void onMeasure(int widthSpec, int heightSpec) {
        setMeasuredDimension(MeasureSpec.getSize(widthSpec), (int) (150 * dp));
    }

    @Override
    protected void onDraw(Canvas canvas) {
        if (data == null) return;
        float base = getHeight() - 24 * dp, max = base - 6 * dp;
        float step = getWidth() / 12f;
        int first = data.firstSlot();
        paint.setTextSize(12 * dp);
        SimpleDateFormat clock = new SimpleDateFormat("HH:mm", Locale.GERMANY);
        for (int i = first; i < data.center.length && i - first < 12; i++) {
            float left = (i - first) * step;
            float v = data.center[i];
            if (v >= Weather.WET) {
                float bar = Math.max(4 * dp, Math.min(max, v / 2f * max));
                paint.setColor(Weather.color(v));
                canvas.drawRect(left + dp, base - bar, left + step - dp, base, paint);
            }
            if ((i - first) % 4 == 0) {
                paint.setColor(0xFFAAAAAA);
                canvas.drawText(clock.format(new Date((data.times[i] - 900) * 1000)), left, base + 17 * dp, paint);
            }
        }
        paint.setColor(0xFF666666);
        canvas.drawRect(0, base, getWidth(), base + dp, paint);
    }
}
