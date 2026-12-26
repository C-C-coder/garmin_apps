package at.ccc.kameramess;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.garmin.android.connectiq.ConnectIQ;
import com.garmin.android.connectiq.IQApp;
import com.garmin.android.connectiq.IQDevice;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Schickt Testbilder an die Uhr und misst, wie schnell sie bestaetigt werden. */
public class MainActivity extends Activity {
    private static final String APP_ID = "7b3e1c52a9d44f0e8c6a2d91f4b7e305";
    private static final int[][] SIZES = {{40, 30}, {64, 48}, {80, 60}};
    private static final long TIMEOUT_MS = 10000;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final IQApp app = new IQApp(APP_ID);
    private final List<Long> times = new ArrayList<>();
    private ConnectIQ ciq;
    private IQDevice device;
    private TextView status;
    private TextView result;
    private boolean ready;
    private boolean running;
    private int size = 0;
    private int seq = 0;
    private int lost = 0;
    private long sentAt;

    private final Runnable timeout = () -> {
        lost++;
        sendFrame();
    };

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(48, 96, 48, 48);
        status = text(root, "Verbinde mit Garmin Connect...");
        button(root, "Uhr suchen", () -> findDevice());
        button(root, "Start / Stopp", () -> toggle());
        button(root, "Bildgroesse wechseln", () -> {
            size = (size + 1) % SIZES.length;
            times.clear();
            showResult(0);
        });
        result = text(root, "");
        setContentView(root);
        showResult(0);

        ciq = ConnectIQ.getInstance(this, ConnectIQ.IQConnectType.WIRELESS);
        ciq.initialize(this, true, new ConnectIQ.ConnectIQListener() {
            @Override
            public void onSdkReady() {
                ready = true;
                findDevice();
            }

            @Override
            public void onInitializeError(ConnectIQ.IQSdkErrorStatus error) {
                status.setText("Garmin-Fehler: " + error);
            }

            @Override
            public void onSdkShutDown() {
                ready = false;
            }
        });
    }

    private TextView text(LinearLayout root, String value) {
        TextView view = new TextView(this);
        view.setTextSize(18);
        view.setPadding(0, 24, 0, 24);
        view.setText(value);
        root.addView(view);
        return view;
    }

    private void button(LinearLayout root, String label, Runnable action) {
        Button b = new Button(this);
        b.setText(label);
        b.setOnClickListener(v -> action.run());
        root.addView(b);
    }

    private void findDevice() {
        if (!ready) return;
        try {
            List<IQDevice> devices = ciq.getConnectedDevices();
            if (devices == null || devices.isEmpty()) {
                status.setText("Keine Uhr verbunden. Garmin Connect oeffnen, dann 'Uhr suchen'.");
                return;
            }
            device = devices.get(0);
            ciq.registerForAppEvents(device, app, (d, a, messages, s) -> handler.post(() -> {
                for (Object m : messages) onWatch(m);
            }));
            status.setText("Uhr: " + device.getFriendlyName() + ". Uhren-App oeffnen, dann Start.");
        } catch (Exception e) {
            status.setText("Fehler: " + e);
        }
    }

    private void onWatch(Object message) {
        if (!(message instanceof Map)) return;
        Map<?, ?> m = (Map<?, ?>) message;
        Object type = m.get("t");
        if ("shot".equals(type)) {
            Map<String, Object> ok = new HashMap<>();
            ok.put("t", "ok");
            send(ok);
        } else if ("a".equals(type) && running) {
            Object s = m.get("s");
            if (s instanceof Number && ((Number) s).intValue() == seq) {
                handler.removeCallbacks(timeout);
                long now = SystemClock.elapsedRealtime();
                times.add(now);
                if (times.size() > 11) times.remove(0);
                showResult(now - sentAt);
                sendFrame();
            }
        }
    }

    private void toggle() {
        if (device == null) {
            findDevice();
            return;
        }
        running = !running;
        handler.removeCallbacks(timeout);
        times.clear();
        if (running) {
            lost = 0;
            sendFrame();
        }
    }

    private void sendFrame() {
        if (!running) return;
        int w = SIZES[size][0];
        int h = SIZES[size][1];
        seq++;
        int[] packed = new int[w * h / 16];
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int i = y * w + x;
                int gray = ((x + seq * 4) / 8 + y / 12) & 3;
                packed[i / 16] |= gray << ((i % 16) * 2);
            }
        }
        List<Integer> data = new ArrayList<>(packed.length);
        for (int v : packed) data.add(v);
        Map<String, Object> frame = new HashMap<>();
        frame.put("t", "f");
        frame.put("s", seq);
        frame.put("w", w);
        frame.put("h", h);
        frame.put("d", data);
        sentAt = SystemClock.elapsedRealtime();
        handler.postDelayed(timeout, TIMEOUT_MS);
        send(frame);
    }

    private void send(Map<String, Object> message) {
        try {
            ciq.sendMessage(device, app, message, (d, a, s) -> {
                if (s != ConnectIQ.IQMessageStatus.SUCCESS) {
                    handler.post(() -> status.setText("Senden: " + s));
                }
            });
        } catch (Exception e) {
            status.setText("Fehler: " + e);
        }
    }

    private void showResult(long lastMs) {
        String rate = "--";
        if (times.size() > 1) {
            double span = times.get(times.size() - 1) - times.get(0);
            rate = String.format("%.2f", (times.size() - 1) * 1000.0 / span);
        }
        result.setText("Bildgroesse: " + SIZES[size][0] + " x " + SIZES[size][1]
                + "\nBilder pro Sekunde: " + rate
                + "\nLetztes Bild: " + lastMs + " ms"
                + "\nVerloren: " + lost);
    }

    @Override
    protected void onDestroy() {
        running = false;
        handler.removeCallbacks(timeout);
        try {
            if (ciq != null) ciq.shutdown(this);
        } catch (Exception ignored) {
        }
        super.onDestroy();
    }
}
