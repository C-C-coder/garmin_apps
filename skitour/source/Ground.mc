import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

const GROUND = "https://raw.githubusercontent.com/C-C-coder/garmin_apps/gelaende/g/";

// Gelaende-Kacheln (0,02 Grad, 64x64 Zellen). Ein Block von 4x4 Kacheln wird
// gespeichert, damit es auch ohne Empfang weitergeht.
class Ground {
    private var _cache as Dictionary = {};   // Schluessel -> [ByteArray, Hoehen]
    private var _missing as Dictionary = {};
    private var _want as String? = null;
    private var _busy as Number = 0;
    private var _wait as Number = 0;
    var have as Number = 0;
    var want as Number = 16;
    var version as Number = 0;               // zaehlt geladene Kacheln
    private var _la as Number = 0;           // zuletzt benutzte Kachel
    private var _lo as Number = 0;
    private var _last as Array? = null;

    function load(lat as Double, lon as Double) as Void {
        var now = Toybox.Time.now().value();
        if ((_busy != 0 && now - _busy < 60) || now < _wait) { return; }
        var y = lat * 50;
        var x = lon * 50;
        var a0 = Math.floor(y).toNumber();
        var o0 = Math.floor(x).toNumber();
        var sa = y - a0 < 0.5 ? -1 : 1;
        var so = x - o0 < 0.5 ? -1 : 1;
        // zuerst die eigene Kachel, dann nach aussen
        var da = [0, sa, -sa, 2 * sa];
        var dob = [0, so, -so, 2 * so];
        var next = null;
        var count = 0;
        var keep = [];
        for (var d = 0; d <= 6; d++) {
            for (var i = 0; i < 4; i++) {
                var j = d - i;
                if (j < 0 || j > 3) { continue; }
                var key = (a0 + da[i]) + "/" + (o0 + dob[j]);
                keep.add(key);
                if (_missing[key] != null || Application.Storage.getValue(key) != null) {
                    count++;
                } else if (next == null) {
                    next = key;
                }
            }
        }
        have = count;
        if (next == null) { return; }
        prune(keep);
        _want = next;
        _busy = now;
        Communications.makeWebRequest(GROUND + next + ".json", null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
        }, method(:onTile));
    }

    private function prune(keep as Array) as Void {
        var keys = Application.Storage.getValue("tiles") as Array?;
        if (keys == null) { return; }
        var left = [];
        for (var i = 0; i < keys.size(); i++) {
            if (keep.indexOf(keys[i]) < 0) {
                Application.Storage.deleteValue(keys[i] as String);
            } else {
                left.add(keys[i]);
            }
        }
        Application.Storage.setValue("tiles", left);
    }

    function onTile(code as Number, body as Dictionary or String or Null) as Void {
        _busy = 0;
        var data = code == 200 ? Json.tile(body) : null;
        var key = _want as String;
        if (code == 404) {
            _missing[key] = true;
        } else if (data != null) {
            try {
                Application.Storage.setValue(key, data as Dictionary);
                var keys = Application.Storage.getValue("tiles") as Array?;
                if (keys == null) { keys = []; }
                keys.add(key);
                Application.Storage.setValue("tiles", keys);
            } catch (e) {
                // Speicher voll: nur im Arbeitsspeicher halten
                put(key, data as Dictionary);
                _missing[key] = true;
            }
        } else {
            _wait = Toybox.Time.now().value() + 30;
        }
        version++;
        WatchUi.requestUpdate();
    }

    private function put(key as String, data as Dictionary) as Array {
        if (_cache.size() >= 6) { _cache = {}; }
        var bytes = []b;
        bytes.addAll((data["s"] as String).toUtf8Array());
        var t = [bytes, data["h"]];
        _cache[key] = t;
        return t;
    }

    // [Neigungsklasse, Ausrichtung 0..7, Hoehe] oder null, wenn nicht geladen
    function at(lat as Double, lon as Double) as Array? {
        var y = lat * 50;
        var x = lon * 50;
        var a = Math.floor(y).toNumber();
        var o = Math.floor(x).toNumber();
        // Schluessel nur bauen, wenn die Kachel wechselt (spart viel Zeit)
        var t = _last;
        if (t == null || a != _la || o != _lo) {
            var key = a + "/" + o;
            t = _cache[key] as Array?;
            if (t == null) {
                var d = Application.Storage.getValue(key) as Dictionary?;
                if (d == null) { return null; }
                t = put(key, d);
            }
            _la = a;
            _lo = o;
            _last = t;
        }
        var r = ((y - a) * 64).toNumber();
        var c = ((x - o) * 64).toNumber();
        var v = (t[0] as ByteArray)[r * 64 + c] - 48;
        return [v / 8, v % 8, (t[1] as Array)[(r / 8) * 8 + c / 8]];
    }
}
