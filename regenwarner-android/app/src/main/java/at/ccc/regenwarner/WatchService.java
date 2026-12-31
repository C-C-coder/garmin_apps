package at.ccc.regenwarner;

import android.Manifest;
import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.location.Location;
import android.location.LocationManager;
import android.os.IBinder;
import android.os.PowerManager;
import android.os.SystemClock;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/** Ueberwachung bei geschlossener App: alle 10 Minuten pruefen und bei Regen benachrichtigen. */
public class WatchService extends Service {
    private static final long INTERVAL = 600_000;
    private static final String CHECK = "at.ccc.regenwarner.CHECK", STOP = "at.ccc.regenwarner.STOP";
    private static final String STATUS = "laufend", ALERT = "alert";

    // false nach Update oder wenn Android die App beendet hat
    private static boolean running;

    private Loader loader;
    private Weather last;
    private PowerManager.WakeLock lock;
    private long until;
    private boolean rainReported;
    private final Set<String> reported = new HashSet<>();

    /** Ende der laufenden Ueberwachung in ms, 0 = aus */
    static long until(Context c) {
        long until = c.getSharedPreferences("watch", MODE_PRIVATE).getLong("until", 0);
        return running && until > System.currentTimeMillis() ? until : 0;
    }

    static void start(Context c, int hours) {
        c.startForegroundService(new Intent(c, WatchService.class).putExtra("hours", hours));
    }

    static void stop(Context c) {
        c.getSharedPreferences("watch", MODE_PRIVATE).edit().remove("until").apply();
        c.stopService(new Intent(c, WatchService.class));
    }

    private final BroadcastReceiver receiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (STOP.equals(intent.getAction())) stop(context);
            else check();
        }
    };

    @Override
    public void onCreate() {
        super.onCreate();
        NotificationManager manager = getSystemService(NotificationManager.class);
        manager.deleteNotificationChannel("status");
        NotificationChannel running = new NotificationChannel(STATUS, "Überwachung läuft",
                NotificationManager.IMPORTANCE_LOW);
        running.setShowBadge(false);
        manager.createNotificationChannel(running);
        NotificationChannel alert = new NotificationChannel(ALERT, "Regen und Warnungen",
                NotificationManager.IMPORTANCE_HIGH);
        alert.enableVibration(true);
        alert.setVibrationPattern(new long[]{0, 600, 300, 600});
        manager.createNotificationChannel(alert);
        lock = getSystemService(PowerManager.class)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "regenwarner:check");
        lock.setReferenceCounted(false);
        loader = new Loader(this::loaded, true);
        IntentFilter filter = new IntentFilter(CHECK);
        filter.addAction(STOP);
        if (android.os.Build.VERSION.SDK_INT >= 33) registerReceiver(receiver, filter, RECEIVER_NOT_EXPORTED);
        else registerReceiver(receiver, filter);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        until = System.currentTimeMillis() + intent.getIntExtra("hours", 1) * 3_600_000L;
        SharedPreferences.Editor edit = getSharedPreferences("watch", MODE_PRIVATE).edit();
        edit.putLong("until", until).apply();
        rainReported = false;
        reported.clear();
        running = true;
        startForeground(1, status("Erste Prüfung läuft..."), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
        check();
        return START_NOT_STICKY;
    }

    private static String clock(long ms) {
        return new SimpleDateFormat("HH:mm", Locale.GERMANY).format(new Date(ms));
    }

    private PendingIntent action(String name) {
        return PendingIntent.getBroadcast(this, 0, new Intent(name).setPackage(getPackageName()),
                PendingIntent.FLAG_IMMUTABLE);
    }

    private PendingIntent open() {
        return PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
    }

    private Notification status(String text) {
        return new Notification.Builder(this, STATUS)
                .setSmallIcon(android.R.drawable.ic_menu_compass)
                .setContentTitle("Regenwarner aktiv bis " + clock(until))
                .setContentText(text)
                .setContentIntent(open())
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .addAction(new Notification.Action.Builder(null, "Beenden", action(STOP)).build())
                .build();
    }

    private void alert(int id, String title, String text) {
        getSystemService(NotificationManager.class).notify(id, new Notification.Builder(this, ALERT)
                .setSmallIcon(android.R.drawable.ic_dialog_alert)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(open())
                .setAutoCancel(true)
                .build());
    }

    private void check() {
        if (System.currentTimeMillis() >= until) {
            alert(3, "Überwachung beendet", "Die gewählte Zeit ist abgelaufen.");
            stop(this);
            return;
        }
        lock.acquire(90_000);
        // naechste Pruefung gleich einplanen, damit ein Fehler die Kette nicht abreisst
        long next = Math.min(INTERVAL, until - System.currentTimeMillis());
        AlarmManager alarms = getSystemService(AlarmManager.class);
        long at = SystemClock.elapsedRealtime() + next;
        if (alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, action(CHECK));
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, action(CHECK));
        }
        if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            failed("Keine Standortfreigabe");
            return;
        }
        LocationManager manager = getSystemService(LocationManager.class);
        manager.getCurrentLocation(LocationManager.FUSED_PROVIDER, null, getMainExecutor(), fresh -> {
            Location l = fresh != null ? fresh : manager.getLastKnownLocation(LocationManager.FUSED_PROVIDER);
            if (l == null) failed("Kein Standort");
            else loader.load(l.getLatitude(), l.getLongitude(), false, last);
        });
    }

    private void failed(String why) {
        if (until(this) == 0) return;
        getSystemService(NotificationManager.class).notify(1,
                status(why + " (" + clock(System.currentTimeMillis()) + "), neuer Versuch folgt"));
        if (lock.isHeld()) lock.release();
    }

    private void loaded(Weather data, String message, boolean done) {
        if (!done || until(this) == 0) return;
        if (data == null) {
            failed(message);
            return;
        }
        last = data;
        int minutes = data.expectedIn();
        boolean soon = minutes >= 0 && minutes <= Weather.WARN_MIN;
        Weather.Front front = data.front();
        if (soon && !rainReported) {
            alert(2, data.rainName(front) + (minutes == 0 ? " jetzt" : " in ~" + minutes + " min"),
                    front == null ? "An deinem Standort" : "Front aus " + Weather.COMPASS[front.dir]);
        }
        rainReported = soon;

        // neue amtliche Warnungen und Gewitterhinweis je einmal melden
        for (Weather.Warning w : data.allWarnings()) {
            boolean important = w.text.startsWith("Amtliche") || w.text.startsWith("Gewitter")
                    || w.text.startsWith("Glatteis");
            // "ab" und "bis" derselben Warnung gelten als eine
            String key = w.text.replaceAll(" (ab|bis) .*", "") + w.level;
            if (important && reported.add(key)) alert(10 + Math.abs(key.hashCode() % 1000), w.text, "Regenwarner");
        }

        String now = soon ? "Niederschlag " + (minutes == 0 ? "jetzt" : "in ~" + minutes + " min")
                : "Nächste Stunde trocken";
        getSystemService(NotificationManager.class).notify(1,
                status(now + " · geprüft " + clock(System.currentTimeMillis()) + " · " + data.source));
        if (lock.isHeld()) lock.release();
    }

    @Override
    public void onDestroy() {
        running = false;
        getSystemService(AlarmManager.class).cancel(action(CHECK));
        unregisterReceiver(receiver);
        if (lock.isHeld()) lock.release();
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) { return null; }
}
