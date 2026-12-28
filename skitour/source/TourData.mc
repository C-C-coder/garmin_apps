import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;

// Liest den Code der Webseite: TC1;Start;Stufe;Probleme;Flags;Track;Stellen
class TourData {
    var valid as Boolean = false;
    var demo as Boolean = false;
    var forceDemo as Boolean = false;
    var sunset as String = "-";
    var start as String = "";
    var level as String = "0";
    var problems as String = "";
    var flags as String = "";
    var track as Array = [];   // [lat, lon, hoehe]
    var spots as Array = [];   // [lat, lon, staerke, typ]

    function initialize() { load(); }

    function load() as Void {
        valid = false;
        track = [];
        spots = [];
        var code = Application.Properties.getValue("code");
        demo = forceDemo || !(code instanceof String) || code.length() == 0;
        if (demo) { code = demoCode(); }
        var f = split(code, ";");
        if (f.size() != 8 || !f[0].equals("TC1")) { return; }
        start = f[1];
        level = f[2];
        problems = f[3];
        flags = f[4];
        sunset = f[5];
        var t = split(f[6], " ");
        for (var i = 0; i < t.size(); i++) {
            var p = split(t[i], ",");
            if (p.size() != 3 || p[0].toDouble() == null || p[1].toDouble() == null || p[2].toNumber() == null) { return; }
            track.add([p[0].toDouble(), p[1].toDouble(), p[2].toNumber()]);
        }
        if (!f[7].equals("-")) {
            var s = split(f[7], " ");
            for (var i = 0; i < s.size(); i++) {
                var p = split(s[i], ",");
                // abgeschnittener Code darf nicht als gueltig gelten
                if (p.size() != 4 || p[0].toDouble() == null || p[1].toDouble() == null || p[2].toNumber() == null) { return; }
                spots.add([p[0].toDouble(), p[1].toDouble(), p[2].toNumber(), p[3]]);
            }
        }
        valid = track.size() > 1;
    }

    // erfundene Tour, nur um das Design zu zeigen
    private function demoCode() as String {
        return "TC1;2026-12-28T07:00;3;TA;-;16:14;" +
            "47.2000,12.7000,1420 47.2030,12.7020,1510 47.2060,12.7025,1640 47.2085,12.7060,1720 " +
            "47.2110,12.7075,1880 47.2140,12.7070,1960 47.2165,12.7100,2110 47.2190,12.7130,2190 " +
            "47.2215,12.7135,2330 47.2240,12.7160,2480;" +
            "47.2110,12.7075,1,A 47.2190,12.7130,2,T 47.2215,12.7135,2,T";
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
