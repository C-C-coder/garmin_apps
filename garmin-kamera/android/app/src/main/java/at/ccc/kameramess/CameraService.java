package at.ccc.kameramess;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ContentValues;
import android.content.Intent;
import android.content.SharedPreferences;
import android.hardware.camera2.CameraCharacteristics;
import android.net.Uri;
import android.graphics.Bitmap;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.MediaStore;
import android.view.OrientationEventListener;
import android.view.Surface;

import androidx.annotation.OptIn;
import androidx.camera.camera2.interop.Camera2CameraInfo;
import androidx.camera.camera2.interop.ExperimentalCamera2Interop;
import androidx.camera.core.Camera;
import androidx.camera.core.CameraInfo;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.FocusMeteringAction;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageCapture;
import androidx.camera.core.ImageCaptureException;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.MeteringPoint;
import androidx.camera.core.SurfaceOrientedMeteringPointFactory;
import androidx.camera.core.ZoomState;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.core.content.ContextCompat;
import androidx.lifecycle.LifecycleService;

import com.garmin.android.connectiq.ConnectIQ;
import com.garmin.android.connectiq.IQApp;
import com.garmin.android.connectiq.IQDevice;
import com.google.common.util.concurrent.ListenableFuture;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Haelt Kamera und Uhrenverbindung am Laufen, auch bei dunklem Bildschirm. */
public class CameraService extends LifecycleService {
    static final String[] SIZE_NAMES = {"schnell (64)", "normal (80)", "scharf (112)"};
    private static final int[] LONG_SIDE = {64, 80, 112};
    private static final String APP_ID = "7b3e1c52a9d44f0e8c6a2d91f4b7e305";

    static volatile String status = "Gestoppt. 'Start' drücken.";
    static volatile boolean running;
    static volatile boolean front;
    static volatile boolean color = true;
    static volatile int size = 1;
    static volatile Uri lastPhoto;
    private static final long IDLE_STOP_MS = 15 * 60 * 1000L;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ExecutorService analysisThread = Executors.newSingleThreadExecutor();
    private final IQApp app = new IQApp(APP_ID);
    private ConnectIQ ciq;
    private IQDevice device;
    private PowerManager.WakeLock wakeLock;
    private OrientationEventListener orientation;
    private Camera camera;
    private ImageCapture capture;
    private ImageAnalysis analysis;
    private int rotation = Surface.ROTATION_0;
    private volatile int frameRotation = 90;
    private volatile boolean wantFrame;
    private boolean watchActive;
    private boolean shooting;
    private int seq;
    private int misses;
    private int zoom = 10;
    private int light = 0;
    private int flash = 0;
    private boolean torch;
    private boolean wideLens;
    private CameraSelector wide;
    private int shotsLeft;
    private int shotsSaved;

    private final Runnable idleStop = this::stopSelf;

    static void load(SharedPreferences p) {
        front = p.getBoolean("front", false);
        color = p.getBoolean("color", true);
        size = p.getInt("size", 1);
    }

    static void save(SharedPreferences p) {
        p.edit().putBoolean("front", front).putBoolean("color", color).putInt("size", size).apply();
    }

    private void persist() {
        save(getSharedPreferences("kamera", MODE_PRIVATE));
    }

    private final Runnable timeout = () -> {
        if (++misses >= 3) {
            watchActive = false;
            status = "Uhr antwortet nicht. Uhren-App öffnen.";
        } else {
            requestFrame();
        }
    };

    @Override
    public void onCreate() {
        super.onCreate();
        NotificationManager manager = getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel("cam", "Kamera", NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this, 1,
                new Intent(this, CameraService.class).setAction("stop"), PendingIntent.FLAG_IMMUTABLE);
        startForeground(1, new Notification.Builder(this, "cam")
                .setContentTitle("Garmin Kamera läuft")
                .setContentText("Antippen zum Einstellen oder Stoppen")
                .setSmallIcon(android.R.drawable.ic_menu_camera)
                .setContentIntent(open)
                .addAction(new Notification.Action.Builder(null, "Stoppen", stop).build())
                .build());
        running = true;
        load(getSharedPreferences("kamera", MODE_PRIVATE));
        handler.postDelayed(idleStop, IDLE_STOP_MS);
        status = "Starte...";
        wakeLock = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "kamera:dienst");
        wakeLock.acquire(4 * 60 * 60 * 1000L);

