import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

class Person {
    var id as String;
    var name as String;
    var lat as Double;
    var lon as Double;
    var time as Number;
    function initialize(i as String, n as String, la as Double, lo as Double, t as Number) {
        id = i; name = n; lat = la; lon = lo; time = t;
    }
    function age() as Number {
        var a = Time.now().value() - time;
        return a < 0 ? 0 : a;
    }
    // keine frische Meldung mehr: Empfang oder GPS weg, App beendet
    function stale() as Boolean {
        return age() > 90;
    }
}

// Eigene Position senden und die der anderen holen
class Group {
    const MAX_OTHERS = 5;          // mit dir zusammen 6
    const MAX_AGE = 43200;         // aelter als 12 h: ausblenden
    const EVERY = 15;              // Sekunden

    var lat as Double? = null;
    var lon as Double? = null;
    var course as Float? = null;
    var others as Array<Person> = [];
    var state as String = "Suche GPS";
    var selected as String? = null;
    var test as Boolean = false;
    private var _fix as Number = 0;  // Zeit der eigenen Position

    private var _id as String;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _tick as Number = 0;
    private var _busy as Number = 0;

    function initialize() {
        var id = Application.Storage.getValue("id") as String?;
        if (id == null) {
            Math.srand(Time.now().value());
            id = "u" + Math.rand() + Math.rand();
            Application.Storage.setValue("id", id);
        }
        _id = id;
        restore();
    }

    function start() as Void {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        _timer.start(method(:onSecond), 1000, true);
    }

