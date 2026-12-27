import Toybox.Activity;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

const SLOTS = 12;          // 12 x 15 min = 3 h
const DIRS = 16;           // Richtungen
const RINGS = 4;           // Ringe bei 5, 10, 15, 20 km
const RING_KM = 5.0;
const WET = 0.02;          // mm je 15 min, wie RAIN_THRESHOLD in der Wetter-App
const WARN_MIN = 60;

class RainData {
    var times as Array = [];        // Ende je Intervall (Unix-Sekunden)
    var center as Array = [];       // mm je Intervall am Standort
    var grid as Array = [];         // grid[ring][richtung] = Werte je Intervall
    var extra as Dictionary? = null; // weitere Wetterdaten (Open-Meteo)
    var status as String = "Suche GPS...";
    var source as String = "";
    var updated as String = "";
    var demo as Boolean = false;

    private var _timer as Timer.Timer = new Timer.Timer();
    private var _lat as Double = 0.0d;
    private var _lon as Double = 0.0d;
    private var _hasPos as Boolean = false;
    private var _busySince as Number = 0;   // 0 = keine Abfrage offen
    private var _again as Boolean = false;
    private var _ring as Number = 0;
    private var _newTimes as Array = [];
    private var _newCenter as Array = [];
    private var _newGrid as Array = [];
    private var _warned as Boolean = false;

    function initialize() {}

    function start() as Void {
        refresh();
        _timer.start(method(:refresh), 300000, true);
    }

    function stop() as Void {
        _timer.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function refresh() as Void {
        if (demo) { return; }
        // sofort mit der letzten bekannten Position laden ...
        var last = Position.getInfo();
        if (last.position != null && last.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            useLocation(last.position as Position.Location);
        } else {
            var act = Activity.getActivityInfo();
            if (act != null && act.currentLocation != null) {
                useLocation(act.currentLocation as Position.Location);
            }
        }
        // ... und auf einen frischen GPS-Fix warten
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        WatchUi.requestUpdate();
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null || info.accuracy < Position.QUALITY_POOR) { return; }
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        useLocation(info.position as Position.Location);
    }

    private function useLocation(location as Position.Location) as Void {
        var deg = location.toDegrees();
        // 180/180 = Uhr hat noch keine Position
        if (deg[0] > 90 || deg[0] < -90 || deg[1] >= 180 || deg[1] <= -180) { return; }
        var moved = !_hasPos || (deg[0] - _lat).abs() > 0.01 || (deg[1] - _lon).abs() > 0.015;
        _lat = deg[0];
        _lon = deg[1];
        _hasPos = true;
        if (demo) { return; }
        var now = Time.now().value();
        if (_busySince != 0 && now - _busySince < 60) {
            if (moved) { _again = true; }
            return;
        }
        load();
    }

    private function load() as Void {
        _busySince = Time.now().value();
        _again = false;
        if (center.size() == 0) { status = "Lade Daten..."; }
        _ring = 0;
        _newGrid = [];
        requestExtra();
        requestRing();
        WatchUi.requestUpdate();
    }

    private function options() as Dictionary {
        return {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
    }

    private function point(km as Float, dir as Number) as String {
        var b = dir * (2 * Math.PI / DIRS);
        var lat = _lat + km / 111.32 * Math.cos(b);
        var lon = _lon + km / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b);
        return "&lat_lon=" + lat.format("%.4f") + "," + lon.format("%.4f");
    }

    // ein Ring je Abfrage, damit die Antworten klein bleiben
    private function requestRing() as Void {
        var url = "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/nowcast-v1-15min-1km"
            + "?parameters=rr&output_format=geojson";
        if (_ring == 0) {
            url += "&lat_lon=" + _lat.format("%.4f") + "," + _lon.format("%.4f");
        }
        for (var d = 0; d < DIRS; d++) {
            url += point((_ring + 1) * RING_KM, d);
        }
        Communications.makeWebRequest(url, null, options(), method(:onRing));
    }

