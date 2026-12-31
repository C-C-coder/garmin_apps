package at.ccc.regenwarner;

import android.os.Handler;
import android.os.Looper;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.ParseException;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Laedt in einem Hintergrund-Thread. GeoSphere zuerst, sonst Open-Meteo. */
class Loader {
    interface Listener {
        void changed(Weather data, String status, boolean done);
    }

    private static final String GEOSPHERE = "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/";
    private static final String OPEN_METEO = "https://api.open-meteo.com/v1/forecast";
    private static final int CHUNK = 48;

    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Listener listener;

    private static class HttpError extends IOException {
        HttpError(int code) { super("Fehler " + code); }
    }

    private boolean light;   // Hintergrund: nur die Punkte fuer Front und Umgebung
    private static long lastRequest;

    Loader(Listener listener, boolean light) {
        this.listener = listener;
        this.light = light;
    }

    /** previous: letzte Daten, deren Warnungen bei Stoerungen erhalten bleiben */
    void load(double lat, double lon, boolean wide, Weather previous) {
        worker.execute(() -> run(lat, lon, wide, previous));
    }

    private void publish(Weather w, String status, boolean done) {
        main.post(() -> listener.changed(w, status, done));
    }

    private void run(double lat, double lon, boolean wide, Weather previous) {
        Weather w = new Weather();
        boolean model = false;
        try {
            try {
                geosphereRain(w, lat, lon, wide, true);
            } catch (HttpError | JSONException e) {
                // ausserhalb des Gebiets oder Dienst gestoert
                if (lat < 34 || lat > 72 || lon < -25 || lon > 45) {
                    publish(null, "Nur in Europa verfügbar", true);
                    return;
                }
                model = true;
                w = new Weather();
                openMeteoRain(w, lat, lon, wide);
            }
            publish(w, "", false);
            warnings(w, lat, lon, previous);
            extra(w, lat, lon, model);
            publish(w, "", true);
        } catch (IOException e) {
            publish(null, e instanceof HttpError ? e.getMessage() : "Keine Internetverbindung", true);
        } catch (JSONException e) {
            publish(null, "Unerwartete Antwort vom Wetterdienst", true);
        } catch (RuntimeException e) {
            publish(null, "Fehler beim Laden", true);
        }
    }

    // hoechstens 5 Anfragen je Sekunde (Grenze von GeoSphere)
    private static synchronized void pace() {
        long wait = lastRequest + 220 - System.currentTimeMillis();
        if (wait > 0) android.os.SystemClock.sleep(wait);
        lastRequest = System.currentTimeMillis();
    }

    private static String get(String address) throws IOException {
        pace();
        HttpURLConnection c = (HttpURLConnection) new URL(address).openConnection();
        c.setConnectTimeout(12000);
        c.setReadTimeout(20000);
        c.setRequestProperty("User-Agent", MapTiles.AGENT);
        try {
            int code = c.getResponseCode();
            if (code != 200) throw new HttpError(code);
            try (InputStream in = c.getInputStream()) {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buffer = new byte[16384];
                for (int n = in.read(buffer); n > 0; n = in.read(buffer)) out.write(buffer, 0, n);
                return out.toString("UTF-8");
            }
        } finally {
            c.disconnect();
        }
    }

    private static String f(double v) { return String.format(Locale.US, "%.4f", v); }

    /** Alle Radarpunkte: {ring, richtung, lat, lon} */
    private List<double[]> points(double lat, double lon, boolean wide) {
        List<double[]> list = new ArrayList<>();
        int rings = wide ? Weather.R_KM.length : Weather.NEAR_RINGS;
        for (int r = 0; r < rings; r++) {
            boolean base = r == 1 || r == 3 || r == 5 || r == 6;
            if (light && !base) continue;
            int every = light ? Weather.R_DIRS[r] / Weather.DIRS : 1;
            for (int d = 0; d < Weather.R_DIRS[r]; d += every) {
                double[] p = Weather.point(lat, lon, Weather.R_KM[r], d, Weather.R_DIRS[r]);
                list.add(new double[]{r, d, p[0], p[1]});
            }
        }
        return list;
    }

