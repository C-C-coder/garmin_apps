package at.ccc.regenwarner;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.hardware.GeomagneticField;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Location;
import android.location.LocationManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;

public class MainActivity extends Activity implements SensorEventListener {
    private static final long REFRESH = 300_000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private Loader loader;
    private Weather data;
    private Location location, loadedAt;
    private long loadedTime;
    private boolean busy, wide, loadedWide, compass, warned;
    private String status = "Suche Standort...", updated = "";
    private int page;

    private final Button[] tabs = new Button[3];
    private final ScrollView[] pages = new ScrollView[3];
    private TextView headline, front, warnings, state, radarLabel, weather;
    private BarsView bars;
    private RadarView radar;
    private SeekBar time;
    private Button radiusButton, mapButton, compassButton;
    private float dp;

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            locate();
            handler.postDelayed(this, REFRESH);
        }
    };

    @Override
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        dp = getResources().getDisplayMetrics().density;
        loader = new Loader(this::loaded);
        buildUi();
        show(0);
    }

    private TextView label(LinearLayout parent, float size, int color) {
        TextView t = new TextView(this);
        t.setTextSize(size);
        t.setTextColor(color);
        t.setPadding(0, (int) (6 * dp), 0, (int) (6 * dp));
        parent.addView(t, new LinearLayout.LayoutParams(-1, -2));
        return t;
    }

    private Button button(LinearLayout parent, String text, View.OnClickListener click) {
        Button b = new Button(this);
        b.setText(text);
        b.setAllCaps(false);
        b.setOnClickListener(click);
        parent.addView(b, new LinearLayout.LayoutParams(0, -2, 1));
        return b;
    }

    private LinearLayout row(LinearLayout parent) {
        LinearLayout r = new LinearLayout(this);
        parent.addView(r, new LinearLayout.LayoutParams(-1, -2));
        return r;
    }

    private void buildUi() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xFF000000);
        // Android 15+ zeichnet unter die Systemleisten: Platz dafuer lassen
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets bar = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            v.setPadding(bar.left, bar.top, bar.right, bar.bottom);
            return insets;
        });

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        root.addView(content, new LinearLayout.LayoutParams(-1, 0, 1));
        LinearLayout[] bodies = new LinearLayout[3];
        for (int i = 0; i < 3; i++) {
            pages[i] = new ScrollView(this);
            bodies[i] = new LinearLayout(this);
            bodies[i].setOrientation(LinearLayout.VERTICAL);
            int pad = (int) (16 * dp);
            bodies[i].setPadding(pad, pad, pad, pad);
            pages[i].addView(bodies[i]);
            content.addView(pages[i], new LinearLayout.LayoutParams(-1, -1));
        }

        headline = label(bodies[0], 32, 0xFFFFFFFF);
        headline.setTypeface(Typeface.DEFAULT_BOLD);
        front = label(bodies[0], 18, 0xFFCCCCCC);
        warnings = label(bodies[0], 18, 0xFFFFFF00);
        bars = new BarsView(this);
        bodies[0].addView(bars);
        state = label(bodies[0], 14, 0xFF999999);
        button(row(bodies[0]), "Neu laden", v -> refresh(true));

        radar = new RadarView(this);
        bodies[1].addView(radar, new LinearLayout.LayoutParams(-1, -2));
        radarLabel = label(bodies[1], 18, 0xFFFFFFFF);
        radarLabel.setGravity(Gravity.CENTER);
        time = new SeekBar(this);
        time.setMax(11);
        time.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar s, int progress, boolean user) {
                radar.step = progress;
                renderRadar();
            }
            @Override public void onStartTrackingTouch(SeekBar s) { }
            @Override public void onStopTrackingTouch(SeekBar s) { }
        });
        bodies[1].addView(time);
        LinearLayout buttons = row(bodies[1]);
        radiusButton = button(buttons, "20 km", v -> {
            wide = !wide;
            radar.wide = wide;
            // weite Punkte erst abfragen, wenn gewaehlt
            if (wide && !loadedWide) load();
            renderRadar();
        });
        mapButton = button(buttons, "Karte an", v -> {
            radar.map = !radar.map;
            renderRadar();
        });
        compassButton = button(buttons, "Kompass aus", v -> {
            compass = !compass;
            listen(compass);
            renderRadar();
        });

        weather = label(bodies[2], 20, 0xFFFFFFFF);
        weather.setLineSpacing(6 * dp, 1);
        TextView info = label(bodies[2], 13, 0xFF888888);
        info.setText("\nDaten: GeoSphere Austria und Open-Meteo.com, aufbereitet, Lizenz CC BY 4.0. "
                + "Karte © OpenStreetMap-Mitwirkende.\nKein amtlicher Warndienst, alle Angaben ohne Gewähr. "
                + "Dein Standort wird nur an diese Dienste gesendet.");

        LinearLayout nav = row(root);
        String[] names = {"Vorhersage", "Radar", "Wetter"};
        for (int i = 0; i < 3; i++) {
            int n = i;
            tabs[i] = button(nav, names[i], v -> show(n));
        }
        setContentView(root);
    }

    private void show(int n) {
        page = n;
        for (int i = 0; i < 3; i++) {
            pages[i].setVisibility(i == n ? View.VISIBLE : View.GONE);
            tabs[i].setAlpha(i == n ? 1f : 0.5f);
        }
        listen(compass);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            if (!status.startsWith("Ohne")) {
                requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,
                        Manifest.permission.ACCESS_COARSE_LOCATION}, 1);
            }
        } else {
            handler.removeCallbacks(tick);
            handler.post(tick);
        }
        listen(compass);
        render();
    }

    @Override
    protected void onPause() {
        super.onPause();
        handler.removeCallbacks(tick);
        listen(false);
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        boolean granted = false;
        for (int r : results) granted |= r == PackageManager.PERMISSION_GRANTED;
        if (granted) {
            status = "Suche Standort...";
            handler.removeCallbacks(tick);
            handler.removeCallbacks(tick);
            handler.post(tick);
        } else {
            status = "Ohne Standortfreigabe geht es nicht. Bitte in den App-Einstellungen erlauben.";
        }
        render();
    }

    private void locate() {
        if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) return;
        LocationManager manager = getSystemService(LocationManager.class);
        // sofort mit der letzten bekannten Position (hoechstens 30 min alt) ...
        Location last = manager.getLastKnownLocation(LocationManager.FUSED_PROVIDER);
        if (last != null && location == null && System.currentTimeMillis() - last.getTime() < 1_800_000) use(last);
        // ... und auf eine frische warten
        manager.getCurrentLocation(LocationManager.FUSED_PROVIDER, null, getMainExecutor(), fresh -> {
            if (fresh != null) use(fresh);
            else if (location != null) use(location);
            else {
                status = "Kein Standort. Ist GPS eingeschaltet?";
                render();
            }
        });
    }

    private void use(Location l) {
        location = l;
        radar.lat = l.getLatitude();
        radar.lon = l.getLongitude();
        boolean stale = loadedAt == null || loadedAt.distanceTo(l) > 1000
                || System.currentTimeMillis() - loadedTime > 240_000;
        if (stale) load();
        radar.invalidate();
    }

    private void refresh(boolean manual) {
        if (manual && System.currentTimeMillis() - loadedTime > 30_000) loadedTime = 0;
        locate();
    }

    private void load() {
        if (busy || location == null) return;
        busy = true;
        loadedAt = location;
        loadedTime = System.currentTimeMillis();
        loadedWide = wide;
        if (data == null) status = "Lade Daten...";
        loader.load(location.getLatitude(), location.getLongitude(), wide, data);
        render();
    }

    private void loaded(Weather w, String message, boolean done) {
        status = message;
        if (w != null) {
            // Zwischenstaende ersetzen vorhandene vollstaendige Daten nicht
            if (done || data == null || !data.hasSurroundings()) {
                data = w;
                updated = new SimpleDateFormat("HH:mm", Locale.GERMANY).format(new Date());
            }
        } else {
            loadedTime = 0;   // bei Fehlern beim naechsten Mal wieder versuchen
            loadedWide = false;
        }
        if (done) {
            busy = false;
            vibrateIfNeeded();
            if (wide && !loadedWide && w != null) load();
        }
        render();
    }

    private void vibrateIfNeeded() {
        if (data == null) return;
        int m = data.minutesUntilRain();
        Weather.Front f = data.front();
        if (m < 0 && f != null) m = f.min;
        boolean soon = m >= 0 && m <= Weather.WARN_MIN;
        if (soon && !warned) {
            Vibrator v = getSystemService(Vibrator.class);
            v.vibrate(VibrationEffect.createWaveform(new long[]{0, 600, 300, 600}, -1));
        }
        warned = soon;
    }

    private void render() {
        radar.data = data;
        bars.data = data;
        bars.invalidate();
        renderRadar();
        if (data == null || data.center.length <= data.firstSlot()) {
            headline.setText(status.isEmpty() ? "Lade Daten..." : status);
            front.setText("");
            warnings.setText("");
            state.setText("");
            weather.setText("Lade Wetterdaten...");
            return;
        }
        int m = data.minutesUntilRain();
        Weather.Front f = data.front();
        int minutes = m < 0 && f != null ? f.min : m;
        if (minutes >= 0) {
            String when = m == 0 ? "jetzt" : (minutes == 0 ? "in Kürze" : "in ~" + minutes + " min");
            headline.setText(data.rainName(f) + " " + when);
            front.setText(f == null ? "" : "Front aus " + Weather.COMPASS[f.dir] + ", ~" + f.speed + " km/h");
        } else {
            headline.setText("Trocken");
            int[] near = data.nearestRain();
            if (!data.hasSurroundings()) front.setText(busy ? "Lade Umgebung..." : "Umgebung unvollständig");
            else if (near == null) front.setText("20 km Umkreis trocken");
            else front.setText((data.kindAt(Weather.now()) == 1 ? "Schnee " : "Regen ") + near[1] + " km " + Weather.COMPASS[near[0]]);
        }

        StringBuilder text = new StringBuilder();
        List<Weather.Warning> list = data.allWarnings();
        int level = 0;
        for (Weather.Warning w : list) {
            if (text.length() > 0) text.append('\n');
            text.append("⚠ ").append(w.text);
            level = Math.max(level, w.level);
        }
        warnings.setText(text);
        warnings.setTextColor(level >= 3 ? 0xFFFF4444 : (level == 2 ? 0xFFFF8800 : 0xFFFFFF00));
        state.setText((status.isEmpty() ? "Stand " + updated : status + " (Stand " + updated + ")")
                + " · " + data.source);
        renderWeather();
    }

    private void renderRadar() {
        radiusButton.setText(wide ? "50 km" : "20 km");
        mapButton.setText(radar.map ? "Karte an" : "Karte aus");
        compassButton.setText(compass ? "Kompass an" : "Kompass aus");
        if (data != null && data.times.length > 0) {
            int slot = Math.min(data.firstSlot() + radar.step, data.times.length - 1);
            String clock = new SimpleDateFormat("HH:mm", Locale.GERMANY).format(new Date((data.times[slot] - 900) * 1000));
            radarLabel.setText((radar.step == 0 ? "jetzt" : "um " + clock) + (busy ? " ..." : "")
                    + (data.source.equals("GeoSphere") ? "" : " · " + data.source));
        } else {
            radarLabel.setText(status);
        }
        radar.invalidate();
    }

    private static String fmt(Double v) { return v == null ? "--" : String.valueOf(Math.round(v)); }

    private void renderWeather() {
        if (!data.hasExtra) {
            weather.setText(busy ? "Lade Wetterdaten..." : "Keine Wetterdaten");
            return;
        }
        Double windKmh = data.wind == null ? null : data.wind * 3.6;
        Double gustKmh = data.gust == null ? null : data.gust * 3.6;
        String from = data.windDir == null ? ""
                : " aus " + Weather.COMPASS[(int) ((data.windDir + 11.25) / 22.5) % Weather.DIRS];
        Double v = data.visibility;
        String visibility = v == null ? "--" : (v < 1000 ? Math.round(v) + " m" : Math.round(v / 1000) + " km");
        Integer t = data.thunderMin;
        String storm = t == null ? "--" : (t < 0 ? "nein (3 h)" : "in " + t + " min");
        weather.setText("Temperatur: " + fmt(data.temp) + " °C\nGefühlt: " + fmt(data.feels()) + " °C\nWind: "
                + fmt(windKmh) + " km/h" + from + "\nBöen: " + fmt(gustKmh) + " km/h\nRegenrisiko: "
                + fmt(data.probability) + " %\nSicht: " + visibility + "\nGewitter: " + storm
                + "\n\nQuelle: " + data.extraSource);
    }

    private void listen(boolean on) {
        SensorManager manager = getSystemService(SensorManager.class);
        manager.unregisterListener(this);
        if (on && page == 1) {
            Sensor sensor = manager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
            if (sensor != null) manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI);
        }
        if (!compass && radar != null) {
            radar.heading = 0;
            radar.invalidate();
        }
    }

    @Override
    public void onSensorChanged(SensorEvent event) {
        float[] matrix = new float[9], angles = new float[3];
        SensorManager.getRotationMatrixFromVector(matrix, event.values);
        SensorManager.getOrientation(matrix, angles);
        float degrees = (float) Math.toDegrees(angles[0]);
        // magnetisch Nord -> geografisch Nord
        if (location != null) {
            degrees += new GeomagneticField((float) location.getLatitude(), (float) location.getLongitude(),
                    (float) location.getAltitude(), System.currentTimeMillis()).getDeclination();
        }
        if (Math.abs(((degrees - radar.heading + 540) % 360) - 180) > 2) {
            radar.heading = degrees;
            radar.invalidate();
        }
    }

    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) { }
}
