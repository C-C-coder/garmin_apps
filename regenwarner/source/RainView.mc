import Toybox.WatchUi;
import Toybox.Graphics;
import Toybox.Position;
import Toybox.Activity;
import Toybox.Communications;
import Toybox.Attention;
import Toybox.Timer;
import Toybox.Time;
import Toybox.Lang;
import Toybox.System;

const SLOTS = 12;          // 12 x 15 min = 3 h
const WET = 0.1;           // mm je 15 min, ab hier "Regen"
const WARN_MIN = 60;       // vibrieren, wenn Regen innerhalb dieser Zeit

class RainView extends WatchUi.View {
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _rain as Array<Float> = [] as Array<Float>;
    private var _times as Array<Number> = [] as Array<Number>; // Ende je Intervall
    private var _status as String = "Suche GPS...";
    private var _source as String = "";
    private var _updated as String = "";
    private var _lat as Double = 0.0d;
    private var _lon as Double = 0.0d;
    private var _warned as Boolean = false;

    function initialize() { View.initialize(); }

    function onShow() as Void {
        refresh();
        _timer.start(method(:refresh), 300000, true);
    }

    function onHide() as Void {
        _timer.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function refresh() as Void {
        if (_rain.size() == 0) { _status = "Suche GPS..."; }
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
        _lat = deg[0];
        _lon = deg[1];
        if (_rain.size() == 0) { _status = "Lade Daten..."; }
        WatchUi.requestUpdate();
        requestGeoSphere();
    }

    private function options() as Dictionary {
        return {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
    }

    private function requestGeoSphere() as Void {
        Communications.makeWebRequest(
            "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/nowcast-v1-15min-1km",
            {
                "parameters" => "rr",
                "lat_lon" => _lat.format("%.4f") + "," + _lon.format("%.4f"),
                "output_format" => "geojson"
            },
            options(), method(:onGeoSphere));
    }

    // Ersatz, wenn GeoSphere nicht antwortet oder der Ort ausserhalb liegt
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

    function onGeoSphere(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary) {
            var stamps = data["timestamps"] as Array?;
            var features = data["features"] as Array?;
            if (stamps != null && features != null && features.size() > 0) {
                var values = features[0]["properties"]["parameters"]["rr"]["data"] as Array;
                var times = [] as Array<Number>;
                for (var i = 0; i < stamps.size(); i++) {
                    times.add(parseUtc(stamps[i] as String));
                }
                if (store(times, values, "GeoSphere")) { return; }
            }
        }
        requestOpenMeteo();
    }

    function onOpenMeteo(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary) {
            var block = data["minutely_15"] as Dictionary?;
            if (block != null && store(block["time"] as Array, block["precipitation"] as Array, "Open-Meteo")) {
                return;
            }
        }
        _status = "Keine Daten (" + code + ")";
        WatchUi.requestUpdate();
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

    // uebernimmt nur Intervalle, die noch nicht vorbei sind
    private function store(times as Array, values as Array, source as String) as Boolean {
        var now = Time.now().value();
        var t = [] as Array<Number>;
        var r = [] as Array<Float>;
        for (var i = 0; i < times.size() && i < values.size() && r.size() < SLOTS; i++) {
            if (times[i] > now && values[i] != null) {
                t.add(times[i] as Number);
                r.add(values[i].toFloat());
            }
        }
        if (r.size() == 0) { return false; }
        _times = t;
        _rain = r;
        _source = source;
        var c = System.getClockTime();
        _updated = c.hour.format("%02d") + ":" + c.min.format("%02d");
        _status = "";
        warnIfNeeded();
        WatchUi.requestUpdate();
        return true;
    }

    private function minutesUntilRain() as Number? {
        var now = Time.now().value();
        for (var i = 0; i < _rain.size(); i++) {
            if (_times[i] > now && _rain[i] >= WET) {
                var m = (_times[i] - 900 - now) / 60;
                return m > 0 ? m : 0;
            }
        }
        return null;
    }

    private function warnIfNeeded() as Void {
        var m = minutesUntilRain();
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

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var center = Graphics.TEXT_JUSTIFY_CENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        if (_rain.size() == 0) {
            dc.drawText(w / 2, h / 2, Graphics.FONT_SMALL, _status, center);
            return;
        }

        var m = minutesUntilRain();
        var head = m == null ? "Trocken" : (m == 0 ? "Regen jetzt" : "Regen in " + m + "'");
        dc.drawText(w / 2, h * 0.18, Graphics.FONT_MEDIUM, head, center);

        var left = w * 0.14;
        var step = w * 0.72 / SLOTS;
        var base = h * 0.68;
        var maxH = h * 0.30;
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < _rain.size(); i++) {
            var bar = _rain[i] / 2.0 * maxH;   // volle Hoehe = 2 mm je 15 min
            if (bar > maxH) { bar = maxH; }
            if (_rain[i] >= WET && bar < 3) { bar = 3; }
            dc.fillRectangle(left + i * step, base - bar, step - 2, bar);
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(left, base, left + SLOTS * step, base);
        dc.drawText(left, base, Graphics.FONT_XTINY, "jetzt", Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(left + SLOTS * step, base, Graphics.FONT_XTINY, "+3h", Graphics.TEXT_JUSTIFY_RIGHT);
        var foot = _status.equals("") ? "Stand " + _updated : _status;
        dc.drawText(w / 2, h * 0.77, Graphics.FONT_XTINY, foot, center);
        dc.drawText(w / 2, h * 0.85, Graphics.FONT_XTINY, _source, center);
    }
}