    function onRing(code as Number, data as Dictionary or String or Null) as Void {
        if (demo) { _busySince = 0; return; }
        var offset = _ring == 0 ? 1 : 0;
        if (code == 200 && data instanceof Dictionary) {
            var stamps = data["timestamps"] as Array?;
            var features = data["features"] as Array?;
            if (stamps != null && features != null && features.size() >= DIRS + offset) {
                if (_ring == 0) {
                    _newTimes = [];
                    for (var i = 0; i < stamps.size(); i++) {
                        _newTimes.add(parseUtc(stamps[i] as String));
                    }
                    _newCenter = values(features[0]);
                }
                var ring = [];
                for (var d = 0; d < DIRS; d++) {
                    ring.add(values(features[d + offset]));
                }
                _newGrid.add(ring);
                _ring++;
                if (_ring < RINGS) {
                    requestRing();
                } else {
                    store(_newTimes, _newCenter, _newGrid, "GeoSphere");
                }
                return;
            }
        }
        requestOpenMeteo();
    }

    private function values(feature) as Array {
        var raw = feature["properties"]["parameters"]["rr"]["data"] as Array;
        var out = [];
        for (var i = 0; i < raw.size(); i++) {
            out.add(raw[i] == null ? 0.0 : raw[i].toFloat());
        }
        return out;
    }