    private static float[] floats(JSONArray raw) throws JSONException {
        float[] out = new float[raw.length()];
        for (int i = 0; i < out.length; i++) out[i] = raw.isNull(i) ? 0 : (float) raw.getDouble(i);
        return out;
    }

    private static SimpleDateFormat utcFormat(String pattern) {
        SimpleDateFormat s = new SimpleDateFormat(pattern, Locale.US);
        s.setTimeZone(TimeZone.getTimeZone("UTC"));
        return s;
    }

    private static long[] parseTimes(JSONArray raw) throws JSONException, ParseException {
        SimpleDateFormat format = utcFormat("yyyy-MM-dd'T'HH:mm");
        long[] out = new long[raw.length()];
        for (int i = 0; i < out.length; i++) {
            out[i] = format.parse(raw.getString(i).substring(0, 16)).getTime() / 1000;
        }
        return out;
    }

    private static JSONArray series(JSONObject feature, String name) throws JSONException {
        return feature.getJSONObject("properties").getJSONObject("parameters")
                .getJSONObject(name).getJSONArray("data");
    }

    private void geosphereRain(Weather w, double lat, double lon, boolean wide, boolean first)
            throws IOException, JSONException {
        String base = GEOSPHERE + "nowcast-v1-15min-1km?parameters=rr&output_format=geojson";
        // zuerst nur der Standort, damit sofort etwas zu sehen ist
        JSONObject own = new JSONObject(get(base + "&lat_lon=" + f(lat) + "," + f(lon)));
        JSONObject feature = own.getJSONArray("features").getJSONObject(0);
        JSONArray rr = series(feature, "rr");
        if (rr.length() == 0 || rr.isNull(0)) throw new JSONException("ausserhalb");
        try {
            w.times = parseTimes(own.getJSONArray("timestamps"));
        } catch (ParseException e) {
            throw new JSONException("Zeit");
        }
        w.center = floats(rr);
        w.source = "GeoSphere";
        if (first) {
            Weather early = new Weather();
            early.times = w.times;
            early.center = w.center;
            early.source = w.source;
            publish(early, "", false);
        }

        List<double[]> points = points(lat, lon, wide);
        double k = Math.cos(Math.toRadians(lat));
        for (int from = 0; from < points.size(); from += CHUNK) {
            List<double[]> part = points.subList(from, Math.min(from + CHUNK, points.size()));
            StringBuilder url = new StringBuilder(base);
            for (double[] p : part) url.append("&lat_lon=").append(f(p[2])).append(',').append(f(p[3]));
            JSONArray features;
            try {
                features = new JSONObject(get(url.toString())).getJSONArray("features");
            } catch (HttpError e) {
                if (from == 0) throw e;
                continue;   // Rand des Gebiets haelt den Rest nicht auf
            }
            // ueber die Koordinaten zuordnen, nicht ueber die Reihenfolge
            for (double[] p : part) {
                JSONObject best = null;
                double dist = Double.MAX_VALUE;
                for (int j = 0; j < features.length(); j++) {
                    JSONObject candidate = features.getJSONObject(j);
                    JSONArray c = candidate.getJSONObject("geometry").getJSONArray("coordinates");
                    double dy = c.getDouble(1) - p[2], dx = (c.getDouble(0) - p[3]) * k;
                    if (dx * dx + dy * dy < dist) {
                        dist = dx * dx + dy * dy;
                        best = candidate;
                    }
                }
                if (best == null) continue;
                JSONArray values = series(best, "rr");
                if (values.length() > 0 && !values.isNull(0)) {
                    w.cells[(int) p[0]][(int) p[1]] = floats(values);
                }
            }
        }
    }

