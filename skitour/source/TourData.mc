import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;

// Liest den Code der Webseite: TC1;Start;Stufe;Probleme;Flags;Track;Stellen
class TourData {
    var valid as Boolean = false;
    var start as String = "";
    var level as String = "0";
    var problems as String = "";
    var flags as String = "";
    var track as Array = [];   // [lat, lon]
    var spots as Array = [];   // [lat, lon, staerke, typ]

    function initialize() { load(); }

    function load() as Void {
        valid = false;
        track = [];
        spots = [];
        var code = Application.Properties.getValue("code");
        if (!(code instanceof String)) { return; }
        var f = split(code, ";");
        if (f.size() != 7 || !f[0].equals("TC1")) { return; }
        start = f[1];
        level = f[2];
        problems = f[3];
        flags = f[4];
        var t = split(f[5], " ");
        for (var i = 0; i < t.size(); i++) {
            var p = split(t[i], ",");
            if (p.size() != 2 || p[0].toDouble() == null || p[1].toDouble() == null) { return; }
            track.add([p[0].toDouble(), p[1].toDouble()]);
        }
        if (!f[6].equals("-")) {
            var s = split(f[6], " ");
            for (var i = 0; i < s.size(); i++) {
                var p = split(s[i], ",");
                // abgeschnittener Code darf nicht als gueltig gelten
                if (p.size() != 4 || p[0].toDouble() == null || p[1].toDouble() == null || p[2].toNumber() == null) { return; }
                spots.add([p[0].toDouble(), p[1].toDouble(), p[2].toNumber(), p[3]]);
            }
        }
        valid = track.size() > 1;
    }

    private function split(s as String, sep as String) as Array {
        var out = [];
        var i = s.find(sep);
        while (i != null) {
            out.add(s.substring(0, i));
            s = s.substring(i + 1, s.length());
            i = s.find(sep);
        }
        out.add(s);
        return out;
    }

    static function name(t as String) as String {
        if (t.equals("N")) { return "Neuschnee"; }
        if (t.equals("T")) { return "Triebschnee"; }
        if (t.equals("V")) { return "Wind: Triebschnee?"; }
        if (t.equals("A")) { return "Altschnee"; }
        if (t.equals("W")) { return "Nassschnee"; }
        if (t.equals("G")) { return "Gleitschnee"; }
        if (t.equals("C")) { return "Wechten"; }
        return t;
    }

    // [Meter, Grad] von a nach b
    static function vector(lat as Double, lon as Double, lat2 as Double, lon2 as Double) as Array {
        var north = (lat2 - lat) * 111320.0;
        var east = (lon2 - lon) * 111320.0 * Math.cos(lat * Math.PI / 180);
        var deg = Math.atan2(east, north) * 180 / Math.PI;
        if (deg < 0) { deg += 360; }
        return [Math.sqrt(north * north + east * east), deg];
    }
}