    // Ersatz ohne Radar, wenn GeoSphere nicht antwortet oder der Ort ausserhalb liegt
    private function requestOpenMeteo() as Void {
        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast",
            {
                "latitude" => _lat.format("%.4f"),
                "longitude" => _lon.format("%.4f"),
                "minutely_15" => "precipitation",
                "forecast_minutely_15" => SLOTS + 1,
                "timeformat" => "unixtime"
            },
            options(), method(:onOpenMeteo));
    }

    function onOpenMeteo(code as Number, data as Dictionary or String or Null) as Void {
        if (demo) { _busySince = 0; return; }
        if (code == 200 && data instanceof Dictionary) {
            var block = data["minutely_15"] as Dictionary?;
            if (block != null) {
                var raw = block["precipitation"] as Array;
                var vals = [];
                for (var i = 0; i < raw.size(); i++) {
                    vals.add(raw[i] == null ? 0.0 : raw[i].toFloat());
                }
                store(block["time"] as Array, vals, [], "Open-Meteo");
                return;
            }
        }
        status = "Keine Daten (" + code + ")";
        done();
    }

    private function requestExtra() as Void {
        var vars = "weather_code,cape,precipitation_probability";
        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast",
            {
                "latitude" => _lat.format("%.4f"),
                "longitude" => _lon.format("%.4f"),
                "current" => "temperature_2m,apparent_temperature,wind_speed_10m,wind_gusts_10m,"
                    + "wind_direction_10m,visibility," + vars,
                "hourly" => vars,
                "forecast_hours" => 4,
                "timeformat" => "unixtime"
            },
            options(), method(:onExtra));
    }

    function onExtra(code as Number, data as Dictionary or String or Null) as Void {
        if (demo) { return; }
        if (code == 200 && data instanceof Dictionary && data["current"] != null) {
            extra = data as Dictionary;
            WatchUi.requestUpdate();
        }
    }

    private function store(t as Array, c as Array, g as Array, src as String) as Void {
        times = t;
        center = c;
        grid = g;
        source = src;
        var clock = System.getClockTime();
        updated = clock.hour.format("%02d") + ":" + clock.min.format("%02d");
        status = "";
        warnIfNeeded();
        done();
    }

    private function done() as Void {
        _busySince = 0;
        WatchUi.requestUpdate();
        if (_again) { load(); }
    }

    // "2026-12-27T08:30+00:00" (UTC) -> Unix-Sekunden
    private function parseUtc(s as String) as Number {
        return Time.Gregorian.moment({
            :year => s.substring(0, 4).toNumber(),
            :month => s.substring(5, 7).toNumber(),
            :day => s.substring(8, 10).toNumber(),
            :hour => s.substring(11, 13).toNumber(),
            :minute => s.substring(14, 16).toNumber()
        }).value();
    }

    // erstes noch nicht abgelaufenes Intervall
    function firstSlot() as Number {
        var now = Time.now().value();
        var i = 0;
        while (i < times.size() && times[i] <= now) { i++; }
        return i;
    }

    private function onset(vals as Array) as Number? {
        for (var i = firstSlot(); i < vals.size() && i < times.size(); i++) {
            if (vals[i] >= WET) { return i; }
        }
        return null;
    }

    private function minutesTo(epoch) as Number {
        var m = (epoch - Time.now().value()) / 60;
        return m > 0 ? m.toNumber() : 0;
    }

    // Regen laut Vorhersage direkt am Standort: Minuten bis Beginn
    function minutesUntilRain() as Number? {
        var i = onset(center);
        return i == null ? null : minutesTo(times[i] - 900);
    }

    // Front: je Richtung Regenbeginn ueber die Entfernung als Gerade anpassen
    // (wie in check_weather.py). Liefert {:dir, :min, :speed} oder null.
    function front() as Dictionary? {
        if (grid.size() < RINGS) { return null; }
        var now = Time.now().value();
        var best = null;
        var bestEta = 0.0;
        for (var d = 0; d < DIRS; d++) {
            var xs = [];
            var ys = [];
            for (var r = 0; r < RINGS; r++) {
                var i = onset(grid[r][d] as Array);
                if (i != null) {
                    xs.add((r + 1) * RING_KM);
                    ys.add((times[i] - now).toFloat());   // Sekunden ab jetzt
                }
            }
            var n = xs.size();
            if (n < 3) { continue; }
            var sx = 0.0; var sy = 0.0; var sxy = 0.0; var sxx = 0.0;
            for (var k = 0; k < n; k++) {
                sx += xs[k]; sy += ys[k]; sxy += xs[k] * ys[k]; sxx += xs[k] * xs[k];
            }
            var a = (n * sxy - sx * sy) / (n * sxx - sx * sx);   // Sekunden je km
            if (a >= 0) { continue; }           // aussen muss es zuerst regnen
            var speed = -3600.0 / a;
            if (speed < 10 || speed > 120) { continue; }
            var eta = (sy - a * sx) / n;
            if (eta < -300 || eta > 10800) { continue; }
            var fits = true;
            for (var k = 0; k < n; k++) {
                if ((ys[k] - (a * xs[k] + eta)).abs() > 2400) { fits = false; }
            }
            if (fits && (best == null || eta < bestEta)) {
                bestEta = eta;
                best = { :dir => d, :min => eta > 0 ? (eta / 60).toNumber() : 0, :speed => speed.toNumber() };
            }
        }
        return best;
    }

    // naechster Punkt, an dem es gerade regnet: {:dir, :km} oder null
    function nearestRain() as Dictionary? {
        var i = firstSlot();
        for (var r = 0; r < grid.size(); r++) {
            var found = null;
            var max = 0.0;
            for (var d = 0; d < DIRS; d++) {
                var vals = grid[r][d] as Array;
                if (i < vals.size() && vals[i] >= WET && vals[i] > max) {
                    max = vals[i];
                    found = d;
                }
            }
            if (found != null) { return { :dir => found, :km => ((r + 1) * RING_KM).toNumber() }; }
        }
        return null;
    }

    private function warnIfNeeded() as Void {
        var m = minutesUntilRain();
        if (m == null) {
            var f = front();
            if (f != null) { m = f[:min] as Number; }
        }
        var soon = m != null && m <= WARN_MIN;
        if (soon && !_warned && (Attention has :vibrate)) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 600),
                new Attention.VibeProfile(0, 300),
                new Attention.VibeProfile(100, 600)
            ]);
        }
        _warned = soon;
    }

    // Testmodus: Regenfront aus Westen, 30 km/h
    function toggleDemo() as Void {
        demo = !demo;
        _warned = false;
        times = [];
        center = [];
        grid = [];
        extra = null;
        source = "";
        status = "Suche GPS...";
        _busySince = 0;
        if (!demo) {
            refresh();
            return;
        }
        var now = Time.now().value();
        var t = [];
        for (var i = 0; i < SLOTS; i++) { t.add(now + (i + 1) * 900); }
        var g = [];
        for (var r = 0; r < RINGS; r++) {
            var ring = [];
            for (var d = 0; d < DIRS; d++) {
                ring.add(demoValues((r + 1) * RING_KM * Math.sin(d * 2 * Math.PI / DIRS)));
            }
            g.add(ring);
        }
        store(t, demoValues(0.0), g, "TEST");
    }

    private function demoValues(east) as Array {
        var out = [];
        for (var i = 0; i < SLOTS; i++) {
            var depth = -12.0 + 7.5 * i - east;   // km hinter der Frontkante
            out.add(depth >= 0 && depth < 15 ? (depth < 4 ? 0.3 : (depth < 10 ? 1.8 : 0.6)) : 0.0);
        }
        return out;
    }
}