    private void openMeteoRain(Weather w, double lat, double lon, boolean wide)
            throws IOException, JSONException {
        List<double[]> points = points(lat, lon, wide);
        points.add(0, new double[]{-1, 0, lat, lon});
        for (int from = 0; from < points.size(); from += CHUNK) {
            List<double[]> part = points.subList(from, Math.min(from + CHUNK, points.size()));
            StringBuilder lats = new StringBuilder(), lons = new StringBuilder();
            for (double[] p : part) {
                if (lats.length() > 0) { lats.append(','); lons.append(','); }
                lats.append(f(p[2]));
                lons.append(f(p[3]));
            }
            String body = get(OPEN_METEO + "?latitude=" + lats + "&longitude=" + lons
                    + "&minutely_15=precipitation&forecast_minutely_15=13&timeformat=unixtime");
            // bei nur einem Ort kommt keine Liste
            JSONArray list = body.startsWith("[") ? new JSONArray(body) : new JSONArray().put(new JSONObject(body));
            for (int i = 0; i < part.size() && i < list.length(); i++) {
                JSONObject block = list.getJSONObject(i).getJSONObject("minutely_15");
                float[] values = floats(block.getJSONArray("precipitation"));
                double[] p = part.get(i);
                if (p[0] < 0) {
                    JSONArray t = block.getJSONArray("time");
                    w.times = new long[t.length()];
                    for (int j = 0; j < t.length(); j++) w.times[j] = t.getLong(j);
                    w.center = values;
                } else {
                    w.cells[(int) p[0]][(int) p[1]] = values;
                }
            }
        }
        boolean fine = lat > 43.5 && lat < 55.5 && lon > -5 && lon < 17;
        w.source = fine ? "Open-Meteo" : "Open-Meteo, grob";
    }

    /** amtliche Warnungen gibt es nur fuer Oesterreich */
    private void warnings(Weather w, double lat, double lon, Weather previous) {
        try {
            JSONObject data = new JSONObject(get(
                    "https://warnungen.zamg.at/wsapp/api/getWarningsForCoords?lang=de&lon=" + f(lon) + "&lat=" + f(lat)));
            JSONArray list = data.getJSONObject("properties").optJSONArray("warnings");
            for (int i = 0; list != null && i < list.length(); i++) {
                JSONObject p = list.getJSONObject(i).optJSONObject("properties");
                JSONObject raw = p == null ? null : p.optJSONObject("rawinfo");
                if (raw == null) continue;
                long start = raw.optLong("start"), end = raw.optLong("end");
                if (start > 0 && end > 0) {
                    w.warnings.add(new long[]{p.optLong("warntypid"), p.optLong("warnstufeid"), start, end});
                }
            }
        } catch (HttpError e) {
            // 429 oder Serverfehler: letzte Warnungen behalten; sonst kein Gebiet
            if (previous != null && (e.getMessage().endsWith("429") || e.getMessage().startsWith("Fehler 5"))) {
                w.warnings.addAll(previous.warnings);
            }
        } catch (IOException | JSONException e) {
            if (previous != null) w.warnings.addAll(previous.warnings);
        }
    }

    private void extra(Weather w, double lat, double lon, boolean model) {
        if (!model) {
            try {
                geosphereExtra(w, lat, lon);
                return;
            } catch (IOException | JSONException | ParseException e) {
                // unten alles von Open-Meteo
            }
        }
        try {
            JSONObject data = new JSONObject(get(OPEN_METEO + "?latitude=" + f(lat) + "&longitude=" + f(lon)
                    + "&current=temperature_2m,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,"
                    + "wind_direction_10m,visibility,precipitation_probability"
                    + "&hourly=weather_code,cape,precipitation_probability&forecast_hours=4"
                    + "&wind_speed_unit=ms&timeformat=unixtime"));
            JSONObject c = data.getJSONObject("current"), hourly = data.getJSONObject("hourly");
            w.temp = number(c, "temperature_2m");
            w.humidity = number(c, "relative_humidity_2m");
            w.wind = number(c, "wind_speed_10m");
            w.gust = number(c, "wind_gusts_10m");
            w.windDir = number(c, "wind_direction_10m");
            w.visibility = number(c, "visibility");
            w.probability = number(c, "precipitation_probability");
            JSONArray t = hourly.getJSONArray("time");
            w.stamps = new long[t.length()];
            for (int i = 0; i < t.length(); i++) w.stamps[i] = t.getLong(i);
            w.precipType = null;
            w.temps = null;
            w.codes = numbers(hourly.getJSONArray("weather_code"));
            w.thunderMin = thunder(hourly);
            w.extraSource = "Open-Meteo";
            w.hasExtra = true;
        } catch (IOException | JSONException e) {
            // Regenvorhersage bleibt trotzdem nutzbar
        }
    }

