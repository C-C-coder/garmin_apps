import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

const BASE = "https://raw.githubusercontent.com/C-C-coder/garmin_apps/lawinen-data/";

// Holt den Lawinenbericht zur GPS-Position und merkt ihn sich fuer offline
class TourData {
    var report as Dictionary?;
    var demo as Boolean = false;
    var state as String = "suche GPS";
    var offline as Boolean = false;
    var lat as Double?;
    var lon as Double?;

    private var _repLat as Double?;
    private var _repLon as Double?;
    private var _busy as Number = 0;      // Zeitpunkt der laufenden Anfrage
    private var _tried as Number = 0;
    private var _reqLat as Double = 0.0d;
    private var _reqLon as Double = 0.0d;

    function initialize() { restore(); }

    private function restore() as Void {
        report = Application.Storage.getValue("rep") as Dictionary?;
        var at = Application.Storage.getValue("at") as Array?;
        if (at != null) {
            _repLat = at[0];
            _repLon = at[1];
        }
        offline = report != null;
    }

    function toggleDemo() as Void {
        demo = !demo;
        if (demo) {
            var now = Time.now().value();
            report = {
                "n" => "DEMO", "ps" => "27.12., 17:00", "from" => now - 3600, "to" => now + 36000, "ts" => "heute",
                "lv" => [[2, 0, 1800], [3, 1800, 0]],
                "pr" => [["T", "11100001", 1800, 0], ["A", "11000001", 2200, 0]],
                "tx" => "ERFUNDENER BEISPIELTEXT\nFrischer Triebschnee oberhalb von 1800 m, vor allem in Rinnen, Mulden und hinter Geländekanten.\n\nSCHNEEDECKE\nNur zur Ansicht des Designs."
            };
            offline = false;
        } else {
            report = null;
            restore();
            _tried = 0;
            update();
        }
    }

    function distance(la as Double, lo as Double) as Float {
        var north = (lat - la) * 111320.0;
        var east = (lon - lo) * 111320.0 * Math.cos(la * Math.PI / 180);
        return Math.sqrt(north * north + east * east).toFloat();
    }

    // Bericht stammt von mehr als 5 km entfernt und liess sich nicht erneuern
    function elsewhere() as Boolean {
        return !demo && lat != null && _repLat != null && distance(_repLat, _repLon) > 5000;
    }

    function expired() as Boolean {
        return report != null && Time.now().value() > (report["to"] as Number);
    }

    function position(la as Double, lo as Double) as Void {
        lat = la;
        lon = lo;
        update();
    }

    function refresh() as Void {
        _tried = 0;
        _busy = 0;
        update();
    }

    // neu laden bei 1 km Ortswechsel oder nach 30 min, nach Fehlern fruehestens nach 1 min
    private function update() as Void {
        if (demo || lat == null) { return; }
        var now = Time.now().value();
        if (_busy != 0 && now - _busy < 60) { return; }
        var fresh = report != null && !offline && _repLat != null && distance(_repLat, _repLon) < 1000 && now - _tried < 1800;
        if (fresh || (_tried != 0 && now - _tried < 60)) { return; }
        _busy = now;
        _tried = now;
        _reqLat = lat;
        _reqLon = lon;
        if (report == null) { state = "lade Bericht"; }
        var key = ((lat * 100).toNumber() / 20) + "_" + ((lon * 100).toNumber() / 20);
        get("t/" + key + ".json", method(:onTile));
    }

    private function get(path as String, callback) as Void {
        Communications.makeWebRequest(BASE + path, null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, callback);
    }

    private function fail(text as String) as Void {
        _busy = 0;
        offline = true;
        state = text;
        WatchUi.requestUpdate();
    }

    // Standort ohne Bericht: alten Bericht nicht weiter zeigen
    private function none(text as String) as Void {
        _busy = 0;
        report = null;
        offline = false;
        state = text;
        Application.Storage.deleteValue("rep");
        Application.Storage.deleteValue("at");
        _repLat = null;
        WatchUi.requestUpdate();
    }

    function onTile(code as Number, data as Dictionary or String or Null) as Void {
        if (demo) { _busy = 0; return; }
        if (code == 404) { none("keine Warnregion"); return; }
        if (code != 200 || !(data instanceof Dictionary)) { fail("Fehler " + code); return; }
        var cells = data["c"] as String;
        var i = ((_reqLat * 100).toNumber() % 20) * 20 + (_reqLon * 100).toNumber() % 20;
        var n = (cells.substring(i, i + 1).toCharArray()[0] as Char).toNumber() - 49;
        if (n < 0) { none("keine Warnregion"); return; }
        get("r/" + (data["r"] as Array)[n] + ".json", method(:onReport));
    }

    function onReport(code as Number, data as Dictionary or String or Null) as Void {
        if (demo) { _busy = 0; return; }
        if (code == 404) { none("kein Bericht"); return; }
        if (code != 200 || !(data instanceof Dictionary)) { fail("Fehler " + code); return; }
        _busy = 0;
        offline = false;
        report = data;
        _repLat = _reqLat;
        _repLon = _reqLon;
        Application.Storage.setValue("rep", data as Dictionary);
        Application.Storage.setValue("at", [_reqLat, _reqLon]);
        WatchUi.requestUpdate();
    }

    static function name(t as String) as String {
        if (t.equals("N")) { return "Neuschnee"; }
        if (t.equals("T")) { return "Triebschnee"; }
        if (t.equals("A")) { return "Altschnee"; }
        if (t.equals("W")) { return "Nassschnee"; }
        if (t.equals("G")) { return "Gleitschnee"; }
        return "Wechten";
    }

    // -1 = Waldgrenze
    static function band(lo as Number, hi as Number) as String {
        var a = lo == -1 ? "Waldgrenze" : lo + " m";
        var b = hi == -1 ? "Waldgrenze" : hi + " m";
        if (lo != 0 && hi != 0) { return a + " - " + b; }
        if (lo != 0) { return "ab " + a; }
        if (hi != 0) { return "bis " + b; }
        return "alle Höhen";
    }
}
