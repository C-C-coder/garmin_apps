package at.ccc.regenwarner;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Daten und Auswertung, gleiche Regeln wie in der Uhren-App. Ohne Android-Abhaengigkeiten. */
public class Weather {
    static final int DIRS = 16;
    static final float WET = 0.02f;          // mm je 15 min
    static final int WARN_MIN = 60;

    // Radarringe: Radius km, Richtungen, Band von/bis. Ab Index 7 nur im 50-km-Modus.
    static final double[] R_KM = {2.5, 5, 7.5, 10, 12.5, 15, 20, 30, 40, 50};
    static final int[] R_DIRS = {16, 16, 16, 32, 32, 32, 16, 32, 32, 32};
    static final double[] R_IN = {1.25, 3.75, 6.25, 8.75, 11.25, 13.75, 17.5, 25, 35, 45};
    static final double[] R_OUT = {3.75, 6.25, 8.75, 11.25, 13.75, 17.5, 22.5, 35, 45, 55};
    static final int NEAR_RINGS = 7;
    static final int[] BASE_RING = {1, 3, 5, 6};   // 5/10/15/20 km fuer die Front

    static final String[] COMPASS = {"N", "NNO", "NO", "ONO", "O", "OSO", "SO", "SSO",
            "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"};

    long[] times = new long[0];              // Ende je Intervall, Unix-Sekunden
    float[] center = new float[0];
    final float[][][] cells = new float[R_KM.length][][];   // [ring][richtung][zeit], null = unbekannt
    String source = "";

    // weitere Daten am Standort
    boolean hasExtra;
    Double temp, humidity, wind, gust, windDir, visibility, probability;   // Wind in m/s
    Integer thunderMin;                      // Minuten, -1 = keines in 3 h, null = unbekannt
    long[] stamps;
    Double[] precipType, temps, codes;
    String extraSource = "";
    final List<long[]> warnings = new java.util.concurrent.CopyOnWriteArrayList<>();   // [art, stufe, start, ende]

    Weather() {
        for (int r = 0; r < cells.length; r++) cells[r] = new float[R_DIRS[r]][];
    }

    static final class Front {
        int dir, min, speed;
    }

    static final class Warning {
        final String text;
        final int level;
        Warning(String text, int level) { this.text = text; this.level = level; }
    }

    static long now() { return System.currentTimeMillis() / 1000; }

    int firstSlot() {
        long now = now();
        int i = 0;
        while (i < times.length && times[i] <= now) i++;
        return i;
    }

    private int onset(float[] v) {
        if (v == null) return -1;
        for (int i = firstSlot(); i < v.length && i < times.length; i++) {
            if (v[i] >= WET) return i;
        }
        return -1;
    }

    private int minutesTo(long epoch) {
        long m = (epoch - now()) / 60;
        return m > 0 ? (int) m : 0;
    }

    /** Minuten bis Niederschlag am Standort, -1 = keiner in Sicht. */
    int minutesUntilRain() {
        int i = onset(center);
        return i < 0 ? -1 : minutesTo(times[i] - 900);
    }

    /** Wenn es gerade regnet: {Beginn, Ende} der naechsten Pause ab 30 min, Ende -1 = offen,
     *  Beginn -1 = keine Pause. null, wenn es nicht regnet. */
    long[] dryWindow() {
        int first = firstSlot(), n = Math.min(center.length, times.length);
        if (first >= n || center[first] < WET) return null;
        for (int i = first + 1; i < n; i++) {
            if (center[i] >= WET || (i + 1 < n && center[i + 1] >= WET)) continue;
            int k = i;
            while (k < n && center[k] < WET) k++;
            return new long[]{times[i] - 900, k < n ? times[k] - 900 : -1};
        }
        return new long[]{-1, -1};
    }

    String dryText() {
        long[] w = dryWindow();
        if (w == null) return null;
        if (w[0] < 0) return "3 h keine Pause";
        return w[1] < 0 ? "Trocken ab " + format("HH:mm", w[0])
                : "Trocken " + format("HH:mm", w[0]) + "–" + format("HH:mm", w[1]);
    }

    private float[] ring(int ring, int dir) {
        int r = BASE_RING[ring];
        return cells[r][dir * R_DIRS[r] / DIRS];
    }

    boolean hasSurroundings() {
        for (int r = 0; r < 4; r++) {
            for (int d = 0; d < DIRS; d++) if (ring(r, d) == null) return false;
        }
        return true;
    }

