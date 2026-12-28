import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

class TourApp extends Application.AppBase {
    var data as TourData?;
    var altitude as Float?;
    var session as ActivityRecording.Session?;
    var span as Float = 500.0;        // Kartenbreite in m
    var here as Array?;               // Zelle unter mir
    var above as Array?;              // steilste Zelle, die auf mich abfaellt
    var aboveDanger as Number = 0;
    var alarm as Number = 0;          // 0 nichts, 1 Gefahr von oben, 2 im Gefahrenhang
    var map as TourMap?;
    private var _seen as String = "";        // Stand der letzten Auswertung
    private var _lastBuzz as Number = 0;
    private var _timer as Toybox.Timer.Timer?;

    function initialize() { AppBase.initialize(); }

    function onStart(state) as Void {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function onStop(state) as Void {
        if (data != null && data.lat != null && !data.test && !data.stale) { data.save(data.lat, data.lon); }
        stopRecording();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        if (_timer != null) { _timer.stop(); }
    }

    function getInitialView() {
        data = new TourData();
        map = new TourMap(self);
        _timer = new Toybox.Timer.Timer();
        _timer.start(method(:tick), 2000, true);
        return [map, new TourMapDelegate(self)];
    }

    // laedt die naechste Kachel und rechnet neu, auch ohne neue GPS-Position
    function tick() as Void {
        // seit 20 s keine brauchbare Position: als veraltet kennzeichnen
        if (data.lat != null && !data.test && !data.stale && Toybox.Time.now().value() - data.fixAt > 20) {
            data.stale = true;
            data.save(data.lat, data.lon);
        }
        if (data.lat != null) {
            data.position(data.lat, data.lon);
            refreshIfChanged();
        }
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null || data.test || info.accuracy < Position.QUALITY_POOR) { return; }
        altitude = info.altitude;
        var d = info.position.toDegrees();
        data.fix(d[0], d[1]);
        refreshIfChanged();
    }

    // nur rechnen und zeichnen, wenn sich etwas geaendert hat (ca. 10 m, neue Daten)
    private function refreshIfChanged() as Void {
        var s = (data.lat * 10000).toNumber() + " " + (data.lon * 7000).toNumber() + " " + data.ground.version
            + " " + data.ground.have + data.stale + data.test + data.usable() + data.state + data.offline
            + (data.report == null ? "" : data.report["n"] + data.report["ps"]);
        if (s.equals(_seen)) { return; }
        _seen = s;
        analyse();
        map.center();
        WatchUi.requestUpdate();
    }

    function analyse() as Void {
        var lat = data.lat;
        var lon = data.lon;
        here = data.ground.at(lat, lon);
        above = null;
        aboveDanger = 0;
        // alte Position: weder Neigung noch Warnung anzeigen
        if (data.stale) {
            here = null;
            alarm = 0;
            return;
        }
        var east = 111320.0 * Math.cos(lat * Math.PI / 180);
        var ok = data.usable();
        // 8 Richtungen, bis 390 m: zaehlt nur, was in meine Richtung abfaellt
        for (var dir = 0; dir < 8; dir++) {
            var sn = Math.cos(dir * Math.PI / 4);
            var se = Math.sin(dir * Math.PI / 4);
            for (var m = 30; m <= 390; m += 30) {
                var c = data.ground.at(lat + m * sn / 111320.0, lon + m * se / east);
                if (c == null || c[0] == 0) { continue; }
                var diff = (c[1] - (dir + 4) + 16) % 8;
                if (diff != 0 && diff != 1 && diff != 7) { continue; }
                if (here != null && c[2] < here[2] - 30) { continue; }
                if (above == null || c[0] > above[0]) { above = c; }
                var d = data.rate(c, ok);
                if (d > aboveDanger) { aboveDanger = d; }
            }
        }
        var now = data.danger(here) >= 2 ? 2 : (aboveDanger >= 2 ? 1 : 0);
        var t = Toybox.Time.now().value();
        if (now > alarm && t - _lastBuzz > 45 && Attention has :vibrate) {
            _lastBuzz = t;
            var p = [new Attention.VibeProfile(100, 600), new Attention.VibeProfile(0, 250), new Attention.VibeProfile(100, 600)];
            if (now == 2) { p.add(new Attention.VibeProfile(0, 250)); p.add(new Attention.VibeProfile(100, 900)); }
            Attention.vibrate(p);
        }
        alarm = now;
    }

    function toggleTest() as Void {
        _seen = "";
        data.toggleTest();
        here = null;
        above = null;
        alarm = 0;
        aboveDanger = 0;
        map.center();
    }

    function toggleRecording() as Void {
        if (session == null) {
            session = ActivityRecording.createSession({ :name => "Skitour", :sport => Activity.SPORT_ALPINE_SKIING, :subSport => Activity.SUB_SPORT_BACKCOUNTRY });
            session.start();
        } else {
            stopRecording();
        }
        WatchUi.requestUpdate();
    }

    function stopRecording() as Void {
        if (session != null) {
            session.stop();
            session.save();
            session = null;
        }
    }
}
