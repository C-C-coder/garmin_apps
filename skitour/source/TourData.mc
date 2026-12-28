import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

const BASE = "https://raw.githubusercontent.com/C-C-coder/garmin_apps/lawinen-data/";

// Holt den Lawinenbericht zur GPS-Position und merkt ihn sich fuer offline
class TourData {
    var report as Dictionary?;
    var test as Boolean = false;
    var ground as Ground = new Ground();
    var state as String = "suche GPS";
    var offline as Boolean = false;
    var lat as Double?;
    var lon as Double?;
    var stale as Boolean = false;         // Position ist nur die letzte bekannte
    var fixAt as Number = 0;              // Zeitpunkt dieser Position
    private var _saved as Number = 0;

    private var _repLat as Double?;
    private var _repLon as Double?;
    private var _busy as Number = 0;      // Zeitpunkt der laufenden Anfrage
    private var _tried as Number = 0;
    private var _reqLat as Double = 0.0d;
    private var _reqLon as Double = 0.0d;

    function initialize() {
        restore();
        lastKnown();
    }

    // ohne GPS: zuletzt gespeicherte Position, sonst die der Uhr
    private function lastKnown() as Void {
        var p = Application.Storage.getValue("pos") as Array?;
        if (p != null) {
            lat = p[0];
            lon = p[1];
            fixAt = p[2];
            stale = true;
            return;
        }
        var info = Position.getInfo();
        if (info.position != null && info.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            var d = info.position.toDegrees();
            lat = d[0];
            lon = d[1];
            fixAt = info.when != null ? info.when.value() : 0;
            stale = true;
        }
    }

    // frische GPS-Position
    function fix(la as Double, lo as Double) as Void {
        stale = false;
        fixAt = Time.now().value();
        if (fixAt - _saved >= 60) {
            _saved = fixAt;
            save(la, lo);
        }
        position(la, lo);
    }

    function save(la as Double, lo as Double) as Void {
        try { Application.Storage.setValue("pos", [la, lo, fixAt]); } catch (e) {}
    }

    // "14:32", an anderen Tagen mit Datum
    function fixTime() as String {
        if (fixAt == 0) { return "?"; }
        var t = Gregorian.info(new Time.Moment(fixAt), Time.FORMAT_SHORT);
        var n = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var s = t.hour.format("%02d") + ":" + t.min.format("%02d");
        if (t.day != n.day || t.month != n.month) { s = t.day + "." + t.month + ". " + s; }
        return s;
    }

    private function restore() as Void {
        report = Application.Storage.getValue("rep") as Dictionary?;
        var at = Application.Storage.getValue("at") as Array?;
        if (at != null) {
            _repLat = at[0];
            _repLon = at[1];
        }
        offline = report != null;
    }

    // Testort im Hochgebirge, um die Karte daheim anzusehen (echte Daten)
    function toggleTest() as Void {
        test = !test;
        report = null;
        lat = null;
        stale = false;
        _tried = 0;
        _busy = 0;
        if (test) {
            position(47.0805d, 12.6932d);
        } else {
            restore();
            state = "suche GPS";
            lastKnown();
        }
    }

    function distance(la as Double, lo as Double) as Float {
        var north = (lat - la) * 111320.0;
        var east = (lon - lo) * 111320.0 * Math.cos(la * Math.PI / 180);
        return Math.sqrt(north * north + east * east).toFloat();
    }

    // Bericht stammt von mehr als 5 km entfernt und liess sich nicht erneuern
    function elsewhere() as Boolean {
        return lat != null && _repLat != null && distance(_repLat, _repLon) > 5000;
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
        if (lat == null) { return; }
        var now = Time.now().value();
        if (_busy != 0 && now - _busy < 60) { return; }
        var fresh = report != null && !offline && _repLat != null && distance(_repLat, _repLon) < 1000 && now - _tried < 1800;
        if (fresh || (_tried != 0 && now - _tried < 60)) {
            ground.load(lat, lon);
            return;
        }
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
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN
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
        if (!test) {
            Application.Storage.deleteValue("rep");
            Application.Storage.deleteValue("at");
        }
        _repLat = null;
        WatchUi.requestUpdate();
    }

    function onTile(code as Number, body as Dictionary or String or Null) as Void {
        if (code == 404) { none("keine Warnregion"); return; }
        var data = code == 200 ? Json.object(body) : null;
        if (data == null || data["c"] == null) { fail("Fehler " + code); return; }
        var cells = data["c"] as String;
        var i = ((_reqLat * 100).toNumber() % 20) * 20 + (_reqLon * 100).toNumber() % 20;
        var n = (cells.substring(i, i + 1).toCharArray()[0] as Char).toNumber() - 49;
        if (n < 0) { none("keine Warnregion"); return; }
        get("r/" + (data["r"] as Array)[n] + ".json", method(:onReport));
    }

    function onReport(code as Number, body as Dictionary or String or Null) as Void {
        if (code == 404) { none("kein Bericht"); return; }
        var data = code == 200 ? Json.object(body) : null;
        if (data == null || data["pr"] == null || data["tx"] == null) { fail("Fehler " + code); return; }
        _busy = 0;
        offline = false;
        report = data;
        _repLat = _reqLat;
        _repLon = _reqLon;
        if (!test) {
            try {
                Application.Storage.setValue("rep", data as Dictionary);
                Application.Storage.setValue("at", [_reqLat, _reqLon]);
            } catch (e) {}
        }
        ground.load(_reqLat, _reqLon);
        WatchUi.requestUpdate();
    }

    // Passt eine Zelle (Neigungsklasse, Ausrichtung, Hoehe) zu einem Problem des Berichts?
    function hit(aspect as Number, height as Number) as Boolean {
        if (report == null) { return false; }
        var pr = report["pr"] as Array;
        for (var i = 0; i < pr.size(); i++) {
            var p = pr[i] as Array;
            var lo = p[2] == -1 ? 1800 : p[2] as Number;
            var hi = p[3] == -1 ? 1800 : p[3] as Number;
            if ((p[1] as String).substring(aspect, aspect + 1).equals("1")
                && (lo == 0 || height >= lo - 100) && (hi == 0 || height <= hi + 100)) { return true; }
        }
        return false;
    }

    // ohne gueltigen Bericht gilt jeder steile Hang als offen
    function usable() as Boolean { return report != null && !expired() && !elsewhere(); }

    // 0 flach/unbekannt, 1 steil ohne Treffer, 2 Treffer 30-35, 3 Treffer ab 35
    function danger(c as Array?) as Number { return rate(c, usable()); }

    // wie danger(), aber usable() nur einmal je Durchlauf berechnet
    function rate(c as Array?, ok as Boolean) as Number {
        if (c == null || c[0] < 2) { return 0; }
        if (!ok) { return 2; }
        if (!hit(c[1], c[2])) { return 1; }
        return c[0] >= 3 ? 3 : 2;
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
