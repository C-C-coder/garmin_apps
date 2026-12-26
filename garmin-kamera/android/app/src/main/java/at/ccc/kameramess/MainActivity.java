package at.ccc.kameramess;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Toast;
import android.widget.TextView;

/** Bedienoberflaeche: Dienst starten und stoppen, Kamera und Vorschau einstellen. */
public class MainActivity extends Activity {
    private final Handler handler = new Handler(Looper.getMainLooper());
    private TextView status;
    private Button camera;
    private Button size;
    private Button color;

    private final Runnable refresh = new Runnable() {
        @Override
        public void run() {
            status.setText(CameraService.status);
            camera.setText("Kamera: " + (CameraService.front ? "Front" : "Rück"));
            size.setText("Vorschau: " + CameraService.SIZE_NAMES[CameraService.size]);
            color.setText(CameraService.color ? "Farbe" : "Graustufen");
            handler.postDelayed(this, 500);
        }
    };

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        CameraService.load(getSharedPreferences("kamera", MODE_PRIVATE));
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(48, 96, 48, 48);
        status = new TextView(this);
        status.setTextSize(18);
        status.setPadding(0, 24, 0, 48);
        root.addView(status);
        button(root, "Start", this::startCamera);
        button(root, "Stopp", () -> stopService(new Intent(this, CameraService.class)));
        camera = button(root, "", () -> {
            CameraService.front = !CameraService.front;
            CameraService.save(getSharedPreferences("kamera", MODE_PRIVATE));
            command("camera");
        });
        size = button(root, "", () -> {
            CameraService.size = (CameraService.size + 1) % CameraService.SIZE_NAMES.length;
            CameraService.save(getSharedPreferences("kamera", MODE_PRIVATE));
        });
        color = button(root, "", () -> {
            CameraService.color = !CameraService.color;
            CameraService.save(getSharedPreferences("kamera", MODE_PRIVATE));
        });
        button(root, "Letztes Foto ansehen", this::showLast);
        TextView help = new TextView(this);
        help.setPadding(0, 48, 0, 0);
        help.setTextSize(15);
        help.setText("So geht's: Hier 'Start', dann auf der Uhr 'Garmin Kamera' öffnen. "
                + "Das Handy darf danach dunkel sein.\n\nUhr: START Foto · UP Zoom · DOWN Helligkeit · "
                + "UP halten oder nach links wischen Menü · Bild antippen Fokus");
        root.addView(help);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(root);
        setContentView(scroll);
    }

    private Button button(LinearLayout root, String label, Runnable action) {
        Button b = new Button(this);
        b.setText(label);
        b.setOnClickListener(v -> action.run());
        root.addView(b);
        return b;
    }

    private void command(String action) {
        if (CameraService.running) {
            startService(new Intent(this, CameraService.class).setAction(action));
        }
    }

    private void showLast() {
        if (CameraService.lastPhoto == null) {
            Toast.makeText(this, "Noch kein Foto seit dem Start", Toast.LENGTH_SHORT).show();
            return;
        }
        try {
            startActivity(new Intent(Intent.ACTION_VIEW)
                    .setDataAndType(CameraService.lastPhoto, "image/jpeg")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (Exception e) {
            Toast.makeText(this, "Foto liegt in der Galerie unter GarminKamera", Toast.LENGTH_LONG).show();
        }
    }

    private void startCamera() {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            String[] wanted = Build.VERSION.SDK_INT >= 33
                    ? new String[]{Manifest.permission.CAMERA, Manifest.permission.POST_NOTIFICATIONS}
                    : new String[]{Manifest.permission.CAMERA};
            requestPermissions(wanted, 1);
            return;
        }
        startForegroundService(new Intent(this, CameraService.class));
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        refresh.run();
    }

    @Override
    protected void onPause() {
        handler.removeCallbacks(refresh);
        super.onPause();
    }
}