        orientation = new OrientationEventListener(this) {
            @Override
            public void onOrientationChanged(int degrees) {
                if (degrees == ORIENTATION_UNKNOWN) return;
                rotation = degrees >= 45 && degrees < 135 ? Surface.ROTATION_270
                        : degrees >= 135 && degrees < 225 ? Surface.ROTATION_180
                        : degrees >= 225 && degrees < 315 ? Surface.ROTATION_90
                        : Surface.ROTATION_0;
                if (analysis != null) analysis.setTargetRotation(rotation);
                if (capture != null) capture.setTargetRotation(rotation);
            }
        };
        orientation.enable();
        startCamera();
        startWatch();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        super.onStartCommand(intent, flags, startId);
        if (intent != null && "camera".equals(intent.getAction())) switchCamera();
        if (intent != null && "stop".equals(intent.getAction())) stopSelf();
        return START_NOT_STICKY;
    }

    private void switchCamera() {
        wideLens = false;
        torch = false;
        zoom = 10;
        startCamera();
    }

    /** Eigene Weitwinkel-Kamera suchen, falls die Hauptkamera nicht unter 1x zoomen kann. */
    @OptIn(markerClass = ExperimentalCamera2Interop.class)
    private CameraSelector findWide(ProcessCameraProvider provider) {
        CameraInfo best = null;
        float main = 0;
        float shortest = Float.MAX_VALUE;
        for (CameraInfo info : provider.getAvailableCameraInfos()) {
            Camera2CameraInfo c = Camera2CameraInfo.from(info);
            Integer facing = c.getCameraCharacteristic(CameraCharacteristics.LENS_FACING);
            float[] focal = c.getCameraCharacteristic(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS);
            if (facing == null || facing != CameraCharacteristics.LENS_FACING_BACK || focal == null) continue;
            if (main == 0) main = focal[0];
            if (focal[0] < shortest) {
                shortest = focal[0];
                best = info;
            }
        }
        if (best == null || shortest > main * 0.8f) return null;
        CameraInfo chosen = best;
        return new CameraSelector.Builder()
                .addCameraFilter(list -> list.contains(chosen)
                        ? Collections.singletonList(chosen) : Collections.<CameraInfo>emptyList())
                .build();
    }

    private void startCamera() {
        ListenableFuture<ProcessCameraProvider> future = ProcessCameraProvider.getInstance(this);
        future.addListener(() -> {
            try {
                ProcessCameraProvider provider = future.get();
                provider.unbindAll();
                analysis = new ImageAnalysis.Builder()
                        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .setTargetRotation(rotation)
                        .build();
                analysis.setAnalyzer(analysisThread, this::analyze);
                capture = new ImageCapture.Builder()
                        .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                        .setTargetRotation(rotation)
                        .build();
                wide = front ? null : findWide(provider);
                CameraSelector selector = front ? CameraSelector.DEFAULT_FRONT_CAMERA
                        : wideLens && wide != null ? wide : CameraSelector.DEFAULT_BACK_CAMERA;
                camera = provider.bindToLifecycle(this, selector, analysis, capture);
                if (!wideLens) applyZoom();
                applyLight();
                applyFlash();
            } catch (Exception e) {
                status = "Kamerafehler: " + e.getMessage();
            }
        }, ContextCompat.getMainExecutor(this));
    }

    private void applyFlash() {
        if (capture == null || camera == null) return;
        capture.setFlashMode(flash == 1 ? ImageCapture.FLASH_MODE_AUTO
                : flash == 2 ? ImageCapture.FLASH_MODE_ON : ImageCapture.FLASH_MODE_OFF);
        if (camera.getCameraInfo().hasFlashUnit()) {
            camera.getCameraControl().enableTorch(torch);
        } else {
            torch = false;
        }
    }

    private float minZoom() {
        ZoomState state = camera == null ? null : camera.getCameraInfo().getZoomState().getValue();
        return state == null ? 1f : state.getMinZoomRatio();
    }

    private List<Integer> zoomSteps() {
        List<Integer> steps = new ArrayList<>();
        ZoomState state = camera == null ? null : camera.getCameraInfo().getZoomState().getValue();
        float max = state == null ? 3f : state.getMaxZoomRatio();
        if (!wideLens && minZoom() < 0.95f) steps.add(Math.max(6, Math.round(minZoom() * 10)));
        else if (wide != null) steps.add(6);
        steps.add(10);
        if (max >= 2f) steps.add(20);
        if (max >= 3f) steps.add(30);
        return steps;
    }

    private void setZoom(int value) {
        boolean wantWideLens = value < 10 && wide != null && (wideLens || minZoom() >= 0.95f);
        zoom = value;
        if (wantWideLens != wideLens) {
            wideLens = wantWideLens;
            startCamera();
        } else if (!wideLens) {
            applyZoom();
        }
    }

    private void applyZoom() {
        if (camera == null) return;
        ZoomState state = camera.getCameraInfo().getZoomState().getValue();
        float ratio = zoom / 10f;
        if (state != null) ratio = Math.max(state.getMinZoomRatio(), Math.min(state.getMaxZoomRatio(), ratio));
        camera.getCameraControl().setZoomRatio(ratio);
        zoom = Math.round(ratio * 10);
    }

    private void applyLight() {
        if (camera == null) return;
        int upper = camera.getCameraInfo().getExposureState().getExposureCompensationRange().getUpper();
        int lower = camera.getCameraInfo().getExposureState().getExposureCompensationRange().getLower();
        int index = Math.max(lower, Math.min(upper, Math.round(light * upper / 2f)));
        camera.getCameraControl().setExposureCompensationIndex(index);
    }

    /** x und y in 0..1 bezogen auf das Bild, wie es auf der Uhr zu sehen ist. */
    private void focus(float x, float y) {
        if (camera == null || analysis == null) return;
        if (front) x = 1 - x;
        int r = frameRotation;
        float bx = r == 90 ? y : r == 180 ? 1 - x : r == 270 ? 1 - y : x;
        float by = r == 90 ? 1 - x : r == 180 ? 1 - y : r == 270 ? x : y;
        MeteringPoint point = new SurfaceOrientedMeteringPointFactory(1f, 1f, analysis).createPoint(bx, by);
        camera.getCameraControl().startFocusAndMetering(new FocusMeteringAction.Builder(point).build());
    }

    private void analyze(ImageProxy image) {
        try {
            int degrees = image.getImageInfo().getRotationDegrees();
            frameRotation = degrees;
            if (!wantFrame) return;
            wantFrame = false;
            Bitmap bitmap = image.toBitmap();
            int bw = bitmap.getWidth();
            int bh = bitmap.getHeight();
            int[] source = new int[bw * bh];
            bitmap.getPixels(source, 0, bw, 0, 0, bw, bh);
            boolean sideways = degrees == 90 || degrees == 270;
            int rw = sideways ? bh : bw;
            int rh = sideways ? bw : bh;
            int longSide = LONG_SIDE[size];
            int w = rw >= rh ? longSide : Math.round((float) longSide * rw / rh);
            int h = rh > rw ? longSide : Math.round((float) longSide * rh / rw);
            boolean useColor = color;
            boolean mirror = front;
            StringBuilder data = new StringBuilder(w * h);
            for (int y = 0; y < h; y++) {
                for (int x = 0; x < w; x++) {
                    int red = 0, green = 0, blue = 0;
                    // 3x3 Stichproben je Zielpixel mitteln
                    for (int j = 0; j < 3; j++) {
                        for (int i = 0; i < 3; i++) {
                            float u = (x + (i + 0.5f) / 3) / w;
                            float v = (y + (j + 0.5f) / 3) / h;
                            if (mirror) u = 1 - u;
                            float su = degrees == 90 ? v : degrees == 180 ? 1 - u : degrees == 270 ? 1 - v : u;
                            float sv = degrees == 90 ? 1 - u : degrees == 180 ? 1 - v : degrees == 270 ? u : v;
                            int p = source[Math.min(bh - 1, (int) (sv * bh)) * bw + Math.min(bw - 1, (int) (su * bw))];
                            red += (p >> 16) & 255;
                            green += (p >> 8) & 255;
                            blue += p & 255;
                        }
                    }
                    red /= 9;
                    green /= 9;
                    blue /= 9;
                    int value = useColor
                            ? ((red + 42) / 85) << 4 | ((green + 42) / 85) << 2 | ((blue + 42) / 85)
                            : (red * 30 + green * 59 + blue * 11) / 100 >> 2;
                    data.append((char) (48 + value));
                }
            }
            handler.post(() -> sendFrame(w, h, useColor, data.toString()));
        } finally {
            image.close();
        }
    }

    private void requestFrame() {
        handler.removeCallbacks(timeout);
        if (watchActive && !shooting) {
            wantFrame = true;
            handler.postDelayed(timeout, 10000);
        }
    }

    private void sendFrame(int w, int h, boolean useColor, String data) {
        if (!watchActive || shooting) return;
        Map<String, Object> frame = new HashMap<>();
        frame.put("t", "f");
        frame.put("s", ++seq);
        frame.put("w", w);
        frame.put("h", h);
        frame.put("c", useColor ? 1 : 0);
        frame.put("d", data);
        frame.put("z", zoom);
        frame.put("b", light);
        frame.put("zs", zoomSteps());
        frame.put("f", front ? 1 : 0);
        frame.put("fl", flash);
        frame.put("to", torch ? 1 : 0);
        frame.put("sz", size);
        send(frame);
    }

    private void shoot(int count) {
        if (shooting) return;
        shooting = true;
        shotsLeft = Math.max(1, Math.min(5, count));
        shotsSaved = 0;
        handler.removeCallbacks(timeout);
        takeNext();
    }

    private void takeNext() {
        if (capture == null || !running) {
            finishShot("err");
            return;
        }
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, "garmin_" + System.currentTimeMillis() + ".jpg");
        values.put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg");
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, "DCIM/GarminKamera");
        ImageCapture.OutputFileOptions options = new ImageCapture.OutputFileOptions.Builder(
                getContentResolver(), MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values).build();
        capture.takePicture(options, ContextCompat.getMainExecutor(this), new ImageCapture.OnImageSavedCallback() {
            @Override
            public void onImageSaved(ImageCapture.OutputFileResults results) {
                lastPhoto = results.getSavedUri();
                shotsSaved++;
                if (--shotsLeft > 0) takeNext();
                else finishShot("saved");
            }

            @Override
            public void onError(ImageCaptureException e) {
                status = "Foto fehlgeschlagen: " + e.getMessage();
                finishShot("err");
            }
        });
    }

    private void finishShot(String result) {
        shooting = false;
        Map<String, Object> message = new HashMap<>();
        message.put("t", result);
        message.put("n", shotsSaved);
        send(message);
        handler.postDelayed(this::requestFrame, 700);
    }

    private void startWatch() {
        ciq = ConnectIQ.getInstance(this, ConnectIQ.IQConnectType.WIRELESS);
        ciq.initialize(this, false, new ConnectIQ.ConnectIQListener() {
            @Override
            public void onSdkReady() {
                findWatch();
            }

            @Override
            public void onInitializeError(ConnectIQ.IQSdkErrorStatus error) {
                status = "Garmin-Fehler: " + error;
            }

            @Override
            public void onSdkShutDown() {
                watchActive = false;
            }
        });
    }

    private void findWatch() {
        if (!running) return;
        try {
            List<IQDevice> devices = ciq.getConnectedDevices();
            if (devices == null || devices.isEmpty()) {
                status = "Keine Uhr verbunden. Garmin Connect prüfen.";
                handler.postDelayed(this::findWatch, 5000);
                return;
            }
            device = devices.get(0);
            ciq.registerForAppEvents(device, app, (d, a, messages, s) -> handler.post(() -> {
                for (Object m : messages) onWatch(m);
            }));
            status = "Bereit. Uhren-App öffnen.";
        } catch (Exception e) {
            status = "Fehler: " + e.getMessage();
            handler.postDelayed(this::findWatch, 5000);
        }
    }

    private static int number(Map<?, ?> m, String key) {
        Object v = m.get(key);
        return v instanceof Number ? ((Number) v).intValue() : 0;
    }

    private void onWatch(Object message) {
        if (!running || !(message instanceof Map)) return;
        Map<?, ?> m = (Map<?, ?>) message;
        Object type = m.get("t");
        misses = 0;
        handler.removeCallbacks(idleStop);
        handler.postDelayed(idleStop, IDLE_STOP_MS);
        if ("hi".equals(type)) {
            watchActive = true;
            status = "Verbunden.";
            requestFrame();
        } else if ("bye".equals(type)) {
            watchActive = false;
            handler.removeCallbacks(timeout);
            status = "Uhren-App geschlossen.";
        } else if ("a".equals(type) && number(m, "s") == seq) {
            watchActive = true;
            requestFrame();
        } else if ("shot".equals(type)) {
            shoot(number(m, "n"));
        } else if ("zoom".equals(type)) {
            setZoom(number(m, "v"));
        } else if ("light".equals(type)) {
            light = number(m, "v");
            applyLight();
        } else if ("set".equals(type)) {
            change(String.valueOf(m.get("k")), number(m, "v"));
        } else if ("focus".equals(type)) {
            focus(number(m, "x") / 1000f, number(m, "y") / 1000f);
        }
    }

    private void change(String key, int value) {
        switch (key) {
            case "cam":
                front = value == 1;
                switchCamera();
                break;
            case "flash":
                flash = Math.max(0, Math.min(2, value));
                applyFlash();
                break;
            case "torch":
                torch = value == 1;
                applyFlash();
                break;
            case "size":
                size = Math.max(0, Math.min(2, value));
                break;
            case "color":
                color = value == 1;
                break;
            default:
                return;
        }
        persist();
    }

    private void send(Map<String, Object> message) {
        if (device == null) return;
        try {
            ciq.sendMessage(device, app, message, (d, a, s) -> {
                if (s != ConnectIQ.IQMessageStatus.SUCCESS) status = "Senden: " + s;
            });
        } catch (Exception e) {
            status = "Fehler: " + e.getMessage();
        }
    }

    @Override
    public void onDestroy() {
        running = false;
        watchActive = false;
        handler.removeCallbacksAndMessages(null);
        orientation.disable();
        if (wakeLock.isHeld()) wakeLock.release();
        try {
            ciq.shutdown(this);
        } catch (Exception ignored) {
        }
        analysisThread.shutdown();
        status = "Gestoppt. 'Start' drücken.";
        super.onDestroy();
    }
}