    Front front() {
        if (!hasSurroundings()) return null;
        long now = now();
        Front best = null;
        double bestEta = 0;
        for (int d = 0; d < DIRS; d++) {
            double[] xs = new double[4], ys = new double[4];
            int n = 0;
            for (int r = 0; r < 4; r++) {
                int i = onset(ring(r, d));
                if (i >= 0) {
                    xs[n] = (r + 1) * 5;
                    ys[n] = times[i] - now;
                    n++;
                }
            }
            if (n < 3) continue;
            double sx = 0, sy = 0, sxy = 0, sxx = 0;
            for (int k = 0; k < n; k++) {
                sx += xs[k]; sy += ys[k]; sxy += xs[k] * ys[k]; sxx += xs[k] * xs[k];
            }
            double a = (n * sxy - sx * sy) / (n * sxx - sx * sx);   // Sekunden je km
            if (a >= 0) continue;                    // aussen muss es zuerst regnen
            double speed = -3600.0 / a;
            if (speed < 10 || speed > 120) continue;
            double eta = (sy - a * sx) / n;
            if (eta < -300 || eta > 10800) continue;
            boolean fits = true;
            for (int k = 0; k < n; k++) {
                if (Math.abs(ys[k] - (a * xs[k] + eta)) > 2400) fits = false;
            }
            if (fits && (best == null || eta < bestEta)) {
                bestEta = eta;
                best = new Front();
                best.dir = d;
                best.min = eta > 0 ? (int) (eta / 60) : 0;
                best.speed = (int) speed;
            }
        }
        return best;
    }

    private float peak(float[] v) {
        int i = onset(v);
        float max = 0;
        if (i < 0) return max;
        for (int k = i; k < i + 4 && k < v.length; k++) max = Math.max(max, v[k]);
        return max;
    }

    /** 0 Regen, 1 Schnee, 2 Schneeregen, 3 gefrierender Regen */
    int kindAt(long epoch) {
        Double t = temp;
        if (stamps != null && stamps.length > 0) {
            int i = 0;
            while (i < stamps.length - 1 && stamps[i] < epoch) i++;
            if (precipType != null && i < precipType.length && precipType[i] != null) {
                int p = precipType[i].intValue();
                if (p == 1) return 0;
                if (p == 3) return 3;
                if (p == 5) return 1;
                if (p == 7) return 2;
            }
            if (codes != null && i < codes.length && codes[i] != null) {
                int c = codes[i].intValue();
                if (c == 56 || c == 57 || c == 66 || c == 67) return 3;
                if ((c >= 71 && c <= 77) || c == 85 || c == 86) return 1;
            }
            if (temps != null && i < temps.length && temps[i] != null) t = temps[i];
        }
        return t != null && t <= 1.0 ? 1 : 0;
    }

    private String precipName(float v, int kind) {
        if (kind == 3) return "Gefrierender Regen";
        if (kind == 2) return "Schneeregen";
        if (kind == 1) {
            if (v < 1.0f) return "Leichter Schneefall";
            return v < 2.5f ? "Schneefall" : "Starker Schneefall";
        }
        if (v < 0.2f) return "Niesel";
        if (v < 1.0f) return "Leichter Regen";
        return v < 2.5f ? "Regen" : "Starkregen";
    }

    String rainName(Front front) {
        float max = peak(center);
        int i = onset(center);
        long epoch = i >= 0 ? times[i] : now();
        if (i < 0 && front != null) epoch += front.min * 60L;
        if (max < WET && front != null && hasSurroundings()) {
            for (int r = 0; r < 4; r++) max = Math.max(max, peak(ring(r, front.dir)));
        }
        if (!hasExtra) return "Niederschlag";
        return precipName(max, kindAt(epoch));
    }

    /** naechster Punkt, an dem es gerade regnet: {richtung, km} oder null */
    int[] nearestRain() {
        if (!hasSurroundings()) return null;
        int i = firstSlot();
        for (int r = 0; r < 4; r++) {
            int found = -1;
            float max = 0;
            for (int d = 0; d < DIRS; d++) {
                float[] v = ring(r, d);
                if (i < v.length && v[i] >= WET && v[i] > max) {
                    max = v[i];
                    found = d;
                }
            }
            if (found >= 0) return new int[]{found, (r + 1) * 5};
        }
        return null;
    }

