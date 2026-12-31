import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;

// Hintergrund: wenig Speicher, deshalb je Abfrage nur wenige Punkte und
// je Punkt nur der Regenbeginn.
// Abfrage 0: Standort, 1-3: acht Richtungen bei 5, 10 und 15 km
(:background)
class FieldService extends System.ServiceDelegate {
    private var _lat as Double = 0.0d;
    private var _lon as Double = 0.0d;
    private var _step as Number = 0;
    private var _om as Boolean = false;
    private var _points as Array = [];
    private var _onsets as Array = [];    // [ring][richtung] = Sekunden (Beginn) oder null
    private var _out as Dictionary = {};
    private var _peaks as Array = [];     // [ring][richtung] = staerkstes Intervall
    private var _times as Array = [];     // Zeitachse und Temperatur am Standort
    private var _temps as Array = [];

    function initialize() { ServiceDelegate.initialize(); }

    function onTemporalEvent() as Void {
        var pos = Application.Storage.getValue("pos") as Array?;
        if (pos == null) {
            var info = Position.getInfo();
            if (info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
                pos = (info.position as Position.Location).toDegrees();
            }
        }
        if (pos == null || pos[0] > 90 || pos[0] < -90 || pos[1] >= 180 || pos[1] <= -180) {
            Background.exit(null);
            return;
        }
        _lat = pos[0];
        _lon = pos[1];
        request();
    }