    function stop() as Void {
        _timer.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null || info.accuracy < Position.QUALITY_POOR) { return; }
        var d = info.position.toDegrees();
        var first = lat == null;
        lat = d[0];
        lon = d[1];
        _fix = Time.now().value();
        // Kurs aus GPS ist nur in Bewegung brauchbar
        course = (info.speed != null && info.speed > 1.0) ? info.heading : null;
        if (first) { sync(); }
    }

    function onSecond() as Void {
        _tick++;
        if (_busy > 0) { _busy--; }
        if (_tick % EVERY == 0) { sync(); }
        WatchUi.requestUpdate();
    }

    private function setting(key as String) as String {
        var v = Application.Properties.getValue(key);
        return v == null ? "" : v.toString();
    }

    // Adresse der Gruppe oder null, dann steht der Grund in state
    private function base() as String? {
        var server = setting("server");
        var code = setting("code");
        if (server.find("https://") != 0) { state = "Server fehlt"; return null; }
        if (code.length() < 8) { state = "Code fehlt"; return null; }
        // Zeichen, die Firebase in Pfaden nicht erlaubt
        var bad = [".", "#", "$", "[", "]", "/", " ", "?"];
        for (var i = 0; i < bad.size(); i++) {
            if (code.find(bad[i]) != null) { state = "Code: nur A-Z 0-9"; return null; }
        }
        if (server.substring(server.length() - 1, server.length()).equals("/")) {
            server = server.substring(0, server.length() - 1);
        }
        return server + "/g/" + code;
    }

    // erst senden, nach der Antwort holen (nur eine Anfrage gleichzeitig)
    function sync() as Void {
        if (test) { fake(); return; }
        if (_busy > 0) { return; }
        if (lat == null) { state = "Suche GPS"; return; }
        var url = base();
        if (url == null) { return; }
        _busy = 30;
        var name = setting("name");
        if (name.length() > 10) { name = name.substring(0, 10); }
        var body = {
            "n" => name,
            "la" => (lat * 1000000).toNumber(),
            "lo" => (lon * 1000000).toNumber(),
            "t" => _fix
        };
        Communications.makeWebRequest(url + "/" + _id + ".json", body, {
            :method => Communications.HTTP_REQUEST_METHOD_PUT,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onSent));
    }

    private function error(code as Number) as String {
        if (code == -104 || code == -2) { return "Kein Handy"; }
        if (code == -300) { return "Kein Netz"; }
        if (code == 401) { return "Server lehnt ab"; }
        return "Fehler " + code;
    }

    function onSent(code as Number, data as Dictionary or String or Null) as Void {
        var url = base();
        if (code != 200 || url == null) {
            _busy = 0;
            if (code != 200) { state = error(code); }
            WatchUi.requestUpdate();
            return;
        }
        Communications.makeWebRequest(url + ".json", null, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onList));
    }

    function onList(code as Number, data as Dictionary or String or Null) as Void {
        _busy = 0;
        if (test) { return; }
        if (code != 200 || !(data instanceof Dictionary)) { state = error(code); return; }
        var list = [] as Array<Person>;
        var keys = data.keys();
        var now = Time.now().value();
        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i] as String;
            var e = data[k];
            if (k.equals(_id) || !(e instanceof Dictionary)) { continue; }
            if (e["n"] == null || e["la"] == null || e["lo"] == null || e["t"] == null) { continue; }
            var t = e["t"].toNumber();
            if (now - t > MAX_AGE) { continue; }
            var p = new Person(k, e["n"].toString(), e["la"].toDouble() / 1000000, e["lo"].toDouble() / 1000000, t);
            // neueste zuerst, hoechstens MAX_OTHERS
            var at = 0;
            while (at < list.size() && list[at].time >= t) { at++; }
            var sorted = list.slice(0, at);
            sorted.add(p);
            sorted.addAll(list.slice(at, null));
            list = sorted.size() > MAX_OTHERS ? sorted.slice(0, MAX_OTHERS) : sorted;
        }
        others = list;
        save();
        state = (list.size() + 1) + " in Gruppe";
        WatchUi.requestUpdate();
    }

    // zwei erfundene Personen zum Ausprobieren ohne Server
    private function fake() as Void {
        if (lat == null) { state = "Suche GPS"; return; }
        if (others.size() == 0) {
            var now = Time.now().value();
            others = [
                new Person("t1", "Test Nord", lat + 0.0027, lon + 0.0009, now),
                new Person("t2", "Test West", lat - 0.0005, lon - 0.0016, now - 200)
            ];
        }
        state = "TESTMODUS";
    }

    function toggleTest() as Void {
        test = !test;
        others = [];
        selected = null;
        _busy = 0;
        sync();
    }

    // eigenen Eintrag vom Server nehmen
    function remove() as Void {
        var url = base();
        if (url == null) { return; }
        stop();
        Communications.makeWebRequest(url + "/" + _id + ".json", null, {
            :method => Communications.HTTP_REQUEST_METHOD_DELETE,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onRemoved));
        state = "Loesche...";
    }

    function onRemoved(code as Number, data as Dictionary or String or Null) as Void {
        // Firebase antwortet mit "null", das meldet die Uhr als -400
        state = (code == 200 || code == -400) ? "Geloescht, App beenden" : error(code);
        WatchUi.requestUpdate();
    }

    // letzte Positionen ueberstehen auch einen Neustart der App
    private function save() as Void {
        var all = [];
        for (var i = 0; i < others.size(); i++) {
            var p = others[i];
            all.add([p.id, p.name, (p.lat * 1000000).toNumber(), (p.lon * 1000000).toNumber(), p.time]);
        }
        Application.Storage.setValue("others", all);
        Application.Storage.setValue("code", setting("code"));
    }

    private function restore() as Void {
        var all = Application.Storage.getValue("others") as Array?;
        var code = Application.Storage.getValue("code");
        if (all == null || code == null || !setting("code").equals(code)) { return; }
        var now = Time.now().value();
        for (var i = 0; i < all.size(); i++) {
            var e = all[i] as Array;
            if (now - e[4] > MAX_AGE) { continue; }
            others.add(new Person(e[0], e[1], e[2].toDouble() / 1000000, e[3].toDouble() / 1000000, e[4]));
        }
    }

    function person(id as String?) as Person? {
        for (var i = 0; i < others.size(); i++) {
            if (others[i].id.equals(id)) { return others[i]; }
        }
        return null;
    }
}