    private static String warnName(long type) {
        String[] n = {"Sturm", "Regen", "Schnee", "Glatteis", "Gewitter", "Hitze", "Kälte"};
        return type >= 1 && type <= 7 ? n[(int) type - 1] : "Unwetter";
    }

    private static String format(String pattern, long epoch) {
        return new SimpleDateFormat(pattern, Locale.GERMANY).format(new Date(epoch * 1000));
    }

    /** Minuten bis Niederschlag laut Standort oder Front, -1 = keiner */
    int expectedIn() {
        int m = minutesUntilRain();
        if (m >= 0) return m;
        Front f = front();
        return f == null ? -1 : f.min;
    }

    /** Alle zutreffenden Warnungen: zuerst amtliche, dann Hinweise aus Modelldaten. */
    List<Warning> allWarnings() {
        long now = now();
        List<Warning> out = new ArrayList<>();
        List<Long> official = new ArrayList<>();
        List<long[]> active = new ArrayList<>();
        for (long[] w : warnings) {
            if (w[3] >= now && w[2] <= now + 86400) active.add(w);
        }
        // laufende vor kommenden, hoehere Stufe zuerst
        active.sort((a, b) -> Long.compare((b[2] <= now ? 10 : 0) + b[1], (a[2] <= now ? 10 : 0) + a[1]));
        for (long[] w : active) {
            official.add(w[0]);
            String when = w[2] <= now ? "bis " + format("EEE HH:mm", w[3]) : "ab " + format("EEE HH:mm", w[2]);
            out.add(new Warning("Amtliche Warnung: " + warnName(w[0]) + " " + when, (int) w[1]));
        }
        if (!official.contains(4L) && freezingSoon()) out.add(new Warning("Glatteis möglich", 2));
        if (!hasExtra) return out;
        if (thunderMin != null && thunderMin >= 0 && !official.contains(5L)) {
            out.add(new Warning("Gewitter möglich", 2));
        }
        if (gust != null && gust >= 17 && !official.contains(1L)) {
            out.add(new Warning("Sturm möglich", gust >= 25 ? 2 : 1));
        }
        float heavy = peak(center);
        if (heavy >= 2.5f) {
            boolean snow = kindAt(times[onset(center)]) == 1;
            if (!official.contains(snow ? 3L : 2L)) {
                out.add(new Warning(snow ? "Starker Schneefall" : "Starkregen möglich", 2));
            }
        }
        Double chill = windChill(temp, wind);
        if (chill != null && chill <= -15 && !official.contains(7L)) {
            out.add(new Warning("Kälte " + Math.round(chill) + "° gefühlt", chill <= -25 ? 2 : 1));
        }
        return out;
    }

    private boolean freezingSoon() {
        if (!hasExtra || stamps == null) return false;
        long now = now();
        for (long s : stamps) {
            if (s >= now && s <= now + 10800 && kindAt(s) == 3) return true;
        }
        return false;
    }

    private static Double windChill(Double t, Double ff) {
        if (t == null || ff == null || t > 10 || ff * 3.6 < 5) return null;
        double v = Math.pow(ff * 3.6, 0.16);
        return 13.12 + 0.6215 * t - 11.37 * v + 0.3965 * t * v;
    }

    /** kalt: Windchill, warm: mit Luftfeuchte (Steadman) */
    Double feels() {
        if (temp == null || wind == null) return null;
        double kmh = wind * 3.6;
        if (temp <= 10 && kmh >= 4.8) {
            double p = Math.pow(kmh, 0.16);
            return 13.12 + 0.6215 * temp - 11.37 * p + 0.3965 * temp * p;
        }
        if (temp >= 20 && humidity != null) {
            double e = humidity / 100.0 * 6.105 * Math.exp(17.27 * temp / (237.7 + temp));
            return temp + 0.33 * e - 0.7 * wind - 4.0;
        }
        return temp;
    }

    /** Punkt km entfernt in Richtung d von n: {lat, lon} */
    static double[] point(double lat, double lon, double km, int d, int n) {
        double b = d * 2 * Math.PI / n;
        return new double[]{lat + km / 111.32 * Math.cos(b),
                lon + km / (111.32 * Math.cos(Math.toRadians(lat))) * Math.sin(b)};
    }

    static int color(float v) {
        if (v < 0.2f) return 0xFF55FFFF;
        if (v < 1.0f) return 0xFF0055FF;
        if (v < 2.5f) return 0xFFFFFF00;
        return 0xFFFF0000;
    }
}