    private function request() as Void {
        _points = [];
        if (_step == 0) {
            _points.add([_lat, _lon]);
        } else {
            var km = _step * 5.0;
            for (var d = 0; d < 8; d++) {
                var b = d * Math.PI / 4;
                _points.add([_lat + km / 111.32 * Math.cos(b),
                    _lon + km / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b)]);
            }
        }
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        var url;
        if (_om) {
            var lats = "";
            var lons = "";
            for (var i = 0; i < _points.size(); i++) {
                var sep = i == 0 ? "" : ",";
                lats += sep + _points[i][0].format("%.4f");
                lons += sep + _points[i][1].format("%.4f");
            }
            url = "https://api.open-meteo.com/v1/forecast?latitude=" + lats + "&longitude=" + lons
                + "&minutely_15=precipitation&forecast_minutely_15=13&timeformat=unixtime";
            if (_step == 0) { url += "&current=temperature_2m"; }
        } else {
            url = "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/nowcast-v1-15min-1km"
                + "?output_format=geojson&parameters=rr";
            if (_step == 0) { url += "&parameters=pt&parameters=t2m"; }
            for (var i = 0; i < _points.size(); i++) {
                url += "&lat_lon=" + _points[i][0].format("%.4f") + "," + _points[i][1].format("%.4f");
            }
        }
        Communications.makeWebRequest(url, null, options, method(:onData));
    }

    function onData(code as Number, data as Dictionary or String or Null) as Void {
        var ok = false;
        if (code == 200 && data != null) {
            ok = _om ? readModel(data as Object) : readGeosphere(data as Object);
        }
        data = null;
        if (!ok) {
            // GeoSphere liefert nichts: noch einmal alles mit Open-Meteo
            if (!_om && code > -100) {
                _om = true;
                _step = 0;
                _onsets = [];
                _peaks = [];
                _out = {};
                request();
            } else {
                Background.exit(null);
            }
            return;
        }
        if (_step < 3) {
            _step++;
            request();
        } else {
            finish();
        }
    }

    private function readGeosphere(data as Object) as Boolean {
        if (!(data instanceof Dictionary)) { return false; }
        var stamps = data["timestamps"] as Array?;
        var features = data["features"] as Array?;
        if (stamps == null || features == null || features.size() < _points.size()) { return false; }
        var times = [];
        for (var i = 0; i < stamps.size(); i++) { times.add(parseUtc(stamps[i] as String)); }
        if (_step == 0) {
            var p = features[0]["properties"]["parameters"];
            var rr = p["rr"]["data"] as Array;
            if (rr.size() == 0 || rr[0] == null) { return false; }
            var pt = p["pt"]["data"] as Array;
            var i = onset(rr, times);
            // -1 = noch offen, dann entscheidet am Ende die Temperatur
            var kind = -1;
            if (i >= 0 && i < pt.size() && pt[i] != null) {
                var t = pt[i].toNumber();
                kind = t == 1 ? 0 : (t == 5 ? 1 : (t == 7 ? 2 : (t == 3 ? 3 : -1)));
            }
            _times = times;
            _temps = p["t2m"]["data"] as Array;
            own(rr, times, kind, "GeoSphere");
            return true;
        }
        var ring = [];
        var strength = [];
        var k = Math.cos(_lat * Math.PI / 180);
        for (var d = 0; d < 8; d++) {
            // ueber die Koordinaten zuordnen, nicht ueber die Reihenfolge
            var best = 0;
            var dist = null;
            for (var j = 0; j < features.size(); j++) {
                var c = features[j]["geometry"]["coordinates"] as Array;
                var dy = c[1] - _points[d][0];
                var dx = (c[0] - _points[d][1]) * k;
                var q = dx * dx + dy * dy;
                if (dist == null || q < dist) {
                    dist = q;
                    best = j;
                }
            }
            var raw = features[best]["properties"]["parameters"]["rr"]["data"] as Array;
            ring.add(start(raw, times));
            strength.add(peak(raw, times));
        }
        _onsets.add(ring);
        _peaks.add(strength);
        return true;
    }

    private function readModel(data as Object) as Boolean {
        if (_step == 0) {
            if (!(data instanceof Dictionary)) { return false; }
            var block = data["minutely_15"];
            if (block == null) { return false; }
            var rr = block["precipitation"] as Array;
            var current = data["current"];
            var temp = current == null ? null : current["temperature_2m"];
            own(rr, block["time"] as Array, temp != null && temp <= 1.0 ? 1 : 0, "Open-Meteo");
            return true;
        }
        if (!(data instanceof Array) || data.size() < 8) { return false; }
        var ring = [];
        var strength = [];
        for (var d = 0; d < 8; d++) {
            var block = data[d]["minutely_15"];
            ring.add(start(block["precipitation"] as Array, block["time"] as Array));
            strength.add(peak(block["precipitation"] as Array, block["time"] as Array));
        }
        _onsets.add(ring);
        _peaks.add(strength);
        return true;
    }

    // erstes noch nicht abgelaufenes Intervall mit Niederschlag, -1 = keines
    private function onset(vals as Array, times as Array) as Number {
        var now = Time.now().value();
        for (var i = 0; i < vals.size() && i < times.size(); i++) {
            if (times[i] > now && vals[i] != null && vals[i] >= 0.02) { return i; }
        }
        return -1;
    }

    // Beginn in Unix-Sekunden oder null
    private function start(vals as Array, times as Array) as Number? {
        var i = onset(vals, times);
        return i < 0 ? null : (times[i] as Number) - 900;
    }

    // staerkstes Intervall in der ersten Stunde ab Beginn
    private function peak(vals as Array, times as Array) as Float {
        var i = onset(vals, times);
        var max = 0.0;
        if (i >= 0) {
            for (var k = i; k < i + 4 && k < vals.size(); k++) {
                if (vals[k] != null && vals[k] > max) { max = vals[k].toFloat(); }
            }
        }
        return max;
    }

    private function own(rr as Array, times as Array, kind as Number, source as String) as Void {
        var i = onset(rr, times);
        var max = peak(rr, times);
        _out = { "start" => i < 0 ? -1 : (times[i] as Number) - 900, "max" => max,
            "kind" => kind, "src" => source };
        dry(rr, times);
    }

    // Wenn es gerade regnet: naechste Pause ab 30 min. "dry" = Beginn
    // (-1 = keine, 0 = es regnet nicht), "dryEnd" = Ende (-1 = offen)
    private function dry(rr as Array, times as Array) as Void {
        _out["dry"] = 0;
        _out["dryEnd"] = -1;
        var now = Time.now().value();
        var n = rr.size() < times.size() ? rr.size() : times.size();
        var first = 0;
        while (first < n && times[first] <= now) { first++; }
        if (first >= n || rr[first] == null || rr[first] < 0.02) { return; }
        _out["dry"] = -1;
        for (var i = first + 1; i < n; i++) {
            if (wet(rr[i]) || (i + 1 < n && wet(rr[i + 1]))) { continue; }
            var k = i;
            while (k < n && !wet(rr[k])) { k++; }
            _out["dry"] = (times[i] as Number) - 900;
            if (k < n) { _out["dryEnd"] = (times[k] as Number) - 900; }
            return;
        }
    }

    private function wet(v) as Boolean {
        return v != null && v >= 0.02;
    }

    // Front: je Richtung den Regenbeginn ueber die Entfernung als Gerade anpassen
    private function finish() as Void {
        var now = Time.now().value();
        var bestEta = null;
        var bestDir = -1;
        var nearKm = 0;
        var nearDir = -1;
        for (var d = 0; d < 8; d++) {
            var sum = 0.0;
            var moment = 0.0;
            var n = 0;
            var ys = [0.0, 0.0, 0.0];
            for (var r = 0; r < 3; r++) {
                var s = _onsets[r][d] as Number?;
                if (s == null) { continue; }
                if (s <= now && (nearDir < 0 || (r + 1) * 5 < nearKm)) {
                    nearDir = d;
                    nearKm = (r + 1) * 5;
                }
                ys[r] = (s + 900 - now).toFloat();
                sum += ys[r];
                moment += ys[r] * (r + 1) * 5;
                n++;
            }
            if (n < 3) { continue; }
            // x = 5, 10, 15 km
            var a = (moment - sum * 10) / 50.0;
            if (a >= 0) { continue; }
            var speed = -3600.0 / a;
            var eta = sum / 3 - a * 10;
            if (speed < 10 || speed > 120 || eta < -300 || eta > 10800) { continue; }
            var fits = true;
            for (var r = 0; r < 3; r++) {
                if ((ys[r] - (a * (r + 1) * 5 + eta)).abs() > 2400) { fits = false; }
            }
            if (fits && (bestEta == null || eta < bestEta)) {
                bestEta = eta;
                bestDir = d;
            }
        }
        var front = bestEta == null ? -1 : now + (bestEta > 0 ? bestEta.toNumber() : 0);
        _out["front"] = front;
        // am Standort noch nichts vorhergesagt: Staerke aus der Richtung der Front
        if ((_out["start"] as Number) < 0 && bestDir >= 0) {
            var max = 0.0;
            for (var r = 0; r < 3; r++) {
                if (_peaks[r][bestDir] > max) { max = _peaks[r][bestDir]; }
            }
            _out["max"] = max;
        }
        if ((_out["kind"] as Number) < 0) {
            var at = (_out["start"] as Number) >= 0 ? _out["start"] as Number : front;
            var i = 0;
            while (i < _times.size() - 1 && _times[i] - 900 < at) { i++; }
            var temp = i < _temps.size() ? _temps[i] : null;
            _out["kind"] = temp != null && temp <= 1.0 ? 1 : 0;
        }
        _out["dir"] = bestDir;
        _out["nearKm"] = nearKm;
        _out["nearDir"] = nearDir;
        _out["at"] = now;
        _out["lat"] = _lat;
        _out["lon"] = _lon;
        Background.exit(_out as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
    }

    private function parseUtc(s as String) as Number {
        return Time.Gregorian.moment({
            :year => s.substring(0, 4).toNumber(),
            :month => s.substring(5, 7).toNumber(),
            :day => s.substring(8, 10).toNumber(),
            :hour => s.substring(11, 13).toNumber(),
            :minute => s.substring(14, 16).toNumber()
        }).value();
    }
}