    private void geosphereExtra(Weather w, double lat, double lon)
            throws IOException, JSONException, ParseException {
        String here = "?output_format=geojson&lat_lon=" + f(lat) + "," + f(lon);
        JSONObject data = new JSONObject(get(GEOSPHERE + "nowcast-v1-15min-1km" + here
                + "&parameters=t2m&parameters=rh2m&parameters=ff&parameters=fx&parameters=dd&parameters=pt"));
        long[] stamps = parseTimes(data.getJSONArray("timestamps"));
        JSONObject feature = data.getJSONArray("features").getJSONObject(0);
        long now = Weather.now();
        int i = 0;
        while (i < stamps.length - 1 && stamps[i] <= now) i++;
        Double[] temps = numbers(series(feature, "t2m"));
        if (temps[i] == null) throw new JSONException("leer");
        w.temp = temps[i];
        w.humidity = numbers(series(feature, "rh2m"))[i];
        w.wind = numbers(series(feature, "ff"))[i];
        w.gust = numbers(series(feature, "fx"))[i];
        w.windDir = numbers(series(feature, "dd"))[i];
        w.stamps = stamps;
        w.temps = temps;
        w.precipType = numbers(series(feature, "pt"));

        Integer storm = null;
        try {
            SimpleDateFormat format = utcFormat("yyyy-MM-dd'T'HH:00");
            JSONObject nwp = new JSONObject(get(GEOSPHERE + "nwp-v2-1h-1km" + here + "&parameters=cape&parameters=tp"
                    + "&start=" + format.format(new Date(now * 1000))
                    + "&end=" + format.format(new Date((now + 4 * 3600) * 1000))));
            long[] at = parseTimes(nwp.getJSONArray("timestamps"));
            JSONObject model = nwp.getJSONArray("features").getJSONObject(0);
            Double[] cape = numbers(series(model, "cape")), tp = numbers(series(model, "tp"));
            storm = -1;
            for (int k = 0; k < at.length; k++) {
                long ahead = at[k] - now;
                if (ahead < 0 || ahead > 10800 || cape[k] == null || tp[k] == null) continue;
                if (cape[k] >= 1000 && tp[k] >= 0.5) {
                    storm = (int) (ahead / 60);
                    break;
                }
            }
        } catch (IOException | JSONException e) {
            // dann Gewitter aus Open-Meteo
        }
        try {
            JSONObject om = new JSONObject(get(OPEN_METEO + "?latitude=" + f(lat) + "&longitude=" + f(lon)
                    + "&current=visibility,precipitation_probability"
                    + "&hourly=weather_code,cape,precipitation_probability&forecast_hours=4&timeformat=unixtime"));
            w.visibility = number(om.getJSONObject("current"), "visibility");
            w.probability = number(om.getJSONObject("current"), "precipitation_probability");
            if (storm == null) storm = thunder(om.getJSONObject("hourly"));
        } catch (IOException | JSONException e) {
            // Sicht und Risiko fehlen dann
        }
        w.thunderMin = storm;
        w.extraSource = "GeoSphere und Open-Meteo";
        w.hasExtra = true;
    }

    private static Double number(JSONObject o, String name) {
        return o.isNull(name) ? null : o.optDouble(name);
    }

    private static Double[] numbers(JSONArray a) throws JSONException {
        Double[] out = new Double[a.length()];
        for (int i = 0; i < out.length; i++) out[i] = a.isNull(i) ? null : a.getDouble(i);
        return out;
    }

    private static int thunder(JSONObject hourly) throws JSONException {
        JSONArray t = hourly.getJSONArray("time");
        long now = Weather.now();
        for (int i = 0; i < t.length(); i++) {
            long ahead = t.getLong(i) - now;
            if (ahead < -3600 || ahead > 10800) continue;
            double code = hourly.getJSONArray("weather_code").optDouble(i, 0);
            double cape = hourly.getJSONArray("cape").optDouble(i, 0);
            double prob = hourly.getJSONArray("precipitation_probability").optDouble(i, 0);
            if (code >= 95 || (cape >= 1000 && prob >= 30)) return ahead > 0 ? (int) (ahead / 60) : 0;
        }
        return -1;
    }
}
