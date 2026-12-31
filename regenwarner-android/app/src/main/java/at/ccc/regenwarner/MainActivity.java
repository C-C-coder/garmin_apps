package at.ccc.regenwarner;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.pm.PackageManager;
import android.location.Location;
import android.location.LocationManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

public class MainActivity extends Activity {
    private static final long REFRESH = 300_000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private Loader loader;
    private Weather data;
    private Location location, loadedAt;
    private long loadedTime;
    private boolean busy, wide, loadedWide;
    private String status = "Suche Standort...", updated = "";
    private int page;

    private final Button[] tabs = new Button[3];
    private final View[] pages = new View[3];
    private TextView radarLabel;
    private WatchPage forecast, details;
    private RadarView radar;
    private SeekBar time;
    private Button radiusButton, watchButton;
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
        loader = new Loader(this::loaded, false);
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

    private LinearLayout column() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        return c;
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
        forecast = new WatchPage(this, false);
        forecast.setOnClickListener(v -> refresh(true));
        LinearLayout first = column();
        first.addView(forecast, new LinearLayout.LayoutParams(-1, 0, 1));
        watchButton = button(row(first), "", v -> chooseWatch());
        pages[0] = first;

        // Seite 2: Karte fuellt alles, Bedienung liegt unten darueber
        FrameLayout second = new FrameLayout(this);
        radar = new RadarView(this);
        second.addView(radar, new FrameLayout.LayoutParams(-1, -1));
        LinearLayout controls = column();
        controls.setBackgroundColor(0xB0000000);
        radarLabel = label(controls, 17, 0xFFFFFFFF);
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
        controls.addView(time, new LinearLayout.LayoutParams(-1, -2));
        LinearLayout keys = row(controls);
        button(keys, "−", v -> radar.zoomBy(0.67f));
        button(keys, "+", v -> radar.zoomBy(1.5f));
        button(keys, "Mitte", v -> radar.recenter());
        radiusButton = button(keys, "20 km", v -> {
            wide = !wide;
            radar.wide = wide;
            radar.recenter();
            // weite Punkte erst abfragen, wenn gewaehlt
            if (wide && !loadedWide) load();
            renderRadar();
        });
        controls.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            radar.covered = b - t;
            radar.invalidate();
        });
        second.addView(controls, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
        pages[1] = second;

        LinearLayout third = column();
        details = new WatchPage(this, true);
        third.addView(details, new LinearLayout.LayoutParams(-1, 0, 1));
        TextView info = label(third, 11, 0xFF777777);
        info.setGravity(Gravity.CENTER);
        info.setText("Daten: GeoSphere Austria und Open-Meteo.com, aufbereitet, CC BY 4.0. "
                + "Karte © OpenStreetMap-Mitwirkende. Kein amtlicher Warndienst, ohne Gewähr. "
                + "Dein Standort wird nur an diese Dienste gesendet.");
        pages[2] = third;
        for (View p : pages) content.addView(p, new LinearLayout.LayoutParams(-1, -1));

        LinearLayout nav = row(root);
        String[] names = {"Vorhersage", "Radar", "Wetter"};
        for (int i = 0; i < 3; i++) {
            int n = i;
            tabs[i] = button(nav, names[i], v -> show(n));
        }
        setContentView(root);
    }

    private void show(int n) {
        for (int i = 0; i < 3; i++) {
            pages[i].setVisibility(i == n ? View.VISIBLE : View.GONE);
            tabs[i].setAlpha(i == n ? 1f : 0.5f);
        }
    }

    private void chooseWatch() {
        if (WatchService.until(this) > 0) {
            WatchService.stop(this);
            renderWatch();
            return;
        }
        if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION}, 1);
            return;
        }
        if (android.os.Build.VERSION.SDK_INT >= 33
                && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 2);
            return;
        }
        int[] hours = {1, 2, 4, 8, 12};
        String[] names = {"1 Stunde", "2 Stunden", "4 Stunden", "8 Stunden", "12 Stunden"};
        new AlertDialog.Builder(this)
                .setTitle("Wie lange überwachen?")
                .setItems(names, (dialog, which) -> {
                    WatchService.start(this, hours[which]);
                    // der Dienst merkt sich das Ende gleich nach dem Start
                    handler.postDelayed(this::renderWatch, 500);
                })
                .show();
    }

    private void renderWatch() {
        long until = WatchService.until(this);
        watchButton.setText(until == 0 ? "Im Hintergrund warnen..."
                : "Überwachung bis " + new SimpleDateFormat("HH:mm", Locale.GERMANY).format(new Date(until))
                + " – beenden");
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
        render();
    }

    @Override
    protected void onPause() {
        super.onPause();
        handler.removeCallbacks(tick);
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        if (code == 2) {
            if (results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) chooseWatch();
            return;
        }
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
            if (wide && !loadedWide && w != null) load();
        }
        render();
    }

    private void render() {
        radar.data = data;
        for (WatchPage page : new WatchPage[]{forecast, details}) {
            page.data = data;
            page.status = status;
            page.updated = updated;
            page.busy = busy;
            page.invalidate();
        }
        renderRadar();
        renderWatch();
    }

    private void renderRadar() {
        radiusButton.setText(wide ? "50 km" : "20 km");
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
}
